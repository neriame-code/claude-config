import fs from 'fs'; import path from 'path';
const dir = process.argv[2];
if (!dir) { console.error('usage: node okf-mem.mjs <memory-dir>'); process.exit(2); }
const idx = fs.readFileSync(path.join(dir,'MEMORY.md'),'utf8');
const titles = {};
for (const m of idx.matchAll(/^- \[([^\]]+)\]\(([^)]+)\)/gm)) titles[m[2]] = m[1];
for (const f of fs.readdirSync(dir).filter(f=>f.endsWith('.md') && f!=='MEMORY.md')) {
  const p = path.join(dir,f); const s = fs.readFileSync(p,'utf8');
  const nl = s.includes('\r\n') ? '\r\n' : '\n';
  if (!s.startsWith('---')) { console.log('NOFM', f); continue; }
  const end = s.indexOf(nl + '---', 3);
  const fm = end < 0 ? s : s.slice(0, end);
  if (/^type:/m.test(fm) || /^title:/m.test(fm)) { console.log('SKIP', f); continue; }
  const t = fm.match(/^  type: (\S+)/m); const title = titles[f];
  if (!t || !title) { console.log('MISSING', f, 'type=' + !!t, 'title=' + !!title); continue; }
  const firstNl = s.indexOf('\n')+1;
  const add = `type: ${t[1]}${nl}title: "${title.replace(/\\/g,'\\\\').replace(/"/g,'\\"')}"${nl}`;
  fs.writeFileSync(p, s.slice(0,firstNl) + add + s.slice(firstNl));
  console.log('OK', f, t[1], title);
}
