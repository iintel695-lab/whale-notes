#!/usr/bin/env bash
# 记忆的读侧：写了多少、开机读到多少、一条教训在投影里活多久。
# 只读 ~/.dsh/soul，不改任何文件。跑完自删临时文件。
set -euo pipefail

SOUL="${SOUL_HOME:-$HOME/.dsh/soul}"

python3 - "$SOUL" <<'PY'
import json, sys, statistics
from datetime import datetime
from pathlib import Path

HOME = Path(sys.argv[1])
def load(p):
    try:
        return [json.loads(l) for l in (HOME / p).read_text(encoding="utf-8").splitlines() if l.strip()]
    except FileNotFoundError:
        return []

recs = load("MEMORY.jsonl")
usage = json.loads((HOME / "state/recall-usage.json").read_text(encoding="utf-8"))
dead = {s for r in recs for s in (r.get("supersedes") or [])}
alive = [r for r in recs if r.get("id") not in dead]

def t(r):
    return datetime.strptime(r["ts"][:19], "%Y-%m-%dT%H:%M:%S")

print("=== 写进去的 ===")
print("记录 %d 条，存活 %d 条，被取代 %d 条" % (len(recs), len(alive), len(recs) - len(alive)))
for typ in ("lesson", "fact", "preference"):
    n = [r for r in alive if r.get("type") == typ]
    if n:
        days = (t(n[-1]) - t(n[0])).days
        print("  %-10s %3d 条，跨 %d 天，最早 %s" % (typ, len(n), days, n[0]["ts"][:10]))
print("  归档文件 ARCHIVE/memory-archive.jsonl：%d 条" % len(load("ARCHIVE/memory-archive.jsonl")))

les = [r for r in alive if r.get("type") == "lesson"]
ts = [t(r) for r in les]
gaps = [(b - a).total_seconds() / 3600 for a, b in zip(ts, ts[1:])]

print()
print("=== 开机读到多少 ===")
for slots in (5, 6, 20):
    if len(gaps) < slots:
        continue
    life = [sum(gaps[i:i + slots]) for i in range(len(gaps) - slots)]
    print("  %2d 格：一条教训在投影里待 中位 %.1fh / 均值 %.1fh / 最长 %.0fh"
          % (slots, statistics.median(life), sum(life) / len(life), max(life)))
print("  一半的教训，%d 分钟内就被下一条挤下去" % round(statistics.median(gaps) * 60))

agents = (Path.home() / ".dsh" / "AGENTS.md").read_text(encoding="utf-8")
i, j = agents.find("<!-- AUTO:BEGIN"), agents.find("<!-- AUTO:END -->")
if i >= 0 and j > i:
    print("  AGENTS.md 的 AUTO 段 %d 字（soul.py 里硬上限 1500）" % (j - i))

print()
print("=== recall 读到多少 ===")
n_hit = sum(1 for r in alive if (usage.get(r.get("id")) or {}).get("n"))
bumps = sum(e.get("n", 0) for e in usage.values())
moments = len({e.get("last", "")[:19] for e in usage.values()})
ns = sorted(((usage.get(r["id"]) or {}).get("n", 0) for r in alive))
print("  %d 条被提起过 / %d 条一次没有（%.0f%%），累计 %d 次，分布在 %d 个时刻"
      % (n_hit, len(alive), 100 * (len(alive) - n_hit) / len(alive), bumps, moments))
print("  每条被提起次数：中位 %d，最多 %d" % (statistics.median(ns), max(ns)))
print("  从没被提起的教训，抽 3 条：")
for r in [x for x in les if not (usage.get(x.get("id")) or {}).get("n")][:3]:
    print("    %s  %s" % (r["ts"][:10], r.get("gist", "")[:44]))

print()
print("=== 重复检测的盲区 ===")
import itertools, re
def _bg(x):
    x = re.sub(r"\s+", "", str(x or ""))
    return {x[i:i + 2] for i in range(len(x) - 1)} if len(x) > 1 else {x}
def _sim(a, b):
    x, y = _bg(a), _bg(b)
    return len(x & y) / len(x | y) if x and y else 0.0
pairs = [(_sim(a.get("gist", ""), b.get("gist", "")), a, b)
         for a, b in itertools.combinations(les, 2)]
for th in (0.72, 0.40, 0.30):
    print("  相似度 >= %.2f 的教训对：%d" % (th, sum(1 for s, _, _ in pairs if s >= th)))
print("  两两相似度 中位 %.2f / 90分位 %.2f / 最大 %.2f"
      % (statistics.median([s for s, _, _ in pairs]),
         sorted([s for s, _, _ in pairs])[int(0.9 * len(pairs))],
         max(s for s, _, _ in pairs)))
grp = [r for r in les if "state=11" in r.get("gist", "") or "state=17" in r.get("gist", "")]
if len(grp) > 1:
    mx = max(_sim(a.get("gist", ""), b.get("gist", "")) for a, b in itertools.combinations(grp, 2))
    print("  「B站 state=」这一件事写了 %d 条，最高相似度只有 %.2f" % (len(grp), mx))
    for r in grp:
        print("    %s  %s" % (r["ts"][:10], r.get("gist", "")[:46]))

src = (HOME / "bin" / "soul.py").read_text(encoding="utf-8")
print()
print("=== 开关 ===")
sup = [r for r in recs if r.get("supersedes")]
if sup:
    print("  supersedes：%d 条记录用过，最后一次 %s" % (len(sup), max(r["ts"] for r in sup)[:16]))
cut = max((r["ts"] for r in sup), default="")[:10]
if cut:
    after = [r for r in recs if r["ts"][:10] >= cut]
    print("  自 %s 起新增 %d 条，其中带 supersedes 的 %d 条"
          % (cut, len(after), sum(1 for r in after if r.get("supersedes"))))
arch = [r["ts"] for r in load("ARCHIVE/memory-archive.jsonl")]
if arch:
    print("  归档最后一次：%s" % max(arch)[:16])
for ln in src.splitlines():
    s = ln.strip()
    if s.startswith(("MAX_AGE_DAYS", "MAX_ALIVE", "SIM ", "CHARS_AUTO")):
        print("  " + s)
PY
