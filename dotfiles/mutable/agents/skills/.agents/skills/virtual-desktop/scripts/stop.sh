#!/usr/bin/env bash
# virtual-desktop/stop.sh — stop a virtual desktop started by start.sh.
# Accepts start.sh output as positional KEY=VALUE args or on stdin, or flags:
#   stop.sh --display :97 --socket /tmp/virtual-desktop-97.sock \
#           --xvfb-pid 12345 --cua-pid 12346
set -uo pipefail

PYTHON=${VD_PYTHON:-python3}

usage() {
  cat >&2 <<'EOF'
usage: stop.sh [--display :N] [--socket PATH] [--xvfb-pid PID] [--cua-pid PID]
       stop.sh 'DISPLAY=:97' 'SOCKET=/tmp/virtual-desktop-97.sock' \
               'XVFB_PID=12345' 'CUA_PID=12346'
       start.sh | stop.sh
EOF
}

display=""; sock=""; xvfb_pid=""; cua_pid=""

setkv() {
  case "$1" in
    DISPLAY=*)   display=${1#DISPLAY=} ;;
    SOCKET=*)    sock=${1#SOCKET=} ;;
    XVFB_PID=*)  xvfb_pid=${1#XVFB_PID=} ;;
    CUA_PID=*)   cua_pid=${1#CUA_PID=} ;;
    RESOLUTION=*) : ;;
    *) return 1 ;;
  esac
  return 0
}

if (( $# )); then
  while (( $# )); do
    case "$1" in
      -h|--help) usage; exit 0 ;;
      --display)    [[ $# -ge 2 ]] || { usage; exit 2; }; display=$2; shift 2 ;;
      --display=*)  display=${1#--display=}; shift ;;
      --socket)     [[ $# -ge 2 ]] || { usage; exit 2; }; sock=$2; shift 2 ;;
      --socket=*)   sock=${1#--socket=}; shift ;;
      --xvfb-pid)   [[ $# -ge 2 ]] || { usage; exit 2; }; xvfb_pid=$2; shift 2 ;;
      --xvfb-pid=*) xvfb_pid=${1#--xvfb-pid=}; shift ;;
      --cua-pid)    [[ $# -ge 2 ]] || { usage; exit 2; }; cua_pid=$2; shift 2 ;;
      --cua-pid=*)  cua_pid=${1#--cua-pid=}; shift ;;
      *=*) setkv "$1" || { echo "unknown arg: $1" >&2; exit 2; }; shift ;;
      *) echo "unknown arg: $1" >&2; usage; exit 2 ;;
    esac
  done
elif [[ ! -t 0 ]]; then
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    setkv "$line" || echo "ignoring stdin line: $line" >&2
  done
else
  usage
  exit 2
fi

[[ "$display" =~ ^:[0-9]+$ ]] || { echo 'missing/invalid DISPLAY (want :N)' >&2; exit 2; }
n=${display#:}

kill_pid() {
  local pid=$1 expect=$2 label=$3 cmd
  [[ -n "$pid" ]] || return 0
  [[ "$pid" =~ ^[0-9]+$ ]] || { echo "invalid $label pid: $pid" >&2; return 0; }
  [[ -d "/proc/$pid" ]] || { echo "$label $pid: already gone"; return 0; }
  cmd=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)
  case "$cmd" in
    *"$expect"*) ;;
    *) echo "$label $pid: cmdline mismatch, skipping ($cmd)" >&2; return 0 ;;
  esac
  kill "$pid" 2>/dev/null || true
  for _ in {1..30}; do
    [[ ! -d "/proc/$pid" ]] && break
    sleep 0.1
  done
  if [[ -d "/proc/$pid" ]]; then
    echo "$label $pid: forcing SIGKILL" >&2
    kill -9 "$pid" 2>/dev/null || true
    sleep 0.2
  fi
  echo "$label $pid: stopped"
}

kill_pid "$cua_pid"  "cua-driver" "cua-driver"
kill_pid "$xvfb_pid" "Xvfb"       "Xvfb"

"$PYTHON" - "$sock" "/tmp/.X${n}-lock" "/tmp/.X11-unix/X${n}" \
  "/tmp/virtual-desktop-${n}-xvfb.log" "/tmp/virtual-desktop-${n}-cua.log" <<'PY'
import os, sys
for p in sys.argv[1:]:
    if not p:
        continue
    try:
        st = os.lstat(p)
    except FileNotFoundError:
        continue
    except OSError as e:
        print(f"warn: lstat {p}: {e}", file=sys.stderr)
        continue
    if st.st_uid != os.getuid():
        print(f"warn: skip {p}: not owned by current user", file=sys.stderr)
        continue
    try:
        os.unlink(p)
        print(f"removed {p}")
    except OSError as e:
        print(f"warn: unlink {p}: {e}", file=sys.stderr)
PY

echo "virtual desktop ${display} closed"
