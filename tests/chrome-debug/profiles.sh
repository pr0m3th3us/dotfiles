#!/usr/bin/env bash
# Profile-name tests for common/.local/bin/chrome-debug (macOS, Linux and WSL).
#
# Covers which folder a typed name opens, when a new profile may be created, and the
# `open` verb. No browser is started: CHROME_DEBUG_CHROME is a stub that records its
# arguments and exits, so a "launch" here ends in the launcher's own startup failure.
# Attaching to a running session is covered by run.sh (Linux and WSL).
#
# Usage: tests/chrome-debug/profiles.sh   (a few seconds; needs curl)
# Nothing outside a temporary directory is touched.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd -P)"
REPO="$(cd "$HERE/../.." && pwd -P)"
CD="$REPO/common/.local/bin/chrome-debug"

command -v curl >/dev/null 2>&1 || { echo "skip: curl is required" >&2; exit 0; }

T="$(mktemp -d "${TMPDIR:-/tmp}/chrome-debug-profiles.XXXXXX")"
T="$(cd "$T" && pwd -P)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/tmp" "$T/work"

cat > "$T/stub-chrome" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" >> "$T/launched"
EOF
chmod +x "$T/stub-chrome"

# PATH without Windows interop (/mnt/c/...), so WSL behaves like plain Linux.
TPATH="$(printf '%s' "$PATH" | tr ':' '\n' | grep -v '^/mnt/' | paste -sd: -)"

# Fresh HOME holding the named profile folders; forgets earlier launches.
new_home() {
  H="$T/home"
  rm -rf "$H" "$T/launched"
  mkdir -p "$H"
  local name
  for name in "$@"; do mkdir -p "$H/.chrome-debug-$name"; done
}

# run_cd [VAR=value ...] -- <chrome-debug args...>; output in $OUT, status in $RC.
run_cd() {
  local -a extra=()
  while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do extra+=("$1"); shift; done
  shift
  OUT="$(cd "$T/work" && env -i HOME="$H" PATH="$TPATH" TMPDIR="$T/tmp" LANG=C \
    CHROME_DEBUG_CHROME="$T/stub-chrome" ${extra[@]+"${extra[@]}"} "$BASH" "$CD" "$@" 2>&1)"
  RC=$?
}

PASS=0 FAIL=0
ok()    { PASS=$((PASS + 1)); printf '  ok    %s\n' "$1"; }
bad()   { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1"; printf '%s\n' "$OUT" | sed 's/^/        | /'; }
check() { local name="$1"; shift; if "$@"; then ok "$name"; else bad "$name"; fi; }
has()   { printf '%s\n' "$OUT" | grep -qF -- "$1"; }
lacks() { ! has "$1"; }
exists()  { [ -d "$H/.chrome-debug-$1" ]; }
absent()  { [ ! -e "$H/.chrome-debug-$1" ]; }
launched()     { grep -qxF -- "--user-data-dir=$H/.chrome-debug-$1" "$T/launched" 2>/dev/null; }
no_launch()    { [ ! -e "$T/launched" ]; }
opened_no_url() { ! grep -q '://' "$T/launched" 2>/dev/null; }

echo "chrome-debug profile tests (temp dir $T)"

# --- A typed name opens the folder of that name --------------------------------
echo "names"
new_home personal
run_cd -- personal
check "'personal' launches the personal folder" launched personal
check "'personal' creates no kalpchitracreations folder" absent kalpchitracreations

new_home personal
run_cd -- someone@example.com
check "an email with no matching folder creates nothing" absent someone
run_cd -- personal@example.com
check "an email address opens the folder named for its user part" launched personal

new_home kalpchitracreations
run_cd -- kalpchitra
check "an alias still opens its profile" launched kalpchitracreations

new_home kalpchitracreations kalpachitra
run_cd -- kalpachitra
check "a folder with the typed name wins over an alias" launched kalpachitra

new_home personal maacdsn kalpchitracreations dsn
for name in personal maacdsn kalpchitracreations dsn; do
  run_cd -- --status "$name"
  check "listed name '$name' resolves to its own folder" has "($H/.chrome-debug-$name)"
done

new_home kalpchitracreations
run_cd -- --status personal
check "'personal' is no longer an alias" [ "$RC" -ne 0 ]
check "'personal' resolves to its own missing folder" has "no profile named 'personal'"
check "'personal' names its own folder" has "$H/.chrome-debug-personal"

# --- A new profile is created only on request ----------------------------------
echo "creating profiles"
new_home personal
run_cd -- persnal
check "unknown name fails" [ "$RC" -ne 0 ]
check "unknown name creates no folder" absent persnal
check "unknown name starts no browser" no_launch
check "unknown name lists the existing profiles" has "Existing profiles: personal"
check "unknown name says how to create it" has "--new persnal"

new_home personal
run_cd -- -d persnal
check "unknown name through -d creates no folder" absent persnal
check "unknown name through -d says how to create it" has "--new -d 'persnal'"

new_home personal
run_cd -- -d missing.prod
check "missing dotted name via -d fails" [ "$RC" -ne 0 ]
check "missing dotted name via -d hints --new -d 'missing.prod'" has "--new -d 'missing.prod'"
run_cd -- --new -d 'missing.prod'
check "running the suggested --new -d command creates it" exists missing.prod

new_home personal
run_cd CHROME_DEBUG_DEFAULT_PROFILE=kalpchitra --
check "missing default profile creates no folder" absent kalpchitracreations
check "missing default profile names what was asked for" has "asked for 'kalpchitra'"

new_home personal
run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal --
check "default profile launches when its folder exists" launched personal

new_home
run_cd -- --new fresh
check "--new creates the profile" exists fresh
check "--new launches it" launched fresh

new_home
run_cd -- fresh --new
check "--new works after the name" launched fresh

new_home
run_cd -- -d "$H/.chrome-debug-bypath"
check "an explicit path still creates its folder" launched bypath

# --- 'open' is the default action, not a URL -----------------------------------
echo "open"
for verb in --open open; do
  new_home personal
  run_cd -- personal "$verb"
  check "'personal $verb' launches personal" launched personal
  check "'personal $verb' opens no URL" opened_no_url
  new_home personal
  run_cd -- "$verb" personal
  check "'$verb personal' launches personal" launched personal
done

# --- Every name --list prints selects that profile -----------------------------
echo "names from --list"
new_home personal open user user@example.com work.prod localhost-x kalpachitra dsn maacdsn
run_cd -- --list
listed="$(printf '%s\n' "$OUT" | awk 'NR > 1 { if ($0 == "") exit; print $1 }')"
check "list prints every folder" [ "$(printf '%s\n' "$listed" | grep -c .)" -eq 9 ]
for name in $listed; do
  run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- --status "$name"
  check "status '$name' selects its own folder" has "($H/.chrome-debug-$name)"
  run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- --stop "$name"
  check "stop '$name' selects its own folder" has "($H/.chrome-debug-$name)"
  rm -f "$T/launched"
  run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- "$name"
  check "'$name' launches its own folder" launched "$name"
done

echo "open as a name and as a verb"
new_home personal
run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- --stop open
check "stop 'open' when missing refuses and never falls back to default" [ "$RC" -ne 0 ]
check "stop 'open' names the missing open folder" has "$H/.chrome-debug-open"
check "stop 'open' never mentions the default profile" lacks "$H/.chrome-debug-personal"
new_home personal open
run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- --stop open
check "stop 'open' when listed targets open, not default" has "($H/.chrome-debug-open)"
check "stop 'open' when listed never touches default" lacks "$H/.chrome-debug-personal"
new_home personal
run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- open
check "'open' alone launches the default profile" launched personal
rm -f "$T/launched"
run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- open https://example.com
check "'open <url>' opens the URL in the default profile" launched personal
check "'open <url>' passes the URL" grep -qxF "https://example.com" "$T/launched"
new_home personal open
run_cd -- open personal
check "'open personal' still means the personal profile" launched personal
rm -f "$T/launched"
run_cd -- personal open
check "'personal open' still means the personal profile" launched personal
rm -f "$T/launched"
run_cd -- open open
check "'open open' launches the profile named open" launched open
new_home
run_cd -- --new open
check "'--new open' creates a profile named open" launched open

echo "status and stop strictness"
new_home personal stop status open work.prod
for act in --status --stop; do
  run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- "$act" work.prdo
  check "$act dotted typo fails" [ "$RC" -ne 0 ]
  check "$act dotted typo hints --new -d 'work.prdo'" has "--new -d 'work.prdo'"
  check "$act dotted typo never acts on default" lacks "$H/.chrome-debug-personal"

  run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- "$act" personl
  check "$act unknown name fails" [ "$RC" -ne 0 ]
  check "$act unknown name names personl" has "no profile named 'personl'"
  check "$act unknown name never acts on default" lacks "$H/.chrome-debug-personal"

  for vname in stop status open; do
    run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- "$act" "$vname"
    check "$act listed '$vname' selects its own folder" has "($H/.chrome-debug-$vname)"
    check "$act listed '$vname' never acts on default" lacks "$H/.chrome-debug-personal"
  done

  run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- "$act" personal extra
  check "$act with extra operand fails" [ "$RC" -ne 0 ]
  check "$act with extra operand does not run" lacks "$H/.chrome-debug-personal"

  run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- "$act" -d personal extra
  check "$act -d with extra operand fails" [ "$RC" -ne 0 ]
  check "$act -d with extra operand does not run" lacks "$H/.chrome-debug-personal"
done

new_home personal
for vname in stop status open; do
  for act in --status --stop; do
    run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- "$act" "$vname"
    check "$act missing '$vname' fails" [ "$RC" -ne 0 ]
    check "$act missing '$vname' never acts on default" lacks "$H/.chrome-debug-personal"
  done
done

for pair in "--status --stop" "--stop --status" "status --stop" "--status --list" "--open --status" "--status --open"; do
  # shellcheck disable=SC2086
  run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- $pair
  check "conflicting actions '$pair' fail" [ "$RC" -ne 0 ]
done
run_cd -- --list extra
check "--list with extra operand fails" [ "$RC" -ne 0 ]

echo "dotted names"
new_home personal
run_cd CHROME_DEBUG_DEFAULT_PROFILE=personal -- --new work.prod
check "'--new work.prod' is refused, not read as a URL" [ "$RC" -ne 0 ]
check "'--new work.prod' starts no browser" no_launch
check "'--new work.prod' says how to pass the name" has "--new -d <name>"
run_cd -- --new -d work.prod
check "'--new -d work.prod' creates it" launched work.prod

echo "no profiles yet"
new_home
run_cd -- nobody
check "unknown name with no profiles fails" [ "$RC" -ne 0 ]
check "unknown name with no profiles explains" has "no profile named 'nobody'"
check "unknown name with no profiles says none exist" has "Existing profiles: none"
check "unknown name with no profiles gives the hint" has "--new nobody"

echo "help"
new_home
run_cd -- --help
check "help names the override variable" has "CDEBUG_DEFAULT_PROFILE if set"
run_cd CDEBUG_DEFAULT_PROFILE=zzz -- --help
check "help does not expand it" lacks "zzz"

echo "cdebug v2"
new_home work.prod open
run_cd -- --v2 help open
help_open="$OUT"
run_cd -- --v2 start --help
check "command help matches alias help" [ "$OUT" = "$help_open" ]
check "start help explains the deadline" has '60 seconds'
run_cd -- --v2 --version
check "v2 reports its version" has '2.0.0'
run_cd -- --v2 new work
check "new is not a command" [ "$RC" -eq 2 ]
run_cd -- --v2 help bogus
check "unknown help topic points to top-level help" has 'Try "cdebug help".'
run_cd -- --v2 work.prod
check "bare existing name suggests start" has 'Did you mean "cdebug start work.prod"?'
check "bare name still needs a command" [ "$RC" -eq 2 ]
run_cd -- --v2 list
check "list teaches the v2 account command" has 'cdebug set work.prod --account'
for invalid in .. ..x 'we ird' .hidden; do
  run_cd -- --v2 start "$invalid"
  check "invalid profile '$invalid' exits with usage error" [ "$RC" -eq 2 ]
  check "invalid profile '$invalid' points to --dir" has '--dir PATH'
  check "invalid profile '$invalid' skips the browser" no_launch
done
run_cd CDEBUG_DEFAULT_PROFILE=..x -- --v2
check "default name gets the same validation" [ "$RC" -eq 2 ]
run_cd -- --v2 update work.prod --name "Work Browser" --account work@example.com
check "update sets the name" grep -qxF 'Work Browser' "$H/.chrome-debug-work.prod/.name"
check "update sets the account" grep -qxF 'work@example.com' "$H/.chrome-debug-work.prod/.account"
check "update leaves the browser closed" no_launch
run_cd CHROME_DEBUG_DEFAULT_PROFILE=open -- --v2 status --port 9333
check "status with just a port selects the default profile" has "$H/.chrome-debug-open"
run_cd -- --v2 set --name Oops
check "set needs an explicit profile" [ "$RC" -eq 2 ]
run_cd -- --v2 open open --url about:blank </dev/null
check "open treats a verb-shaped profile as a name" launched open
check "open passes the requested URL" grep -qxF 'about:blank' "$T/launched"
check "existing profile skips sign-in settings" bash -c '! grep -qF "chrome://settings/people" "$1"' _ "$T/launched"
new_home
run_cd -- --v2 open missing.prod <<< yes
check "a piped yes cannot create a missing profile" [ "$RC" -eq 1 ]
check "missing profile gives a terminal command" has 'cdebug start missing.prod in a terminal'
check "noninteractive hint documents --create" has '--create'
check "noninteractive input gets no timed prompt" lacks '60 seconds'
check "noninteractive input creates nothing" absent missing.prod
check "noninteractive input starts no browser" no_launch
run_cd -- --v2 start absent </dev/null
check "closed input fails immediately" [ "$RC" -eq 1 ]
check "closed input creates nothing" absent absent
run_cd -- --v2 stop absent <<< yes
check "stop on a missing profile fails without prompting" [ "$RC" -ne 0 ]
check "stop cannot create a missing profile" absent absent
run_cd -- --v2 open --create fresh.prod --url about:blank --headless </dev/null
check "--create creates the dotted profile" exists fresh.prod
check "--create starts the requested profile" launched fresh.prod
check "new browser opens the Chrome sign-in settings" grep -qxF 'chrome://settings/people' "$T/launched"
check "new browser includes the requested page" grep -qxF 'about:blank' "$T/launched"
check "first sign-in is visible" bash -c '! grep -qxF -- "--headless=new" "$1"' _ "$T/launched"
new_home
run_cd CDEBUG_DEFAULT_PROFILE=work -- --v2 <<< no
check "bare cdebug names its missing configured default" has "profile 'work' does not exist"
check "missing default stays absent" absent work
new_home work
run_cd CDEBUG_DEFAULT_PROFILE=work -- --v2 --url about:blank --port 9433
check "leading start options use the default profile" launched work
check "leading start options keep the URL" grep -qxF 'about:blank' "$T/launched"
check "leading start options keep the port" grep -qxF -- '--remote-debugging-port=9433' "$T/launched"
run_cd -- --v2 status work --create
check "--create is a start option only" [ "$RC" -eq 2 ]

# --- The cdebug alias takes a per-machine default ------------------------------
echo "alias"
if command -v zsh >/dev/null 2>&1; then
  mkdir -p "$T/fakebin"
  printf '#!/bin/sh\nprintf "default=%%s first=%%s\\n" "$CHROME_DEBUG_DEFAULT_PROFILE" "$1"\n' > "$T/fakebin/chrome-debug"
  chmod +x "$T/fakebin/chrome-debug"
  alias_run() {  # alias_run [setup line]
    OUT="$(env -i PATH="$T/fakebin:$TPATH" zsh -f -c "source '$REPO/common/.zsh/40-aliases.zsh' 2>/dev/null
$1
eval cdebug" 2>&1)"
  }
  alias_run ""
  check "cdebug defaults to kalpchitra" has "default=kalpchitra"
  check "cdebug selects v2" has "first=--v2"
  alias_run "CDEBUG_DEFAULT_PROFILE=personal"
  check "CDEBUG_DEFAULT_PROFILE overrides the default" has "default=personal"
else
  echo "  skip  zsh not installed"
fi

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
