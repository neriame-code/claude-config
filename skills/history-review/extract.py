import argparse
import datetime
import glob
import json
import os
import re

MARKER = '[history-review-weekly]'
IRRITATION = re.compile(
    r'違う|そうじゃな|なんで|なぜ|何度|何回|前にも|毎回|言ったよね|言ったよな|言ったろ|言ったでしょ|言ってるでしょ|言ったのに|'
    r'さっき(も)?言|聞いてな|勝手に|やめて|しないで|いい加減|余計|求めてな|頼んで(も)?な|いらん|は？|？？|\?\?|'
    r'意味が(わから|分から)|何言って|読めな|読んでな|じゃなくて|取り違え|論点|しつこ|でっちあげ|お世話|ゴミ|カス|馬鹿|バカ|ガイジ'
)
STRIP = [r'<system-reminder>.*?</system-reminder>', r'<ide_selection>.*?</ide_selection>', r'<ide_opened_file>.*?</ide_opened_file>']
SKIP_PREFIX = ('<local-command', '<command-', '[Request interrupted', '<task-notification', 'Caveat:')


def clean(t):
    for p in STRIP:
        t = re.sub(p, '', t, flags=re.S)
    t = re.sub(r'<pasted_content[^>]*>(.*?)</pasted_content[^>]*>', lambda m: f'[貼り付け {len(m.group(1))}字]', t, flags=re.S)
    return t.strip()


def text_of(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return ' '.join(b.get('text', '') for b in content if isinstance(b, dict) and b.get('type') == 'text')
    return ''


def one_line(t, n):
    t = t.replace('\r', '').replace('\n', ' / ')
    return t if len(t) <= n else t[:n] + '…'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--days', type=int, default=7)
    ap.add_argument('--root', default=os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), 'projects'))
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    since = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=a.days)).isoformat()
    sessions = []
    for f in glob.glob(os.path.join(a.root, '*', '*.jsonl')):
        if os.path.getmtime(f) < datetime.datetime.fromisoformat(since).timestamp():
            continue
        proj = os.path.basename(os.path.dirname(f))
        rows, last_assistant, weekly = [], '', False
        for line in open(f, encoding='utf-8', errors='replace'):
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if d.get('isSidechain'):
                continue
            msg = d.get('message') or {}
            if d.get('type') == 'assistant':
                t = text_of(msg.get('content')).strip()
                if t:
                    last_assistant = t
                continue
            if d.get('type') != 'user' or d.get('isMeta'):
                continue
            t = clean(text_of(msg.get('content')))
            if not t or t.startswith(SKIP_PREFIX) or 'This session is being continued' in t[:300]:
                continue
            if MARKER in t:
                weekly = True
                break
            ts = d.get('timestamp', '')
            if ts < since:
                last_assistant = ''
                continue
            rows.append((ts, t, last_assistant, bool(IRRITATION.search(t))))
            last_assistant = ''
        if rows and not weekly:
            sessions.append((rows[0][0], proj, os.path.basename(f)[:8], rows))
    sessions.sort()
    n_msg = sum(len(s[3]) for s in sessions)
    n_irr = sum(r[3] for s in sessions for r in s[3])
    with open(a.out, 'w', encoding='utf-8') as o:
        o.write(f'# 期間: 直近{a.days}日 / セッション {len(sessions)} / 発言 {n_msg} / 苛立ち語あり {n_irr}\n')
        o.write('# 「!」の行は苛立ちを表す語を含む。その直前の Claude の返答を「<」で添える。\n\n')
        for start, proj, sid, rows in sessions:
            local = datetime.datetime.fromisoformat(start.replace('Z', '+00:00')).astimezone()
            o.write(f'## {local:%m-%d %H:%M} {proj} ({sid})\n')
            for ts, t, prev, irr in rows:
                if irr:
                    if prev:
                        o.write(f'  < {one_line(prev, 400)}\n')
                    o.write(f'! {one_line(t, 400)}\n')
                else:
                    o.write(f'- {one_line(t, 150)}\n')
            o.write('\n')
    print(f'sessions={len(sessions)} messages={n_msg} irritation={n_irr} out={a.out}')


if __name__ == '__main__':
    main()
