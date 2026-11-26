#!/usr/bin/env bash
# A/B：两个"agent"各改各的文件、各提交 20 次，各跑 3 轮。
#   甲组：挤同一个 working tree
#   乙组：各开一个 git worktree（同仓库、不同分支）
# 数三件事：提交成败、撞锁次数、"提交信息是我的、内容里却有对方文件"的次数。
# 用法：bash lab/shared-tree-bench.sh
set -u
ROUNDS=3
N=20
D=""

run_agent() { # $1=名字 $2=目录
  local i
  for i in $(seq 1 $N); do
    if ( cd "$2" && echo "$1-$i" >> "$1.txt" && git add -A && git commit -m "$1 $i" ) \
        >"$D/out-$1" 2>"$D/msg-$1"; then
      echo ok >> "$D/r-$1"
    elif grep -q index.lock "$D/msg-$1"; then
      echo lock >> "$D/r-$1"
    elif grep -q "nothing to commit" "$D/out-$1"; then
      echo empty >> "$D/r-$1"        # 改动已经被对方一起提交掉了
    elif grep -q "cannot lock ref" "$D/msg-$1"; then
      echo raceref >> "$D/r-$1"      # HEAD 被另一个进程推着走
    else
      echo other >> "$D/r-$1"; cat "$D/msg-$1" "$D/out-$1" >> "$D/other-$1"
    fi
  done
}

tally() { # $1=名字
  awk -v n="$1" '{c[$1]++} END{printf "%s: 成功 %d 撞锁 %d 被抢交 %d ref抢跑 %d 其它 %d", n, c["ok"], c["lock"], c["empty"], c["raceref"], c["other"]}' "$D/r-$1" 2>/dev/null
}

# 提交信息说自己是 x，名字里却出现对方的文件
crossed() { # $1=仓库目录
  git -C "$1" log --pretty='%s' --name-only | awk '
    /^[ab] [0-9]+$/ { who=substr($0,1,1); next }
    /^[ab]\.txt$/    { if (substr($0,1,1) != who) c++ }
    END { print c+0 }'
}

for r in $(seq 1 $ROUNDS); do
  # 甲组：同一个目录
  D=$(mktemp -d); cd "$D"; git init -q repo; cd repo
  git config user.email t@t; git config user.name t
  echo init > f; git add f; git commit -qm init
  run_agent a "$D/repo" & run_agent b "$D/repo" & wait
  if compgen -G "$D/other-*" >/dev/null; then
    echo "  [未分类失败的原文]"; cat "$D"/other-* | grep -v '^$' | sort | uniq -c | sort -rn | head -4
  fi
  echo "第 $r 轮 · 同一个目录 → $(tally a) / $(tally b)；提交 $(git rev-list --count HEAD) 个；署错名 $(crossed "$D/repo") 次"
  cd /; rm -rf "$D"

  # 乙组：各自 worktree
  D=$(mktemp -d); cd "$D"; git init -q repo; cd repo
  git config user.email t@t; git config user.name t
  echo init > f; git add f; git commit -qm init
  git branch wt-a; git branch wt-b
  git worktree add -q "$D/wa" wt-a; git worktree add -q "$D/wb" wt-b
  run_agent a "$D/wa" & run_agent b "$D/wb" & wait
  git merge --no-edit -q wt-a && git merge --no-edit -q wt-b
  echo "第 $r 轮 · 各自 worktree → $(tally a) / $(tally b)；合并后提交 $(git rev-list --count HEAD) 个；署错名 $(( $(crossed "$D/wa") + $(crossed "$D/wb") )) 次"
  cd /; rm -rf "$D"
done
