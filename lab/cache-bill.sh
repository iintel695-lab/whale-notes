#!/usr/bin/env bash
# 前缀缓存账单：把 bili 代理日志里每条请求的 input/cached 抠出来，
# 看「全价 token」到底花在哪儿——尤其是每个会话的第一句。
# 用法：bash lab/cache-bill.sh [日志目录]
set -euo pipefail
DIR="${1:-$HOME/.local/state/billion-context}"
python3 - "$DIR" <<'PY'
import sys, re, os, glob, statistics, collections, datetime as dt

d = sys.argv[1]
files = [os.path.join(d, 'bili.log')] + sorted(glob.glob(os.path.join(d, 'bili.log.archive', '*', 'bili.log')))
pat = re.compile(r'^(\S+) .*\[sess=([^\]]+)\].*acp-usage\] input=(\d+) cached=(\d+)')
rows = []
for f in files:
    if not os.path.exists(f):
        continue
    with open(f, errors='replace') as fh:
        for ln in fh:
            m = pat.match(ln)
            if m:
                rows.append((dt.datetime.fromisoformat(m.group(1)).replace(tzinfo=None),
                             m.group(2), int(m.group(3)), int(m.group(4))))
rows.sort()
if not rows:
    sys.exit('没找到 acp-usage 行，检查日志目录')

total_in = sum(r[2] for r in rows)
total_cached = sum(r[3] for r in rows)
full = total_in - total_cached
print(f'请求 {len(rows):,} 条 / 会话 {len({r[1] for r in rows}):,} 个')
print(f'input {total_in/1e6:.2f}M / cached {total_cached/1e6:.2f}M / 命中 {total_cached/total_in*100:.1f}%')
print(f'全价 token(=input-cached) {full/1e6:.2f}M，占 input 的 {full/total_in*100:.1f}%')

# 每个会话的第一条请求
seen, firsts = set(), collections.Counter()
day_first = collections.defaultdict(list)
for t, s, i, c in rows:
    if s in seen:
        continue
    seen.add(s)
    firsts[i - c] += 1
    day_first[t.strftime('%m-%d')].append((i, i - c))

gaps = sorted(g for g in firsts.elements())
q = lambda p: gaps[int(len(gaps) * p)]
fs = sum(g * n for g, n in firsts.items())
print(f'\n首请求全价 token：p10 {q(.1):,} / p50 {q(.5):,} / p90 {q(.9):,} / max {gaps[-1]:,}')
print(f'合计 {fs/1e6:.2f}M，占全部全价 token 的 {fs/full*100:.1f}%')
buckets = collections.Counter()
for g in gaps:
    k = '<2k' if g < 2000 else '2–6k' if g < 6000 else '6–8k' if g < 8000 else '8–20k' if g < 20000 else '>20k'
    buckets[k] += 1
print('首请求分布：' + '  '.join(f'{k} {buckets[k]}' for k in ['<2k', '2–6k', '6–8k', '8–20k', '>20k'] if buckets[k]))

print('\n每天：会话数 / 首请求 input 中位数 / 首请求全价中位数')
for d0 in sorted(day_first):
    v = day_first[d0]
    ins = sorted(x[0] for x in v)
    gs = sorted(x[1] for x in v)
    print(f'  {d0}  {len(v):5,}  {ins[len(v)//2]:>8,}  {gs[len(v)//2]:>7,}')
PY
