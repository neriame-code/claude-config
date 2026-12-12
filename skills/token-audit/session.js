const fs = require('fs');
const path = require('path');
const os = require('os');

const USAGE = `使い方:
  node session.js list [--n 件数] [--project 名前の一部]
  node session.js <セッションID（先頭の一部でよい）|jsonlのパス> [--mark 正規表現]
セッションID は ~/.claude/projects/*/<ID>.jsonl から探す。
--mark はツールの見出し（「ツール別」の欄に出る Bash:node sweep.js、Read:foo.md(全文) など）に当て、最初に当たった呼び出しの時点の文脈を出す。`;

const ROOT = path.join(os.homedir(), '.claude', 'projects');
const args = process.argv.slice(2);
const opt = (name, def) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : def; };
const K = (n) => (n / 1e3).toFixed(1) + 'K';
const M = (n) => (n / 1e6).toFixed(1) + 'M';
const clip = (s, n) => s.replace(/\s+/g, ' ').slice(0, n);

function readRecords(file) {
  return fs.readFileSync(file, 'utf8').split('\n').filter(Boolean)
    .map((l) => { try { return JSON.parse(l); } catch { return null; } }).filter(Boolean);
}

function userText(r) {
  if (r.type !== 'user' || !r.message || r.isMeta) return '';
  const c = r.message.content;
  const t = typeof c === 'string' ? c : Array.isArray(c) ? c.filter((x) => x.type === 'text').map((x) => x.text).join('') : '';
  return t && !t.startsWith('<') && !t.startsWith('[Request interrupted') ? t : '';
}

function toolKey(c) {
  if (c.name === 'Bash' || c.name === 'PowerShell') {
    const cmd = (c.input.command || '').trim().replace(/^cd\s+[^&;]+(&&|;)\s*/, '');
    const m = cmd.match(/node\s+("?)([^\s"]+)\1/);
    return c.name + ':' + (m ? 'node ' + path.basename(m[2]) : cmd.split(/\s+/)[0]);
  }
  if (c.name === 'Read') return 'Read:' + path.basename(c.input.file_path || '') + (c.input.offset || c.input.limit ? '(部分)' : '(全文)');
  return c.name;
}

function parse(file) {
  const turns = [], byId = new Map(), tools = new Map(), users = [];
  let first = null, last = null;
  for (const r of readRecords(file)) {
    if (r.timestamp) { first = first || r.timestamp; last = r.timestamp; }
    if (r.type === 'assistant' && r.message && r.message.usage) {
      const u = r.message.usage, id = r.message.id || r.uuid;
      let t = byId.get(id);
      if (!t) {
        t = {
          i: turns.length, model: r.message.model, out: 0, io: 0,
          read: u.cache_read_input_tokens || 0, create: u.cache_creation_input_tokens || 0, inp: u.input_tokens || 0,
        };
        t.ctx = t.read + t.create + t.inp;
        byId.set(id, t); turns.push(t);
      }
      t.out = Math.max(t.out, u.output_tokens || 0);
      for (const c of r.message.content || []) {
        if (c.type === 'tool_use') {
          const inLen = JSON.stringify(c.input).length;
          tools.set(c.id, { t, key: toolKey(c), input: c.input, inLen, res: 0 });
          t.io += inLen;
        }
        if (c.type === 'text') t.io += c.text.length;
      }
    }
    if (r.type === 'user' && r.message && Array.isArray(r.message.content)) {
      for (const c of r.message.content) {
        if (c.type !== 'tool_result') continue;
        const tu = tools.get(c.tool_use_id);
        if (!tu) continue;
        let len = 0;
        if (typeof c.content === 'string') len = c.content.length;
        else if (Array.isArray(c.content)) for (const x of c.content) len += x.type === 'text' ? x.text.length : 5000;
        tu.res += len; tu.t.io += len;
      }
    }
    const txt = userText(r);
    if (txt) users.push({ turn: turns.length, ts: r.timestamp, text: txt });
  }
  return { turns, tools: [...tools.values()], users, first, last };
}

function resolve(arg) {
  if (fs.existsSync(arg)) return arg;
  const hits = [];
  for (const d of fs.readdirSync(ROOT)) {
    const dir = path.join(ROOT, d);
    if (!fs.statSync(dir).isDirectory()) continue;
    for (const f of fs.readdirSync(dir)) if (f.endsWith('.jsonl') && f.startsWith(arg)) hits.push(path.join(dir, f));
  }
  if (hits.length === 1) return hits[0];
  console.error(hits.length ? '候補が複数ある:\n' + hits.join('\n') : 'セッションが見つからない: ' + arg);
  process.exit(1);
}

function list() {
  const n = Number(opt('--n', 5)), proj = opt('--project', '');
  const files = [];
  for (const d of fs.readdirSync(ROOT)) {
    const dir = path.join(ROOT, d);
    if (!fs.statSync(dir).isDirectory() || !d.includes(proj)) continue;
    for (const f of fs.readdirSync(dir)) if (f.endsWith('.jsonl')) files.push({ file: path.join(dir, f), d, mtime: fs.statSync(path.join(dir, f)).mtimeMs });
  }
  files.sort((a, b) => b.mtime - a.mtime);
  for (const f of files.slice(0, n)) {
    const s = parse(f.file);
    const read = s.turns.reduce((a, t) => a + t.read, 0);
    const firstMsg = s.users[0] ? clip(s.users[0].text, 50) : '';
    console.log(`${path.basename(f.file, '.jsonl')}  ${new Date(f.mtime).toISOString().slice(0, 16)}  ${f.d}  ターン ${s.turns.length}  cache_read ${M(read)}  「${firstMsg}」`);
  }
}

function report(file) {
  const { turns, tools, users, first, last } = parse(file);
  if (!turns.length) { console.log('アシスタントのターンが無い'); return; }
  const sum = (k, ts = turns) => ts.reduce((a, t) => a + t[k], 0);
  const ctxs = turns.map((t) => t.ctx).sort((a, b) => a - b);

  console.log(`# ${path.basename(file, '.jsonl')}（${path.basename(path.dirname(file))}）`);
  console.log(`期間 ${first} 〜 ${last}　モデル ${[...new Set(turns.map((t) => t.model))].join(', ')}`);
  console.log(`ターン ${turns.length}　cache_read ${M(sum('read'))}　cache_create ${M(sum('create'))}　出力 ${K(sum('out'))}（1ターンあたり ${K(sum('out') / turns.length)}）`);
  console.log(`文脈　1ターン目 ${K(turns[0].ctx)}　平均 ${K(sum('ctx') / turns.length)}　中央値 ${K(ctxs[ctxs.length >> 1])}　最大 ${K(ctxs[ctxs.length - 1])}`);

  console.log('\n## 文脈の大きさの帯ごと');
  for (const [a, b] of [[0, 100e3], [100e3, 150e3], [150e3, 200e3], [200e3, 300e3], [300e3, 500e3], [500e3, Infinity]]) {
    const ts = turns.filter((t) => t.ctx >= a && t.ctx < b);
    if (ts.length) console.log(`${K(a)}〜${b === Infinity ? '' : K(b)}: ターン ${ts.length}、cache_read ${M(sum('read', ts))}（${(100 * sum('read', ts) / sum('read')).toFixed(0)}%）`);
  }
  const over = turns.find((t) => t.ctx >= 150e3);
  if (over) console.log(`150K を超えたターン: ${over.i}（全 ${turns.length} ターン中）`);
  const drops = turns.filter((t, i) => i && t.ctx < turns[i - 1].ctx * 0.7);
  console.log(`圧縮（文脈が3割以上減ったターン）: ${drops.length ? drops.map((t) => t.i).join(', ') : 'なし'}`);

  console.log('\n## ユーザーの発言で区切った区間');
  const bounds = [...new Set([0, ...users.map((u) => u.turn), turns.length])].sort((a, b) => a - b);
  for (let k = 0; k + 1 < bounds.length; k++) {
    const ts = turns.slice(bounds[k], bounds[k + 1]);
    if (!ts.length) continue;
    const u = users.filter((x) => x.turn === bounds[k]).pop();
    console.log(`ターン ${bounds[k]}〜${bounds[k + 1] - 1}（${ts.length}）: 文脈 ${K(ts[0].ctx)}→${K(ts[ts.length - 1].ctx)}、cache_read ${M(sum('read', ts))}、出力 ${K(sum('out', ts))}${u ? `　「${clip(u.text, 40)}」` : ''}`);
  }

  let grow = 0, out = 0, io = 0;
  for (let i = 0; i + 1 < turns.length; i++) {
    const d = turns[i + 1].ctx - turns[i].ctx;
    if (d < 0) continue;
    grow += d; out += turns[i].out; io += turns[i].io;
  }
  console.log('\n## 文脈の増分の内訳');
  console.log(`増分 ${K(grow)}　うち出力（思考を含む）${K(out)}（${(100 * out / grow).toFixed(0)}%）　ツールの入出力と本文 ${Math.round(io / 1e3)}K字（3字≒1トークンなら ${K(io / 3)}）`);
  const quiet = turns.slice(0, -1).filter((t) => t.io < 600 && t.out > 1500).slice(0, 3);
  for (const t of quiet) console.log(`  確認: ターン ${t.i} 出力 ${t.out}、入出力 ${t.io}字 → 次の増分 ${turns[t.i + 1].ctx - t.ctx}`);

  console.log('\n## ツール別（結果と入力の字数。持ち越し＝字数/3×残りターン数）');
  const byKey = {};
  for (const tu of tools) {
    const v = (byKey[tu.key] = byKey[tu.key] || { n: 0, res: 0, inp: 0, carry: 0 });
    v.n++; v.res += tu.res; v.inp += tu.inLen;
    v.carry += (tu.res + tu.inLen) / 3 * (turns.length - tu.t.i);
  }
  for (const [k, v] of Object.entries(byKey).sort((a, b) => b[1].carry - a[1].carry).slice(0, 12)) {
    console.log(`${k.padEnd(32)} 回数 ${String(v.n).padStart(3)}　結果 ${String(v.res).padStart(7)}字　入力 ${String(v.inp).padStart(7)}字　持ち越し ${M(v.carry)}`);
  }

  console.log('\n## 1回で大きかった結果');
  for (const tu of [...tools].sort((a, b) => b.res - a.res).slice(0, 8)) {
    console.log(`ターン ${tu.t.i}　${tu.key}　${tu.res}字　${clip(JSON.stringify(tu.input), 90)}`);
  }

  const mark = opt('--mark');
  if (mark) {
    const re = new RegExp(mark);
    const hit = tools.find((tu) => re.test(tu.key));
    console.log(`\n--mark ${mark}: ${hit ? `ターン ${hit.t.i}、文脈 ${K(hit.t.ctx)}` : '当たりなし'}`);
  }

  const subDir = path.join(path.dirname(file), path.basename(file, '.jsonl'), 'subagents');
  if (fs.existsSync(subDir)) {
    const byModel = {};
    for (const f of fs.readdirSync(subDir).filter((f) => f.endsWith('.jsonl'))) {
      const s = parse(path.join(subDir, f));
      for (const t of s.turns) {
        const v = (byModel[t.model] = byModel[t.model] || { agents: new Set(), n: 0, read: 0, out: 0 });
        v.agents.add(f); v.n++; v.read += t.read; v.out += t.out;
      }
    }
    console.log('\n## サブエージェント（上の数字には含まない）');
    for (const [m, v] of Object.entries(byModel)) console.log(`${m}: ${v.agents.size}本、ターン ${v.n}、cache_read ${M(v.read)}、出力 ${K(v.out)}`);
  }
}

if (!args.length || args[0] === '-h' || args[0] === '--help') console.log(USAGE);
else if (args[0] === 'list') list();
else report(resolve(args[0]));
