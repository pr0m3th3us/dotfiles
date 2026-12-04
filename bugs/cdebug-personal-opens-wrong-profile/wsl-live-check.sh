#!/usr/bin/env bash
# Live check of the cdebug profile fix on a real WSL machine (Windows Chrome).
# Uses a unique throwaway profile, 'cdebug-livecheck-<pid>-<rand>', and removes it at the end. It asks two
# questions, because only a person can see whether a window came to the front.
#
# Usage (from WSL, after pulling the fix): bash bugs/cdebug-personal-opens-wrong-profile/wsl-live-check.sh

set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd -P)"
CD="$HERE/../../common/.local/bin/chrome-debug"
NAME="cdebug-livecheck-$$-$RANDOM"
PASS=0 FAIL=0 DIR="" PORT="" STARTED=0

[ -n "${WSL_DISTRO_NAME:-}" ] || grep -qi microsoft /proc/version 2>/dev/null || { echo "Run this inside WSL." >&2; exit 1; }
if "$CD" --list | awk 'NR > 1 { print $1 }' | grep -iqx "$NAME"; then
  echo "A profile named $NAME already exists; remove it first." >&2
  exit 1
fi

cleanup() {
  [ "$STARTED" -eq 1 ] && "$CD" --stop "$NAME" >/dev/null 2>&1
  # Only ever this script's own folder. Windows can hold files for a moment after exit.
  case "$DIR" in
    */.chrome-debug-"$NAME")
      for _ in 1 2 3 4 5; do rm -rf -- "$DIR" 2>/dev/null && break; sleep 1; done
      [ -e "$DIR" ] && echo "Could not remove $DIR; delete it by hand." ;;
  esac
}
trap cleanup EXIT

result() { if [ "$1" -eq 0 ]; then PASS=$((PASS + 1)); echo "  ok    $2"; else FAIL=$((FAIL + 1)); echo "  FAIL  $2"; fi; }
ask() { local a; read -r -p "  $1 [y/n] " a; [ "$a" = y ]; }

echo "1. an unknown name creates nothing"
out="$("$CD" "$NAME" 2>&1)"; rc=$?
printf '%s\n' "$out"
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q -- "--new $NAME"; then
  result 0 "refused, with the --new hint"
else
  result 1 "refused, with the --new hint"
  echo "Aborting: step 1 did not refuse '$NAME'; refusing to continue or delete anything." >&2
  exit 1
fi

echo "2. --new starts Windows Chrome"
STARTED=1
out="$("$CD" --new "$NAME" 2>&1)"; rc=$?
printf '%s\n' "$out"
result "$rc" "launched"
DIR="$(printf '%s\n' "$out" | sed -n 's/^ *Profile: *\([^(]*[^( ]\).*/\1/p' | head -1)"
PORT="$(printf '%s\n' "$out" | sed -n 's/.*active on port \([0-9]*\).*/\1/p' | head -1)"
[ "$rc" -eq 0 ] || exit 1

echo "3. list and status see it"
"$CD" --list | grep "^$NAME .*● port $PORT"; result $? "listed as running on port $PORT"
"$CD" --status "$NAME" >/dev/null; result $? "status succeeds"

# If Windows kept Chrome in the background, try the other way of raising it, so the
# answer says what a follow-up fix should do.
try_app_activate() {
  local pid
  pid="$(powershell.exe -NoProfile -Command "(Get-NetTCPConnection -LocalPort $PORT -State Listen).OwningProcess | Select-Object -First 1" | tr -d '\r')"
  powershell.exe -NoProfile -Command "(New-Object -ComObject WScript.Shell).AppActivate($pid)" | tr -d '\r'
  if ask "Did it come to the front now (AppActivate fallback)?"; then
    echo "  note  AppActivate raises it where DevTools activation did not"
  else
    echo "  note  AppActivate does not raise it either"
  fi
}

echo "4. attach brings the window forward"
read -r -p "  Leave the test Chrome behind this terminal, then press Enter. " _
"$CD" "$NAME" open; result $? "attach exits 0"
if ask "Did the test Chrome window come to the front?"; then result 0 "raised from behind"; else result 1 "raised from behind"; try_app_activate; fi

echo "5. attach restores a minimised window"
read -r -p "  Minimise the test Chrome window, then press Enter. " _
"$CD" "$NAME" >/dev/null; result $? "attach exits 0"
if ask "Was the window restored and brought to the front?"; then result 0 "restored"; else result 1 "restored"; try_app_activate; fi

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
