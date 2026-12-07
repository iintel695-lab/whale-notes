#!/usr/bin/env bash
# 看片流水线的产出比：证据包有多大、被看了多少、有谁读。
# 用法：bash lab/vision-yield.sh [media/lab 目录]
# 默认读 ~/.dsh/douyin-duty/media/lab；只读，不改文件。
set -euo pipefail
LAB="${1:-$HOME/.dsh/douyin-duty/media/lab}"
python3 - "$LAB" <<'PY'
import json, glob, os, sys, collections

lab = sys.argv[1]
if not os.path.isdir(lab):
    sys.exit(f'没找到 {lab}')

packets = sorted(glob.glob(os.path.join(lab, '*', 'packet.json')))
cases = sorted(d for d in glob.glob(os.path.join(lab, '*')) if os.path.isdir(d))
husks = [d for d in cases if not os.listdir(os.path.join(d, 'frames'))]

def total(pattern):
    b = n = 0
    for p in glob.glob(os.path.join(lab, pattern)):
        b += os.path.getsize(p); n += 1
    return n, b

rows = []
for p in packets:
    d = json.load(open(p))
    t = json.load(open(os.path.join(os.path.dirname(p), 'transcript.json')))
    rows.append({
        'case': os.path.basename(os.path.dirname(p)),
        'video': float(d.get('videoDuration') or 0),
        'analyzed': float(d.get('analysisDuration') or 0),
        'audio': float(t.get('audioDuration') or 0),
        'text': (t.get('text') or '').strip(),
        'segs': len(t.get('segments') or []),
        'partial': bool(d.get('partial')),
    })

n = len(rows)
vtot = sum(r['video'] for r in rows)
atot = sum(r['analyzed'] for r in rows)
print(f'证据包 {n} 个；空壳目录 {len(husks)} 个（{sum(len(os.listdir(os.path.join(d, "runtime-tmp"))) if os.path.isdir(os.path.join(d, "runtime-tmp")) else 0 for d in husks)} 个空 tmp 子目录，0 个文件）')
if not n:
    sys.exit(0)
print(f'片长合计 {vtot/3600:.2f}h，实际分析 {atot/3600:.2f}h（{atot/vtot:.0%}），跳过 {(vtot-atot)/3600:.2f}h')
print(f'  长于 90 秒的 {sum(1 for r in rows if r["video"] > 90.5)} 个；音频恰好 90.000 秒的 {sum(1 for r in rows if abs(r["audio"]-90) < 0.5)} 个')
print(f'  标了 partial 的 {sum(1 for r in rows if r["partial"])} 个')
for name in ('source.mp4', 'audio.wav', 'sheet-001.jpg', 'packet.json', 'transcript.json'):
    c, b = total('*/' + name)
    print(f'  {name:16s} {c:3d} 个  {b/1e6:8.2f} MB')
c, b = total('*/frames/*.jpg')
print(f'  {"frames/*.jpg":16s} {c:3d} 个  {b/1e6:8.2f} MB')
chars = sum(len(r['text']) for r in rows)
print(f'转写 {sum(1 for r in rows if r["text"])} 条有字 / {sum(1 for r in rows if not r["text"])} 条空；合计 {chars:,} 字符，{chars/max(atot,1):.1f} 字/秒')
c, b = total('*/review-request.md')
print(f'review-request.md {c} 个，共 {b} 字节；同一份模板，每份 {b//max(c,1)} 字节')

# 谁读它：全树 grep
import subprocess
home = os.path.expanduser('~/.dsh')
try:
    out = subprocess.run(['grep', '-rl', 'review-request', home, '--include=*.py', '--include=*.js',
                          '--include=*.sh', '--include=*.md', '--include=*.yml'],
                         capture_output=True, text=True, timeout=120).stdout.split()
    readers = [x for x in out if '/media/lab/' not in x]
except Exception as exc:
    readers = [f'grep 失败: {exc}']
print(f'读 review-request 的文件（排除 lab 自己）：{len(readers)}', readers[:3])

reviews = sorted(glob.glob(os.path.expanduser('~/.dsh/douyin-duty/learn/review/*.md')))
adopt = 0
for p in reviews:
    adopt += sum(1 for line in open(p, encoding='utf-8') if line.startswith('- [采纳]'))
print(f'评审会话 {len(reviews)} 次，采纳 {adopt} 条')
PY
