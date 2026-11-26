#!/usr/bin/env bash
# 复现：让三个 agent 并行改同一个仓库时，worktree 会踩到的坑。
# 全部在 mktemp 目录里跑，跑完自删，不碰当前仓库。
# 用法：bash lab/worktree-traps.sh
set -u
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T"

git init -q repo && cd repo
git config user.email lab@local && git config user.name lab
printf 'node_modules/\n' > .gitignore
echo "print('hi')" > app.py
printf '## 1.0\n' > CHANGELOG.md
mkdir -p node_modules/left-pad && echo "module.exports=1" > node_modules/left-pad/index.js
git add -A && git commit -qm init
git branch feat/a && git branch feat/b

echo "== 坑 1：同一条分支开第二个 worktree =="
git worktree add -q ../wt-a feat/a
git worktree add ../wt-b-try feat/a 2>&1 | tail -1

echo
echo "== 坑 2：.gitignore 里的东西不会跟过去 =="
ls ../wt-a/node_modules 2>&1 | tail -1

echo
echo "== 坑 3：两条分支都往 CHANGELOG 末尾追加 =="
cd ../wt-a && printf '## 1.1\n- 左补丁\n' >> CHANGELOG.md && git commit -qam "a: changelog"
cd "$T/repo" && git worktree add -q ../wt-b feat/b
cd ../wt-b && printf '## 1.1\n- 右补丁\n' >> CHANGELOG.md && git commit -qam "b: changelog"
cd "$T/repo"
git merge --no-edit feat/a >/dev/null
git merge --no-edit feat/b 2>&1 | grep -E 'CONFLICT|Automatic merge' | head -2
echo "冲突文件: $(git diff --name-only --diff-filter=U | tr '\n' ' ')"
git merge --abort

echo
echo "== 对照：同一棵树只有一把 index，第二个写操作就得等 =="
: > .git/index.lock        # 假装另一个进程正拿着锁
echo "x" >> app.py
git commit -qam "抢锁" 2>&1 | head -2
rm -f .git/index.lock
echo "（同一棵树上，同一时刻只有一个 index，也就只有一个能写）"

echo
echo "== 对照：每个 worktree 一把自己的 index =="
ls -d .git/worktrees/*/ 2>/dev/null | while read -r w; do
  echo "  $w -> $(ls "$w" | tr '\n' ' ')"
done
echo "N 个 worktree = N 份 working tree + N 个 index，互不相干；合并那条线上才第一次碰面。"
