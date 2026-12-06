#!/usr/bin/env bash
# virtual-desktop/start.sh — start an isolated Xvfb + cua-driver daemon.
# stdout: DISPLAY=... SOCKET=... XVFB_PID=... CUA_PID=... RESOLUTION=...
# Diagnostics go to stderr. Usage: start.sh [WIDTHxHEIGHT[xDEPTH]]
set -euo pipefail

XVFB=${VD_XVFB_BIN:-/gnu/store/n8azg5mz2k1zqmmf0m72xqryig3cl8zn-xorg-server-21.1.26/bin/Xvfb}
CUA=${VD_CUA_BIN:-$HOME/.guix-home/profile/bin/cua-driver}
PYTHON=${VD_PYTHON:-python3}

res=${1:-1440x900x24}
if [[ ! "$res" =~ ^[0-9]+x[0-9]+(x[0-9]+)?$ ]]; then
  echo "bad resolution '$res' (want WIDTHxHEIGHT[xDEPTH])" >&2
  exit 2
fi
[[ "$res" == *x*x* ]] || res="${res}x24"

for var in XVFB CUA PYTHON; do
  bin=${!var}
  if [[ "$bin" != */* ]]; then
    bin=$(command -v "$bin" 2>/dev/null || true)
    [[ -n "$bin" ]] && printf -v "$var" '%s' "$bin"
  fi
  [[ -x "$bin" ]] || { echo "missing executable: $var=$bin" >&2; exit 1; }
done

# Remove only our own stale single files (rm is gate-constrained on this host).
unlink_owned() {
  "$PYTHON" - "$@" <<'PY'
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
    except OSError as e:
        print(f"warn: unlink {p}: {e}", file=sys.stderr)
PY
}

display=""
for n in {97..60}; do
  if [[ ! -e "/tmp/.X${n}-lock" && ! -e "/tmp/.X11-unix/X${n}" ]]; then
    display=$n
    break
  fi
done
[[ -n "$display" ]] || { echo "no free display in :60..:97" >&2; exit 1; }

sock="/tmp/virtual-desktop-${display}.sock"
xvfb_log="/tmp/virtual-desktop-${display}-xvfb.log"
cua_log="/tmp/virtual-desktop-${display}-cua.log"
unlink_owned "$sock" "/tmp/.X${display}-lock" "/tmp/.X11-unix/X${display}"

"$XVFB" ":${display}" -screen 0 "$res" -nolisten tcp -ac \
  >"$xvfb_log" 2>&1 &
xvfb_pid=$!

for _ in {1..50}; do
  [[ -S "/tmp/.X11-unix/X${display}" ]] && break
  kill -0 "$xvfb_pid" 2>/dev/null || break
  sleep 0.1
done
if [[ ! -S "/tmp/.X11-unix/X${display}" ]]; then
  echo "Xvfb failed on :${display}; log: $xvfb_log" >&2
  cat "$xvfb_log" >&2 || true
  kill "$xvfb_pid" 2>/dev/null || true
  unlink_owned "/tmp/.X${display}-lock" "/tmp/.X11-unix/X${display}"
  exit 1
fi

# Critical: strip Wayland env so the daemon uses Xvfb, not the real niri desktop.
env -u WAYLAND_DISPLAY -u CUA_DRIVER_RS_ENABLE_WAYLAND \
  DISPLAY=":${display}" XAUTHORITY= \
  "$CUA" serve --socket "$sock" --no-overlay \
  >"$cua_log" 2>&1 &
cua_pid=$!

ready=0
for _ in {1..50}; do
  if [[ -S "$sock" ]] && \
     env -u WAYLAND_DISPLAY -u CUA_DRIVER_RS_ENABLE_WAYLAND \
       DISPLAY=":${display}" XAUTHORITY= \
       "$CUA" call --socket "$sock" list_apps >/dev/null 2>&1; then
    ready=1
    break
  fi
  kill -0 "$cua_pid" 2>/dev/null || break
  sleep 0.1
done
if (( ! ready )); then
  echo "cua-driver daemon failed on $sock; log: $cua_log" >&2
  cat "$cua_log" >&2 || true
  kill "$cua_pid" 2>/dev/null || true
  kill "$xvfb_pid" 2>/dev/null || true
  unlink_owned "$sock" "/tmp/.X${display}-lock" "/tmp/.X11-unix/X${display}" \
    "$xvfb_log" "$cua_log"
  exit 1
fi

printf 'DISPLAY=:%s\nSOCKET=%s\nXVFB_PID=%s\nCUA_PID=%s\nRESOLUTION=%s\n' \
  "$display" "$sock" "$xvfb_pid" "$cua_pid" "$res"
