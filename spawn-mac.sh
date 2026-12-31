#!/bin/bash
# spawn-mac.sh — fresh-session agent loop for macOS (bash 3.2 compatible)
#
# Idea (from karpathy/autoresearch, adapted for a session-limited agent
# like Codex + Pirten astra: 250K context / 100 calls per session):
# instead of one long conversation that must hand off when it fills up,
# every iteration is a brand-new agent session. State lives in files:
#   program.md   stable rules: goal, boundaries, acceptance criteria
#   STATE.md     current progress + exact next step (kept small, rewritten)
#   TASKS.md     queue, one checkbox per session-sized task
#   QUESTIONS.md decisions only the human can make (agent skips, not stalls)
#   LOG.md       append-only history (new sessions do NOT read it all)
#
# Usage:
#   bash spawn-mac.sh init  <project-dir>
#   bash spawn-mac.sh run   <project-dir> [--max-iterations N]
#                                         [--max-minutes M]
#                                         [--iter-timeout-minutes T]
#   bash spawn-mac.sh status <project-dir>
#   bash spawn-mac.sh stop   <project-dir> [--now]
#
# Agent command: prompt arrives on stdin, cwd is the project dir.
#   Default: codex exec --sandbox workspace-write -C <dir> -
#   Override with SPAWN_AGENT_CMD='your command' (also used for tests).
#   Extra codex flags via SPAWN_CODEX_FLAGS='...' (check `codex exec --help`
#   on your machine first; flags change between versions).

set -u

MAX_ITERATIONS=20
MAX_MINUTES=360
ITER_TIMEOUT_MINUTES=45
NO_PROGRESS_LIMIT=2

usage() {
  echo "Usage:"
  echo "  $0 init   <project-dir>"
  echo "  $0 run    <project-dir> [--max-iterations N] [--max-minutes M] [--iter-timeout-minutes T]"
  echo "  $0 status <project-dir>"
  echo "  $0 stop   <project-dir> [--now]"
  exit 1
}

now_epoch() { date +%s; }
stamp() { date "+%Y-%m-%d %H:%M:%S"; }

# Portable file fingerprint (cksum exists on macOS and Linux).
fingerprint() {
  cat "$1/STATE.md" "$1/TASKS.md" 2>/dev/null | cksum | awk '{print $1"-"$2}'
}

count_open_tasks() {
  grep -c '^- \[ \]' "$1/TASKS.md" 2>/dev/null || true
}

count_done_tasks() {
  grep -c '^- \[x\]' "$1/TASKS.md" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# init
# ---------------------------------------------------------------------------

write_if_missing() {
  # $1 = path, stdin = content
  if [ -e "$1" ]; then
    echo "  keep existing $1"
    cat > /dev/null
  else
    cat > "$1"
    echo "  created $1"
  fi
}

cmd_init() {
  [ $# -ge 1 ] || usage
  local dir="$1"
  mkdir -p "$dir"
  dir="$(cd "$dir" && pwd)"
  echo "Initializing spawn-mac project in $dir"

  write_if_missing "$dir/program.md" <<'EOF'
# program — <本轮目标一句话>

你是无状态的执行者。每一轮都是全新会话，靠文件续命，不靠记忆。
Domino 不在场时不要等他：能自己定的自己定，要他拍板的写进
QUESTIONS.md 然后跳去做下一块独立任务。

## 目标

<要达成什么，验收标准是什么。写到能机械判断做完没有。>

## 边界（锁死，不许越）

- 只改：<允许修改的路径，逐个列>
- 不碰：数据库迁移、生产配置、部署脚本、.env* 和密钥、
  价格/菜单/库存/支付等经营数据（除非目标明确写了）。
- 不合并 main、不 push、不发版。产物是等 Domino 审的分支。
- 不连生产数据库写数据，不造测试数据。
- 不装新依赖，不升级依赖版本。

## 每轮的规矩

1. 只做 TASKS.md 里第一块没打勾、且不被 QUESTIONS.md 阻塞的任务。
   一块任务的目标规模：40 次工具调用内做完。做不完就拆：
   把剩余部分写成新任务追加到 TASKS.md，本轮先收尾。
2. 做完必须验证：<验证命令>。没验证就直说没验证，不许报完成。
3. 收尾三件事，缺一不可：
   - TASKS.md 里把这块打勾（或注明为什么没做完）；
   - STATE.md 覆盖重写到最新状态（保持在约 120 行内）；
   - LOG.md 追加一行：时间 | 任务 | 结果 | 验证情况。
4. 如果在 git 仓库里且本轮改了代码：在当前分支提交，
   提交信息写清做了什么。当前分支是 main/master 时不要提交，
   在 STATE.md 里注明并停下来等 Domino。
EOF

  write_if_missing "$dir/worker.md" <<'EOF'
# worker — 执行者规矩（每轮会话先读这份，再读 program/STATE/TASKS）

规矩只放这一份文件。派单 brief 只写目标和任务，不复述规矩；
规矩要改就改这里，下一轮新会话自动生效。

## 开工

1. 先在 STATE.md 顶部写清两行：本轮目标（Domino 要什么）、
   满足它的最小改动。写不清就说明任务没拆对，先拆再动手。
2. 按任务类型套 playbook，步骤原样抄进本轮清单，不许改步骤：
   - 修 bug → playbooks/bug-fix.md
   - 做功能 → playbooks/feature.md
   - 其他 → program.md 的每轮规矩
3. 能跑个小实验定下来的分歧，不要写进 QUESTIONS.md 等人，
   先做原型验证，再带着结果继续。

## 修复纪律

- 同一个前提下修两次都失败：停。把前提写进 STATE.md，
  直接验证前提本身，不许写第三个假设它成立的补丁。
- 修复轮是新会话：只信原 brief、后续指令、上一轮报告和分支，
  不继承上一轮的猜测。报告里没标证据等级的结论当没说。
- 修根因，不加守卫掩盖症状；守卫只在它处理的状态本身合法时才加。

## 证据等级

每条结论标一个等级，写进 STATE.md 和 LOG.md：
- measured：实测过，附命令和结果
- inferred：从代码/文档推断，没实测
- guess：猜的
不许把自己能跑的检查甩给 Domino。没验证就直说没验证。

## 收尾

- TASKS 打勾、STATE 覆盖重写、LOG 追加一行，缺一不可。
- 报告开头复述目标和最小改动，再说做了什么、证据等级。
- 同一条指令写到第二次，就把它变成测试/lint/脚本，别再写散文。
EOF

  mkdir -p "$dir/playbooks"
  write_if_missing "$dir/playbooks/bug-fix.md" <<'EOF'
# playbook: bug fix（步骤原样执行，不许改）

1. 复现：写出能稳定触发的最小步骤或失败测试，贴出实际输出。
   复现不了就停，把已试的写进 STATE.md，不许凭猜修。
2. 定位：追到第一个出错的地方，写清根因和证据等级。
3. 修：最小改动修根因。同一前提失败两次 → 回 worker.md 修复纪律。
4. 验证：复现步骤转绿 + 相关测试全过，贴命令和结果（measured）。
5. 防回归：能加测试就加，断言行为不断言实现。
EOF

  write_if_missing "$dir/playbooks/feature.md" <<'EOF'
# playbook: feature（步骤原样执行，不许改）

1. 先定数据形状：核心类型/表结构/接口签名写进 STATE.md，再写逻辑。
2. 拆可验证的小块：每块结束都有一个能跑的检查，逐块验证再进下一块。
3. 先删后加：要替换旧路径，先迁调用方、删旧的，再加新的，不留兼容层。
4. 验证：类型检查 + 相关测试 + 真实入口走一遍（页面/命令），
   贴命令和结果（measured）。编译过不算验证。
5. 边界：校验放系统边界，内部信任类型；非法状态用类型挡住。
EOF

  write_if_missing "$dir/STATE.md" <<'EOF'
# STATE（每轮覆盖重写，保持小）

- 目标：<一句话>
- 分支/提交：<branch @ commit>
- 已完成：<最近完成的一两件，细节看 LOG.md>
- 正在做：<当前任务编号和一句话>
- 下一步：<下一轮会话第一件事，具体到文件和动作>
- 卡住/风险：<没有就写无>
- 上次验证：<命令 + 结果 + 时间>
EOF

  write_if_missing "$dir/TASKS.md" <<'EOF'
# TASKS（一块 = 一个会话能做完的量）

- [ ] T1 <第一块任务，写清做到什么程度算完>
- [ ] T2 <第二块>
EOF

  write_if_missing "$dir/QUESTIONS.md" <<'EOF'
# QUESTIONS（只有 Domino 能拍板的，答完把答案写在问题下面）

EOF

  write_if_missing "$dir/LOG.md" <<'EOF'
# LOG（只追加，新会话不用全读）

EOF

  mkdir -p "$dir/.spawn-mac/logs"

  if [ -d "$dir/.git" ]; then
    local branch
    branch="$(cd "$dir" && git rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"
    echo "  git branch: $branch"
    case "$branch" in
      main|master)
        echo "  WARNING: you are on $branch. Recommended: dedicated branch/worktree"
        echo "           e.g. git checkout -b autoresearch/<tag>"
        ;;
    esac
  fi

  echo "Next: fill in program.md / STATE.md / TASKS.md, then:"
  echo "  bash spawn-mac.sh run $dir"
}

# ---------------------------------------------------------------------------
# run
# ---------------------------------------------------------------------------

build_prompt() {
  # $1 = project dir, $2 = iteration number
  cat <<EOF
Read worker.md in the current directory before anything else. Then read
program.md, STATE.md, TASKS.md and QUESTIONS.md (and AGENTS.md if it
exists). Do NOT read LOG.md in full; only tail it if STATE.md points
you there.

Open by writing two lines at the top of STATE.md: the goal (what
Domino wants) and the smallest change that meets it. Match the task
to a playbook in playbooks/ (bug-fix, feature) and copy its steps
verbatim into your working list; do not edit the steps. Label every
conclusion measured, inferred, or guess. If two fixes under the same
premise have failed, stop and test the premise itself instead of
writing a third patch that assumes it.

This is iteration $2 of an unattended loop. Every iteration is a fresh
session; the files above are your entire memory.

Do exactly one task: the first unchecked task in TASKS.md that is not
blocked by an unanswered question in QUESTIONS.md. Follow program.md
boundaries strictly. Aim to finish within ~40 tool calls; if the task
is bigger, split the remainder into new TASKS.md entries and finish a
clean slice now.

Before you exit, all three are mandatory:
1. Check off the task in TASKS.md (or note why it is not done).
2. Rewrite STATE.md to the current state (keep it under ~120 lines),
   with an exact next step for the next fresh session.
3. Append one line to LOG.md: time | task | result | verification.

If you need a human decision, write it to QUESTIONS.md and pick the
next independent task instead of stalling. If no task is available,
say so in STATE.md and exit. Do not merge, push, deploy, or touch
production data.
EOF
}

run_agent_once() {
  # $1 = project dir, $2 = prompt file, $3 = log file, $4 = timeout seconds
  # Returns agent exit code, or 124 on timeout.
  local dir="$1" prompt_file="$2" log_file="$3" timeout_s="$4"
  local pid waited=0

  if [ -n "${SPAWN_AGENT_CMD:-}" ]; then
    ( cd "$dir" && bash -c "$SPAWN_AGENT_CMD" < "$prompt_file" ) > "$log_file" 2>&1 &
  else
    # SPAWN_CODEX_FLAGS, when set, replaces the default sandbox flag
    # (older/newer codex versions name it differently).
    local codex_flags="${SPAWN_CODEX_FLAGS:---sandbox workspace-write}"
    # shellcheck disable=SC2086
    codex exec $codex_flags \
      -C "$dir" -o "$dir/.spawn-mac/last-message.txt" - \
      < "$prompt_file" > "$log_file" 2>&1 &
  fi
  pid=$!
  echo "$pid" > "$dir/.spawn-mac/agent.pid"

  while kill -0 "$pid" 2>/dev/null; do
    if [ "$waited" -ge "$timeout_s" ]; then
      echo "[spawn-mac] iteration timed out after ${timeout_s}s, killing agent" >> "$log_file"
      kill "$pid" 2>/dev/null
      sleep 5
      kill -9 "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      return 124
    fi
    sleep 2
    waited=$((waited + 2))
  done
  wait "$pid"
  return $?
}

cmd_run() {
  [ $# -ge 1 ] || usage
  local dir="$1"; shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --max-iterations) MAX_ITERATIONS="$2"; shift 2 ;;
      --max-minutes) MAX_MINUTES="$2"; shift 2 ;;
      --iter-timeout-minutes) ITER_TIMEOUT_MINUTES="$2"; shift 2 ;;
      *) echo "unknown option: $1" >&2; usage ;;
    esac
  done

  [ -d "$dir" ] || { echo "no such directory: $dir" >&2; exit 1; }
  dir="$(cd "$dir" && pwd)"
  local f
  for f in program.md STATE.md TASKS.md; do
    [ -f "$dir/$f" ] || { echo "missing $dir/$f — run init first" >&2; exit 1; }
  done
  mkdir -p "$dir/.spawn-mac/logs"

  # Single-instance lock.
  if ! mkdir "$dir/.spawn-mac/lock" 2>/dev/null; then
    echo "another spawn-mac run holds the lock for $dir" >&2
    echo "if it is stale, remove $dir/.spawn-mac/lock" >&2
    exit 1
  fi
  echo $$ > "$dir/.spawn-mac/pid"
  rm -f "$dir/.spawn-mac/STOP"
  # shellcheck disable=SC2064
  trap "rm -rf '$dir/.spawn-mac/lock'" EXIT INT TERM

  local start deadline iter=0 no_progress=0 reason=""
  start=$(now_epoch)
  deadline=$((start + MAX_MINUTES * 60))

  echo "[spawn-mac] $(stamp) start dir=$dir max_iter=$MAX_ITERATIONS max_min=$MAX_MINUTES"

  while :; do
    if [ -e "$dir/.spawn-mac/STOP" ]; then reason="stop-file"; break; fi
    if [ "$iter" -ge "$MAX_ITERATIONS" ]; then reason="max-iterations"; break; fi
    if [ "$(now_epoch)" -ge "$deadline" ]; then reason="max-minutes"; break; fi
    local open_tasks
    open_tasks=$(count_open_tasks "$dir")
    if [ "$open_tasks" -eq 0 ]; then reason="tasks-done"; break; fi

    iter=$((iter + 1))
    echo "$iter" > "$dir/.spawn-mac/iteration"
    local prompt_file="$dir/.spawn-mac/prompt.txt"
    local log_file
    log_file=$(printf '%s/.spawn-mac/logs/iter-%03d.log' "$dir" "$iter")
    build_prompt "$dir" "$iter" > "$prompt_file"

    local before after rc
    before=$(fingerprint "$dir")
    echo "[spawn-mac] $(stamp) iteration $iter (open tasks: $open_tasks) log: $log_file"
    run_agent_once "$dir" "$prompt_file" "$log_file" $((ITER_TIMEOUT_MINUTES * 60))
    rc=$?
    after=$(fingerprint "$dir")

    if [ "$before" = "$after" ]; then
      no_progress=$((no_progress + 1))
      echo "[spawn-mac] iteration $iter made no file progress (rc=$rc, streak $no_progress/$NO_PROGRESS_LIMIT)"
      if [ "$no_progress" -ge "$NO_PROGRESS_LIMIT" ]; then
        reason="no-progress"
        break
      fi
    else
      no_progress=0
      echo "[spawn-mac] iteration $iter done (rc=$rc)"
    fi
    sleep 2
  done

  local done_tasks open_tasks
  done_tasks=$(count_done_tasks "$dir")
  open_tasks=$(count_open_tasks "$dir")
  {
    echo "spawn-mac summary $(stamp)"
    echo "reason: $reason"
    echo "iterations run: $iter"
    echo "tasks done: $done_tasks, still open: $open_tasks"
    echo "questions file: $dir/QUESTIONS.md"
    echo "logs: $dir/.spawn-mac/logs/"
    echo "not merged, not pushed, not deployed — human reviews the branch"
  } | tee "$dir/.spawn-mac/summary.txt"
}

# ---------------------------------------------------------------------------
# status / stop
# ---------------------------------------------------------------------------

cmd_status() {
  [ $# -ge 1 ] || usage
  local dir
  dir="$(cd "$1" && pwd)"
  echo "project: $dir"
  if [ -f "$dir/.spawn-mac/pid" ] && kill -0 "$(cat "$dir/.spawn-mac/pid")" 2>/dev/null; then
    echo "runner: alive (pid $(cat "$dir/.spawn-mac/pid"), iteration $(cat "$dir/.spawn-mac/iteration" 2>/dev/null || echo '?'))"
  else
    echo "runner: not running"
  fi
  echo "tasks: $(count_done_tasks "$dir") done, $(count_open_tasks "$dir") open"
  [ -f "$dir/.spawn-mac/summary.txt" ] && { echo "--- last summary"; cat "$dir/.spawn-mac/summary.txt"; }
  local last_log
  last_log=$(ls -t "$dir/.spawn-mac/logs/" 2>/dev/null | head -1)
  if [ -n "$last_log" ]; then
    echo "--- tail of $last_log"
    tail -n 15 "$dir/.spawn-mac/logs/$last_log"
  fi
}

cmd_stop() {
  [ $# -ge 1 ] || usage
  local dir now=0
  dir="$(cd "$1" && pwd)"; shift
  [ "${1:-}" = "--now" ] && now=1
  mkdir -p "$dir/.spawn-mac"
  touch "$dir/.spawn-mac/STOP"
  if [ "$now" -eq 1 ]; then
    if [ -f "$dir/.spawn-mac/agent.pid" ]; then
      kill "$(cat "$dir/.spawn-mac/agent.pid")" 2>/dev/null && echo "killed current agent session"
    fi
    if [ -f "$dir/.spawn-mac/pid" ]; then
      kill "$(cat "$dir/.spawn-mac/pid")" 2>/dev/null && echo "killed runner"
    fi
  else
    echo "STOP file set: current iteration finishes, then the loop exits."
    echo "use --now to kill immediately."
  fi
}

case "${1:-}" in
  init)   shift; cmd_init "$@" ;;
  run)    shift; cmd_run "$@" ;;
  status) shift; cmd_status "$@" ;;
  stop)   shift; cmd_stop "$@" ;;
  *) usage ;;
esac
