import { readdirSync, readFileSync, existsSync } from "node:fs";
import { join, relative, dirname, resolve, sep, basename } from "node:path";

const args = process.argv.slice(2);
const opt = (name) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
};
const positional = args.filter((a, i) => !a.startsWith("--") && args[i - 1] !== "--require");
if (positional.length !== 1) {
  console.error("usage: node okf-check.mjs <bundle-root> [--require type,title,description] [--print-index]");
  process.exit(2);
}
const bundleRoot = resolve(positional[0]);
const required = (opt("--require") ?? "type,title,description").split(",").filter(Boolean);
const RESERVED = new Set(["index.md", "log.md"]);
const KNOWN_NON_CONCEPT = new Set(["README.md", "AGENTS.md", "CLAUDE.md", "preferences.md", "SKILL.md", "CONTRIBUTING.md", "MEMORY.md"]);
const STATUS = new Set(["draft", "stable", "deprecated"]);

function walk(dir, out = []) {
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    if (e.name.startsWith(".") || e.name === "node_modules" || e.isSymbolicLink()) continue;
    const p = join(dir, e.name);
    if (e.isDirectory()) walk(p, out);
    else if (e.name.endsWith(".md")) out.push(p);
  }
  return out;
}

function splitFrontmatter(text) {
  const lines = text.split(/\r?\n/);
  if (lines[0] !== "---") return { fm: null, body: text };
  const end = lines.indexOf("---", 1);
  if (end < 0) return { fm: null, body: text, error: "frontmatter の閉じ --- が無い" };
  return { fm: lines.slice(1, end), body: lines.slice(end + 1).join("\n") };
}

function checkScalar(raw, errs, where) {
  const v = raw.trim();
  if (v === "") return { empty: true };
  if (v.startsWith('"')) {
    if (!/^"(?:[^"\\]|\\.)*"\s*(#.*)?$/.test(v)) errs.push(`${where}: ダブルクォートが閉じていない`);
    return { value: v.slice(1, v.lastIndexOf('"')), quoted: true };
  }
  if (v.startsWith("'")) {
    if (!/^'(?:[^']|'')*'\s*(#.*)?$/.test(v)) errs.push(`${where}: シングルクォートが閉じていない`);
    return { value: v.slice(1, v.lastIndexOf("'")).replace(/''/g, "'"), quoted: true };
  }
  if (v.startsWith("[")) {
    if (!/\]\s*(#.*)?$/.test(v)) errs.push(`${where}: [ が閉じていない`);
    return { value: v, empty: /^\[\s*\]$/.test(v) };
  }
  if (v.startsWith("{")) {
    if (!/\}\s*(#.*)?$/.test(v)) errs.push(`${where}: { が閉じていない`);
    return { value: v, empty: /^\{\s*\}$/.test(v) };
  }
  if (/^[|>][+-]?\d*$/.test(v)) return { block: true };
  if (/^[&*!%@`\]}]/.test(v)) errs.push(`${where}: 引用符なしの値が YAML の記号で始まっている`);
  const plain = v.replace(/\s+#.*$/, "");
  if (/:\s/.test(plain) || plain.endsWith(":")) errs.push(`${where}: 引用符なしの値に ": " がある`);
  if (plain === "~" || plain === "null") return { empty: true };
  return { value: plain };
}

function parseFrontmatter(lines) {
  const errs = [];
  const keys = new Map();
  let cur = null;
  lines.forEach((line, i) => {
    const n = i + 2;
    if (/^\s*$/.test(line) || /^\s*#/.test(line)) return;
    if (/^ *\t/.test(line)) {
      errs.push(`${n}行: 字下げにタブ`);
      return;
    }
    if (/^\s/.test(line)) {
      if (!cur) {
        errs.push(`${n}行: 最初のキーより前に字下げ行がある`);
        return;
      }
      cur.children = true;
      if (cur.block) return;
      const m = line.match(/^\s+(?:-\s+)?([^\s#][^:]*):(?:\s+(.*))?$/);
      if (m && m[2] !== undefined) checkScalar(m[2], errs, `${n}行 ${m[1].trim()}`);
      else if (!m && /^\s+-\s+/.test(line)) checkScalar(line.replace(/^\s+-\s+/, ""), errs, `${n}行`);
      return;
    }
    const m = line.match(/^([^\s#:][^:]*?):(?:\s+(.*)|\s*)$/);
    if (!m) {
      errs.push(`${n}行: "キー: 値" の形になっていない`);
      cur = null;
      return;
    }
    const key = m[1];
    if (keys.has(key)) errs.push(`${n}行: キー ${key} が重複している`);
    cur = { key, raw: (m[2] ?? "").trim(), children: false, ...checkScalar(m[2] ?? "", errs, key) };
    keys.set(key, cur);
  });
  return { errs, keys };
}

const present = (k) => k && (!k.empty || k.children);

function stripCode(s) {
  return s.replace(/^(```|~~~)[\s\S]*?^\1/gm, "").replace(/`[^`\n]*`/g, "");
}

function checkTarget(target, fileAbs) {
  if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(target) || target.startsWith("#")) return null;
  let t = target.split("#")[0].split("?")[0];
  if (!t) return null;
  try {
    t = decodeURIComponent(t);
  } catch {
    return "パーセントエンコードが壊れている";
  }
  const abs = t.startsWith("/") ? join(bundleRoot, t) : resolve(dirname(fileAbs), t);
  if (abs !== bundleRoot && !abs.startsWith(bundleRoot + sep)) return "バンドルの外を指している";
  return existsSync(abs) ? null : "リンク先が無い";
}

function linkTargets(body) {
  const s = stripCode(body);
  const out = [];
  for (const m of s.matchAll(/!?\[[^\]\n]*\]\(\s*<?([^)\s>]+)>?(?:\s+["'(][^)]*)?\)/g)) out.push(m[1]);
  for (const m of s.matchAll(/^\s{0,3}\[(?!\^)[^\]]+\]:\s*<?(\S+?)>?(?:\s+.*)?$/gm)) out.push(m[1]);
  return { targets: out, wiki: (s.match(/\[\[[^\]\n]+\]\]/g) ?? []).length };
}

const results = [];
const seenLower = new Map();
for (const f of walk(bundleRoot).sort()) {
  const rel = relative(bundleRoot, f).split(sep).join("/");
  const name = basename(f);
  const r = { path: rel, kind: "", type: "", title: "", description: "", errors: [], warnings: [], wiki: 0 };
  results.push(r);
  const lower = rel.toLowerCase();
  if (seenLower.has(lower)) r.errors.push(`大文字小文字だけが違うパスがある: ${seenLower.get(lower)}`);
  seenLower.set(lower, rel);

  let text = readFileSync(f, "utf8");
  if (text.startsWith("﻿")) {
    r.errors.push("BOM 付き（先頭行が --- にならない）");
    text = text.slice(1);
  }
  const { fm, body, error } = splitFrontmatter(text);
  if (error) r.errors.push(error);
  const parsed = fm ? parseFrontmatter(fm) : null;
  if (parsed) r.errors.push(...parsed.errs);

  if (RESERVED.has(name)) {
    r.kind = "予約";
    if (fm && (name === "log.md" || rel !== "index.md")) r.errors.push(`${rel} は frontmatter を持てない`);
    const v = parsed?.keys.get("okf_version");
    if (v && !v.quoted) r.warnings.push('okf_version は "0.3" のように引用符で囲む');
    if (rel === "index.md" && !present(v)) r.warnings.push("ルートの index.md に okf_version が無い");
  } else if (!fm) {
    r.kind = "非概念";
    if (!KNOWN_NON_CONCEPT.has(name)) r.warnings.push("frontmatter が無い（概念として扱われない）");
  } else {
    const k = parsed.keys;
    r.kind = present(k.get("type")) && k.get("type").value ? "概念" : "typeなし";
    r.type = k.get("type")?.value ?? "";
    r.title = k.get("title")?.value ?? "";
    r.description = k.get("description")?.value ?? "";
    for (const key of required) if (!present(k.get(key))) r.errors.push(`必須キー ${key} が無い`);
    const st = k.get("status");
    if (present(st) && !STATUS.has(st.value)) r.warnings.push(`status の値 ${st.value} は draft/stable/deprecated 以外`);
    const sup = k.get("superseded_by");
    if (present(sup)) {
      const p = checkTarget(sup.value, f);
      if (p) r.warnings.push(`superseded_by: ${p} (${sup.value})`);
    }
  }

  const { targets, wiki } = linkTargets(body);
  r.wiki = wiki;
  for (const t of targets) {
    const p = checkTarget(t, f);
    if (p) r.warnings.push(`リンク ${t}: ${p}`);
  }
}

if (args.includes("--print-index")) {
  const top = results.filter((r) => r.kind === "概念" && !r.path.includes("/"));
  const subdirs = [...new Set(results.filter((r) => r.path.includes("/")).map((r) => r.path.split("/")[0]))].sort();
  const groups = new Map();
  for (const r of top) {
    if (!groups.has(r.type)) groups.set(r.type, []);
    groups.get(r.type).push(r);
  }
  const out = [];
  for (const [type, rs] of [...groups].sort(([a], [b]) => a.localeCompare(b))) {
    out.push(`# ${type}`, "");
    for (const r of rs) {
      const title = r.title || r.path.replace(/\.md$/, "");
      const url = encodeURI(r.path);
      out.push(r.description ? `* [${title}](${url}) - ${r.description}` : `* [${title}](${url})`);
    }
    out.push("");
  }
  if (subdirs.length) {
    out.push("# Subdirectories", "");
    for (const d of subdirs) out.push(`* [${d}](${encodeURI(d)}/)`);
    out.push("");
  }
  process.stdout.write(out.join("\n"));
  process.exit(0);
}

const count = (k) => results.filter((r) => r.kind === k).length;
const nErr = results.reduce((a, r) => a + r.errors.length, 0);
const nWarn = results.reduce((a, r) => a + r.warnings.length, 0);
const nWiki = results.reduce((a, r) => a + r.wiki, 0);
console.log(`OKF check: ${bundleRoot}`);
console.log(`required: ${required.join(", ")}`);
console.log("");
for (const r of results) {
  const wiki = r.wiki ? ` [[..]]x${r.wiki}` : "";
  console.log(`[${r.kind}] ${r.path}${r.type ? `  type=${r.type}` : ""}${wiki}`);
  for (const e of r.errors) console.log(`    E ${e}`);
  for (const w of r.warnings) console.log(`    W ${w}`);
}
console.log("");
console.log(`概念 ${count("概念")} / typeなし ${count("typeなし")} / 非概念 ${count("非概念")} / 予約 ${count("予約")}`);
console.log(`エラー ${nErr} / 警告 ${nWarn} / [[...]] ${nWiki}`);
process.exit(nErr ? 1 : 0);
