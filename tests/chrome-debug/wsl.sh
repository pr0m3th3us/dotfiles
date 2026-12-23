#!/usr/bin/env bash
# WSL code paths of common/.local/bin/chrome-debug, with Windows Chrome.
#
# The Windows side is simulated: stand-ins for cmd.exe, wslpath, powershell.exe and
# chrome.exe, with a Windows profile root under a temporary directory. This tests what
# the launcher asks Windows and how it reads the answers (CRLF included), not Windows
# itself; for that run the live check on a real WSL machine.
#
# Usage: tests/chrome-debug/wsl.sh   (Linux or WSL; needs curl and a /mnt/c directory)
# Nothing outside a temporary directory is touched.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd -P)"
REPO="$(cd "$HERE/../.." && pwd -P)"
CD="$REPO/common/.local/bin/chrome-debug"

command -v curl >/dev/null 2>&1 || { echo "skip: curl is required" >&2; exit 0; }
[ -r /proc/net/tcp ] && [ -d /mnt/c ] || { echo "skip: needs Linux /proc and /mnt/c (WSL, or a Linux container)" >&2; exit 0; }

T="$(mktemp -d "${TMPDIR:-/tmp}/chrome-debug-wsl.XXXXXX")"
T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
WIN="$T/win/Users/t"           # %USERPROFILE%, seen from WSL
H="$T/home"                    # the Linux home
mkdir -p "$T/bin" "$T/tmp" "$T/work"

cat > "$T/bin/cmd.exe" <<'STUB'
#!/usr/bin/env bash
case "$*" in *USERPROFILE*) printf '%s\r\n' 'C:\Users\t' ;; esac
STUB
cat > "$T/bin/wslpath" <<STUB
#!/usr/bin/env bash
flag="\$1" p="\$2"
case "\$flag" in
  -u) p="\${p//\\\\//}"; printf '%s\n' "\${p/#C:\/Users\/t/$WIN}" ;;
  -w) p="\${p/#${WIN//\//\\/}/C:/Users/t}"; printf '%s\n' "\${p//\//\\\\}" ;;
esac
STUB
cat > "$T/chrome.exe" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$@" >> "$T/launched"
STUB
# Windows state: $T/sessions holds "pid port windows-dir" rows for running browsers.
cat > "$T/bin/powershell.exe" <<STUB
#!/usr/bin/env bash
T="$T"
STUB
cat >> "$T/bin/powershell.exe" <<'STUB'
script="${!#}"
printf '%s\n---\n' "$script" >> "$T/ps-scripts"
touch "$T/sessions"
port=""
[[ "$script" =~ -LocalPort\ ([0-9]+) ]] && port="${BASH_REMATCH[1]}"
pid_on() { awk -v p="$1" '$2 == p { print $1; exit }' "$T/sessions"; }
case "$script" in
  *Get-CimInstance*)
    while read -r pid p dir; do printf 'windows\t%s\t%s\t%s\r\n' "$pid" "$p" "$dir"; done < "$T/sessions" ;;
  *Invoke-WebRequest*)
    [ -n "$(pid_on "$port")" ] || exit 7
    [[ "$script" =~ -Method\ ([A-Z]+)\ -Uri\ \$env:CDP_URI ]] || exit 2
    method="${BASH_REMATCH[1]}"
    case ":${WSLENV:-}:" in *:CDP_URI:*) ;; *) exit 2 ;; esac
    [[ "${CDP_URI:-}" =~ ^http://127\.0\.0\.1:[0-9]+(/.*)$ ]] || exit 2
    path="${BASH_REMATCH[1]}"
    printf '%s %s\n' "$method" "$path" >> "$T/requests"
    case "$path" in
      /json/version) printf '{"Browser": "Chrome/1.0",\r\n "webSocketDebuggerUrl": "ws://127.0.0.1/x"}\r\n' ;;
      /json/list)
        if [ -f "$T/list-json" ]; then
          cat "$T/list-json"
        else
          printf '[ {\r\n "id": "ABC",\r\n "title": "t",\r\n "type": "page",\r\n "url": "about:blank"\r\n } ]\r\n'
        fi ;;
      /json/activate/*) [ -e "$T/fail-activate" ] && exit 2; printf 'Target activated\r\n' ;;
      /json/new*) printf '{"id": "NEW"}\r\n' ;;
      *) exit 2 ;;
    esac ;;
  *OwningProcess*) pid_on "$port" ;;
  *"Select-Object -ExpandProperty LocalPort"*) awk '{ print $2 }' "$T/sessions" ;;
  *Get-NetTCPConnection*) [ -n "$(pid_on "$port")" ] && echo 1 ;;
esac
exit 0
STUB
chmod +x "$T/bin/"* "$T/chrome.exe"

TPATH="$T/bin:$(printf '%s' "$PATH" | tr ':' '\n' | grep -v '^/mnt/' | paste -sd: -)"

# Fresh Windows and Linux homes; "win:<name>" or "linux:<name>" makes a profile folder.
new_homes() {
  rm -rf "$H" "$T/win" "$T/launched" "$T/requests" "$T/sessions" "$T/fail-activate" "$T/list-json" "$T/ps-scripts"
  mkdir -p "$H" "$WIN"
  local spec
  for spec in "$@"; do
    case "$spec" in
      win:*) mkdir -p "$WIN/.chrome-debug-${spec#win:}" ;;
      linux:*) mkdir -p "$H/.chrome-debug-${spec#linux:}" ;;
    esac
  done
}

run_cd() {
  local -a extra=()
  while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do extra+=("$1"); shift; done
  shift
  OUT="$(cd "$T/work" && env -i HOME="$H" PATH="$TPATH" TMPDIR="$T/tmp" LANG=C WSL_DISTRO_NAME=Test \
    CHROME_DEBUG_CHROME="$T/chrome.exe" ${extra[@]+"${extra[@]}"} "$BASH" "$CD" "$@" 2>&1)"
  RC=$?
}

PASS=0 FAIL=0
ok()    { PASS=$((PASS + 1)); printf '  ok    %s\n' "$1"; }
bad()   { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1"; printf '%s\n' "$OUT" | sed 's/^/        | /'; }
check() { local name="$1"; shift; if "$@"; then ok "$name"; else bad "$name"; fi; }
has()   { printf '%s\n' "$OUT" | grep -qF -- "$1"; }
lacks() { ! has "$1"; }
launched_win() { grep -qxF -- "--user-data-dir=C:\\Users\\t\\.chrome-debug-$1" "$T/launched" 2>/dev/null; }
no_launch()    { [ ! -e "$T/launched" ]; }
requested()    { grep -qxF -- "$1" "$T/requests" 2>/dev/null; }

echo "chrome-debug WSL tests, simulated Windows (temp dir $T)"

echo "names under the Windows profile root"
new_homes win:personal win:open win:user win:user@example.com win:work.prod win:kalpachitra win:maacdsn
run_cd -- --list
listed="$(printf '%s\n' "$OUT" | awk 'NR > 1 { if ($0 == "") exit; print $1 }')"
check "list prints every Windows folder" [ "$(printf '%s\n' "$listed" | grep -c .)" -eq 7 ]
for name in $listed; do
  run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- --status "$name"
  check "status '$name' selects its Windows folder" has "($WIN/.chrome-debug-$name)"
  rm -f "$T/launched"
  run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- "$name"
  check "'$name' launches its Windows folder" launched_win "$name"
done

run_cd -- --v2 personal
check "v2 suggests start for a Windows profile" has 'Did you mean "cdebug start personal"?'

echo "two roots"
new_homes linux:onlylinux win:personal
run_cd -- --status onlylinux
check "a folder only in the Linux home is selected there" has "($H/.chrome-debug-onlylinux)"
run_cd -- --v2 onlylinux
check "v2 suggests start for a bare name" has 'Did you mean "cdebug start onlylinux"?'
new_homes linux:both win:both
run_cd -- --v2 status both
check "ambiguous status suggests the v2 directory selector" has 'cdebug status --dir <path>'
run_cd -- both
check "the same name in both roots is refused as ambiguous" has "is ambiguous"
check "an ambiguous name starts no browser" no_launch

echo "creating profiles"
new_homes win:personal linux:onlylinux
run_cd -- persnal
check "unknown name fails" [ "$RC" -ne 0 ]
check "unknown name creates nothing in either root" [ ! -e "$WIN/.chrome-debug-persnal" -a ! -e "$H/.chrome-debug-persnal" ]
check "unknown name lists both roots' profiles" has "Existing profiles: onlylinux, personal"
new_homes
run_cd -- nobody
check "no profiles anywhere: explains and hints" has "--new nobody"
new_homes win:personal
run_cd CHROME_DEBUG_DEFAULT_PROFILE=kalpchitra --
check "a missing default profile creates nothing" [ ! -e "$WIN/.chrome-debug-kalpchitracreations" ]
new_homes
run_cd -- --new fresh
check "--new creates it under the Windows profile" [ -d "$WIN/.chrome-debug-fresh" ]
check "--new gives Windows Chrome a Windows path" launched_win fresh
new_homes win:kalpchitracreations
run_cd CHROME_DEBUG_DEFAULT_PROFILE=kalpchitra --
check "the default alias opens the Windows profile" launched_win kalpchitracreations

echo "attach through PowerShell"
PORT_W=39871
running() {  # a Windows browser for the personal profile is up
  new_homes win:personal
  printf '4242 %s C:\\Users\\t\\.chrome-debug-personal\n' "$PORT_W" > "$T/sessions"
}
running
run_cd -- --list
check "list shows the Windows session running" has "● port $PORT_W"
for verb in "" open --open; do
  running
  run_cd -- personal ${verb:+"$verb"}
  check "attach ${verb:-with no argument} succeeds" [ "$RC" -eq 0 ]
  check "attach ${verb:-with no argument} activates the tab" requested "GET /json/activate/ABC"
  check "attach ${verb:-with no argument} starts no second browser" no_launch
  check "attach ${verb:-with no argument} mentions the taskbar" has "taskbar"
done
running
touch "$T/fail-activate"
run_cd -- personal --open
check "attach fails when activation fails" [ "$RC" -ne 0 ]
check "attach says when activation fails" has "Could not bring its window forward"

running
printf '[{"id":"x\x27);Start-Process calc;(","title":"t","type":"page","url":"about:blank"}]\r\n' > "$T/list-json"
run_cd -- personal
check "attach rejects a crafted tab ID" [ "$RC" -ne 0 ]
check "crafted tab ID never calls /json/activate" bash -c '! grep -q "/json/activate" "$1"' _ "$T/requests"
check "crafted tab ID never opens a blank tab" bash -c '! grep -q "/json/new" "$1"' _ "$T/requests"
check "PowerShell command text never embeds the payload" bash -c '! grep -q "Start-Process" "$1"' _ "$T/ps-scripts"

running
printf '<html>not json</html>\r\n' > "$T/list-json"
run_cd -- personal
check "attach fails on non-JSON /json/list" [ "$RC" -ne 0 ]
check "non-JSON /json/list never opens a blank tab" bash -c '! grep -q "/json/new" "$1"' _ "$T/requests"

running
printf '[]\r\n' > "$T/list-json"
run_cd -- personal
check "attach opens a blank tab when /json/list is empty" [ "$RC" -eq 0 ]
check "empty /json/list requests /json/new?about:blank" requested "PUT /json/new?about:blank"

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
