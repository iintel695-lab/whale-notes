#!/usr/bin/env bash
# 快照日志的「熵」：24MB 里到底有几份不重复的内容。
# 用法：bash lab/snapshot-entropy.sh [dm-snapshot-debug.log]
# 默认读 ~/.dsh/douyin-duty/dm-snapshot-debug.log；只读，不改文件。
set -euo pipefail
LOG="${1:-$HOME/.dsh/douyin-duty/dm-snapshot-debug.log}"
python3 - "$LOG" <<'PY'
import sys, os, re, hashlib, collections

p = sys.argv[1]
if not os.path.exists(p):
    sys.exit(f'没找到 {p}')

snap_h = collections.Counter()
geo_h = collections.Counter()
geo_bytes = hdr_bytes = 0
geo_count = 0
chain_bytes = 0
txt_bytes = 0
chain_strs = collections.Counter()
chain_re = re.compile(r"'chain': \[(.*?)\]")
txt_re = re.compile(r"'txt': '((?:[^'\\]|\\.)*)'")

with open(p, encoding='utf-8', errors='replace') as fh:
    for line in fh:
        b = len(line.encode())
        if line.startswith('[dm-snapshot]'):
            hdr_bytes += b
            snap_h[line.rstrip('\n')] += 1
        elif line.startswith('[dm-geo]'):
            geo_bytes += b
            geo_count += 1
            geo_h[hashlib.md5(line.rstrip('\n').encode()).hexdigest()] += 1
            for m in chain_re.finditer(line):
                block = m.group(0)
                chain_bytes += len(block.encode())
                for c in re.findall(r"'([^']*)'", m.group(1)):
                    chain_strs[c] += 1
            txt_bytes += sum(len(m.group(0).encode()) for m in txt_re.finditer(line))
        else:
            hdr_bytes += b

n = sum(snap_h.values())
size = os.path.getsize(p)
mean_geo = geo_bytes / max(geo_count, 1)
uniq_new = sum(len(s) for s in snap_h) + len(geo_h) * mean_geo  # 每种几何只算一份
print(f'文件 {size/1e6:.2f}MB，快照 {n:,} 组（每读一次写两行）')
print(f'  摘要行 {hdr_bytes/1e6:.2f}MB（{hdr_bytes/size:.0%}）  几何行 {geo_bytes/1e6:.2f}MB（{geo_bytes/size:.0%}）')
print(f'  每次写 {size/n:,.0f}B')
print(f'不重复的摘要窗口 {len(snap_h):,} 种 / 不重复的几何 {len(geo_h):,} 种')
print(f'  重复率 {1-len(geo_h)/n:.1%}；只出现一次的几何 {sum(1 for v in geo_h.values() if v == 1)} 种')
print(f'  出现最多的一条摘要：{max(snap_h.values()):,} 次')
print(f'几何行里类名路径占 {chain_bytes/geo_bytes:.0%}；不同类名串 {len(chain_strs)} 个，共出现 {sum(chain_strs.values()):,} 次')
print(f'几何行里文字占 {txt_bytes/geo_bytes:.1%}（{txt_bytes/1024:.0f}KB），其余是坐标与标点')
print(f'按「变了才写」估：{uniq_new/1024:.0f}KB，是现在的 {uniq_new/size:.1%}')
PY
