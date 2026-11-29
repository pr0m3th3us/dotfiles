#!/usr/bin/env bash
# ==============================================================================
# Dotfiles installer (macOS, Linux, WSL)
#
#   ./install.sh           dependency check -> consent -> install ->
#                          link check -> consent -> stow -> agent wiring ->
#                          Codex config -> Terminal.app profile (macOS)
#   ./install.sh --check   read-only report; exit 1 if a required dep is missing
#   ./install.sh --yes     answer yes to every prompt (installs all missing deps)
#
# Dependencies come from deps.list. Nothing changes before you consent, existing
# files are moved to ~/.dotfiles_backup_<timestamp>/ (never deleted), and every
# step is safe to re-run. Must stay bash 3.2 compatible (macOS /bin/bash).
# ==============================================================================
set -o pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPS_FILE="$DOTFILES_DIR/deps.list"
PACKAGE="common"
BACKUP_DIR="$HOME/.dotfiles_backup_$(date +%Y%m%d_%H%M%S)"

# Directories stow must never fold into a single symlink: they are shared with
# other programs, so we link the entries inside them instead.
STOW_CONTAINERS=".config .local .local/share .local/bin"

# Where each agent looks for skills, and where private kits may be cloned. Every
# folder with a SKILL.md under agent-skills/ and the kits dir is linked in as one
# skill; a machine without the kits dir simply skips it.
SKILL_ROOTS=".claude/skills .gemini/config/skills .agents/skills .codex/skills"

# Subagents ride with their skill: <skill>/agents/<tool>/<name>.md is linked as
# a file into that tool's agents folder. The two tools' formats differ, so each has a subfolder.
AGENT_ROOTS="claude:.claude/agents agy:.gemini/config/agents"
KNO_HUB_KITS_DIR="${KNO_HUB_KITS_DIR:-$HOME/projects/kno-hub/kits}"

# Python packages the agent skills import (playwright, pymupdf) are installed into one
# venv (PEP 668 systems refuse a plain pip install). A .pth file in the user site-packages
# points system python3 at the venv, so the skill scripts import them with no activation.
# Rows use pwbrowser:/pip:/pwinstall:.
VENV_DIR="${AGENT_VENV:-$HOME/.venvs/agent-skills}"

# kno-hub's commands (sdoc, pin, runbook) are launchers in its bin/.
# Each executable there is linked into ~/.local/bin (a name starting with _ is a
# helper, not a command); a machine without kno-hub simply skips it.
KNO_HUB_BIN_DIR="${KNO_HUB_BIN_DIR:-$HOME/projects/kno-hub/bin}"
TOOL_DIR=".local/bin"

# Pramit's user-level agent instructions live in kno-hub (private; this repo is public).
# Each agent that has a user-level instruction file gets a link to it: agent:path under
# $HOME. An agent whose folder is missing is skipped. agy has no such file wired in.
KNO_HUB_GLOBAL_FILE="${KNO_HUB_GLOBAL_FILE:-$HOME/projects/kno-hub/agent-config/global-instructions.md}"
GLOBAL_INSTRUCTION_TARGETS="claude:.claude/CLAUDE.md codex:.codex/AGENTS.md"

# Codex CLI keeps its settings in ~/.codex/config.toml, which it rewrites itself, so
# the defaults are seeded by a script instead of being linked (see the script header).
CODEX_CONFIG_SCRIPT="$DOTFILES_DIR/scripts/codex-config.sh"

# macOS Terminal.app profiles are per user, so every account gets the same look from one
# shared profile, imported by this script (see its header).
TERMINAL_PROFILE_SCRIPT="$DOTFILES_DIR/scripts/terminal-profile.sh"

MODE="install"
ASSUME_YES=0

usage() {
  sed -n '2,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

for arg in "$@"; do
  case "$arg" in
    --check) MODE="check" ;;
    -y | --yes) ASSUME_YES=1 ;;
    -h | --help) usage; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; usage >&2; exit 2 ;;
  esac
done

# Installers such as oh-my-posh and mise drop binaries here.
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$HOME/.local/bin:$PATH" ;;
esac

# --- Output helpers -----------------------------------------------------------
if [ -t 1 ]; then
  C_BOLD=$'\033[1m' C_DIM=$'\033[2m' C_RED=$'\033[31m' C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m' C_BLUE=$'\033[34m' C_RESET=$'\033[0m'
else
  C_BOLD="" C_DIM="" C_RED="" C_GREEN="" C_YELLOW="" C_BLUE="" C_RESET=""
fi

section() { printf '\n%s== %s ==%s\n' "$C_BOLD$C_BLUE" "$1" "$C_RESET"; }
info() { printf '%s\n' "$*"; }
warn() { printf '%sWARN:%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
die() { printf '%sERROR:%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; exit 1; }

# ask "<prompt>" <default answer when --yes>
# Reads from /dev/tty so it also works when stdin is a pipe.
ask() {
  local prompt="$1" yes_answer="$2" reply
  if [ "$ASSUME_YES" -eq 1 ]; then
    printf '%s %s(--yes: %s)%s\n' "$prompt" "$C_DIM" "$yes_answer" "$C_RESET" >&2
    REPLY_VALUE="$yes_answer"
    return 0
  fi
  if ! { : </dev/tty; } 2>/dev/null; then
    die "No terminal to ask for consent. Re-run interactively or pass --yes."
  fi
  printf '%s ' "$prompt" >/dev/tty
  IFS= read -r reply </dev/tty || reply=""
  REPLY_VALUE="$reply"
}

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

expand_home() {
  # shellcheck disable=SC2088 # matching a literal "~/" prefix on purpose
  case "$1" in
    "~") printf '%s' "$HOME" ;;
    "~/"*) printf '%s/%s' "$HOME" "${1#\~/}" ;;
    *) printf '%s' "$1" ;;
  esac
}

# --- Platform -----------------------------------------------------------------
detect_platform() {
  case "$(uname -s)" in
    Darwin) OS="mac" ;;
    Linux)
      if [ -n "${WSL_DISTRO_NAME:-}" ] || grep -qi microsoft /proc/version 2>/dev/null; then
        OS="wsl"
        # A sanitised PATH (appendWindowsPath=false, or a sandboxed shell) hides cmd.exe and
        # powershell.exe, so Windows fonts look missing and cannot be installed. Append the
        # fixed system dirs (last, so nothing on the Linux side is shadowed).
        local d
        for d in /mnt/c/Windows/System32 /mnt/c/Windows/System32/WindowsPowerShell/v1.0; do
          [ -d "$d" ] && case ":$PATH:" in *":$d:"*) ;; *) PATH="$PATH:$d" ;; esac
        done
      else
        OS="linux"
      fi
      ;;
    *) die "Unsupported platform: $(uname -s)" ;;
  esac

  PKG="none"
  if [ "$OS" = "mac" ]; then
    command -v brew >/dev/null 2>&1 && PKG="brew"
  elif command -v apt-get >/dev/null 2>&1; then
    PKG="apt"
  elif command -v brew >/dev/null 2>&1; then
    PKG="brew"
  fi
}

# Does a deps.list id suffix (@mac, @linux, @wsl, @unix) apply here?
platform_matches() {
  case "$1" in
    *@mac) [ "$OS" = "mac" ] ;;
    *@linux) [ "$OS" = "linux" ] ;;
    *@wsl) [ "$OS" = "wsl" ] ;;
    *@unix) [ "$OS" = "linux" ] || [ "$OS" = "wsl" ] ;;
    *@*) return 1 ;;
    *) return 0 ;;
  esac
}

# --- deps.list parsing ----------------------------------------------------------
D_ID=() D_TIER=() D_CHECK=() D_BREW=() D_APT=() D_FALLBACK=() D_REQBY=()

load_deps() {
  [ -f "$DEPS_FILE" ] || die "Dependency list not found: $DEPS_FILE"
  local line n=0 id tier check brew apt fallback reqby
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case "$(trim "$line")" in "" | "#"*) continue ;; esac
    IFS='|' read -r id tier check brew apt fallback reqby <<<"$line"
    id="$(trim "$id")" tier="$(trim "$tier")" check="$(trim "$check")"
    brew="$(trim "$brew")" apt="$(trim "$apt")" fallback="$(trim "$fallback")"
    reqby="$(trim "$reqby")"

    [ -n "$id" ] && [ -n "$reqby" ] || die "deps.list:$n: expected 7 '|'-separated fields"
    case "$tier" in required | optional) ;; *) die "deps.list:$n: tier must be required|optional, got '$tier'" ;; esac
    case "$check" in cmd:?* | file:?* | py:?* | font:?* | pwbrowser:?*) ;; *) die "deps.list:$n: bad check '$check'" ;; esac
    case "$brew" in - | brew:?* | cask:?*) ;; *) die "deps.list:$n: bad brew field '$brew'" ;; esac
    case "$apt" in - | apt:?*) ;; *) die "deps.list:$n: bad apt field '$apt'" ;; esac
    case "$fallback" in - | sh:?* | nerdfont:?* | manual:?* | pip:?* | pwinstall:?*) ;; *) die "deps.list:$n: bad fallback '$fallback'" ;; esac

    platform_matches "$id" || continue
    D_ID+=("${id%@*}") D_TIER+=("$tier") D_CHECK+=("$check") D_BREW+=("$brew")
    D_APT+=("$apt") D_FALLBACK+=("$fallback") D_REQBY+=("$reqby")
  done <"$DEPS_FILE"
}

# --- Checks -------------------------------------------------------------------
windows_font_dirs() {
  local localappdata
  printf '%s\n' "/mnt/c/Windows/Fonts"
  localappdata="$(cd /mnt/c 2>/dev/null && cmd.exe /c 'echo %LOCALAPPDATA%' </dev/null 2>/dev/null | tr -d '\r')"
  if [ -n "$localappdata" ] && command -v wslpath >/dev/null 2>&1; then
    printf '%s\n' "$(wslpath -u "$localappdata" 2>/dev/null)/Microsoft/Windows/Fonts"
  fi
}

# font_present "Name1,Name2": true if any of them is installed as a Nerd Font
# Mono variant (e.g. CaskaydiaCoveNerdFontMono-Regular.ttf, "... Nerd Font Mono").
font_present() {
  local names="$1" name
  local IFS=','
  for name in $names; do
    font_variant_present "$(trim "$name")" && return 0
  done
  return 1
}

font_variant_present() {
  local pattern="$1.*nerd.*mono" dir
  case "$OS" in
    mac)
      for dir in "$HOME/Library/Fonts" "/Library/Fonts"; do
        grep -qi "$pattern" <<<"$(ls "$dir" 2>/dev/null)" && return 0
      done
      ;;
    linux)
      command -v fc-list >/dev/null 2>&1 && grep -qi "$pattern" <<<"$(fc-list 2>/dev/null)" && return 0
      ;;
    wsl)
      # The terminal (Windows Terminal) renders glyphs, so the font must be on Windows.
      while IFS= read -r dir; do
        [ -n "$dir" ] && grep -qi "$pattern" <<<"$(ls "$dir" 2>/dev/null)" && return 0
      done <<EOF
$(windows_font_dirs)
EOF
      ;;
  esac
  return 1
}

dep_present() {
  local check="$1" kind value item
  kind="${check%%:*}" value="${check#*:}"
  case "$kind" in
    cmd | file)
      local IFS=','
      for item in $value; do
        item="$(trim "$item")"
        if [ "$kind" = "cmd" ]; then
          command -v "$item" >/dev/null 2>&1 && return 0
        else
          [ -e "$(expand_home "$item")" ] && return 0
        fi
      done
      return 1
      ;;
    py) command -v python3 >/dev/null 2>&1 && python3 -c "import $value" >/dev/null 2>&1 ;;
    font) font_present "$value" ;;
    pwbrowser)
      [ -x "$VENV_DIR/bin/python" ] && "$VENV_DIR/bin/python" -c "
import os, sys
from playwright.sync_api import sync_playwright
with sync_playwright() as p:
    sys.exit(0 if os.path.exists(getattr(p, '$value').executable_path) else 1)" >/dev/null 2>&1
      ;;
  esac
}

# Let system python3 import what is in the venv, via a .pth file in the user site-packages.
link_venv_site() {
  local venv_site user_site
  venv_site="$("$VENV_DIR/bin/python" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')" || return 1
  user_site="$(python3 -c 'import site; print(site.getusersitepackages())')" || return 1
  mkdir -p "$user_site" && printf '%s\n' "$venv_site" >"$user_site/agent-skills-venv.pth" \
    || { warn "could not write $user_site/agent-skills-venv.pth"; return 1; }
}

# Create the agent-skills venv if it is not there yet.
ensure_venv() {
  [ -x "$VENV_DIR/bin/python" ] && return 0
  command -v python3 >/dev/null 2>&1 || { warn "python3 not found; cannot create $VENV_DIR"; return 1; }
  info "$ python3 -m venv $VENV_DIR"
  python3 -m venv "$VENV_DIR" || { warn "could not create $VENV_DIR (on Debian/Ubuntu: apt install python3-venv)"; return 1; }
}

# Which install method applies on this machine: brew:/cask:/apt:/sh:/nerdfont:/manual:/none
resolve_method() {
  local i="$1"
  if [ "$PKG" = "brew" ] && [ "${D_BREW[$i]}" != "-" ]; then
    case "${D_BREW[$i]}" in
      cask:*) [ "$OS" = "mac" ] && { printf '%s' "${D_BREW[$i]}"; return; } ;;
      *) printf '%s' "${D_BREW[$i]}"; return ;;
    esac
  fi
  if [ "$PKG" = "apt" ] && [ "${D_APT[$i]}" != "-" ]; then
    printf '%s' "${D_APT[$i]}"
    return
  fi
  if [ "${D_FALLBACK[$i]}" != "-" ]; then
    printf '%s' "${D_FALLBACK[$i]}"
    return
  fi
  printf 'none'
}

describe_method() {
  case "$1" in
    brew:*) printf 'brew install %s' "${1#brew:}" ;;
    cask:*) printf 'brew install --cask %s' "${1#cask:}" ;;
    apt:*) printf 'sudo apt-get install -y %s' "${1#apt:}" ;;
    sh:*) printf '%s' "${1#sh:}" ;;
    nerdfont:*)
      case "$OS" in
        wsl) printf 'install %s Nerd Font on the Windows host (per-user)' "${1#nerdfont:}" ;;
        *) printf 'oh-my-posh font install %s' "${1#nerdfont:}" ;;
      esac
      ;;
    manual:*) printf 'manual: %s' "${1#manual:}" ;;
    pip:*) printf 'pip install %s into %s (venv created if missing), linked into python3' "${1#pip:}" "$VENV_DIR" ;;
    pwinstall:*) printf '%s/bin/python -m playwright install %s%s' "$VENV_DIR" "$([ "$OS" = mac ] || printf -- '--with-deps ')" "${1#pwinstall:}" ;;
    none) printf 'no install method for this platform' ;;
  esac
}

# Indices of missing deps: auto-installable (required/optional) vs manual-only.
MISSING_REQ="" MISSING_OPT="" MANUAL_REQ="" MANUAL_OPT=""

dependency_preflight() {
  section "Dependencies ($OS, package manager: $PKG)"
  MISSING_REQ="" MISSING_OPT="" MANUAL_REQ="" MANUAL_OPT=""
  local i method mark
  for i in "${!D_ID[@]}"; do
    if dep_present "${D_CHECK[$i]}"; then
      printf '  %s✔%s %-9s %s\n' "$C_GREEN" "$C_RESET" "${D_TIER[$i]}" "${D_ID[$i]}"
      continue
    fi
    method="$(resolve_method "$i")"
    if [ "${D_TIER[$i]}" = "required" ]; then
      mark="${C_RED}✘${C_RESET}"
      case "$method" in manual:* | none) MANUAL_REQ="$MANUAL_REQ $i" ;; *) MISSING_REQ="$MISSING_REQ $i" ;; esac
    else
      mark="${C_YELLOW}✘${C_RESET}"
      case "$method" in manual:* | none) MANUAL_OPT="$MANUAL_OPT $i" ;; *) MISSING_OPT="$MISSING_OPT $i" ;; esac
    fi
    printf '  %s %-9s %s%s%s\n' "$mark" "${D_TIER[$i]}" "$C_BOLD" "${D_ID[$i]}" "$C_RESET"
    printf '      %sneeded by:%s %s\n' "$C_DIM" "$C_RESET" "${D_REQBY[$i]}"
    printf '      %sinstall:%s   %s\n' "$C_DIM" "$C_RESET" "$(describe_method "$method")"
  done
}

# --- Installing ---------------------------------------------------------------
install_nerd_font() {
  local name="$1"
  case "$OS" in
    mac | linux)
      command -v oh-my-posh >/dev/null 2>&1 || { warn "oh-my-posh is needed to install fonts"; return 1; }
      oh-my-posh font install "$name" || return 1
      [ "$OS" = "linux" ] && command -v fc-cache >/dev/null 2>&1 && fc-cache -f >/dev/null
      return 0
      ;;
    wsl)
      if command -v pwsh.exe >/dev/null 2>&1; then
        info "Installing $name Nerd Font on Windows via PowerShell NerdFonts module..."
        (cd /mnt/c && pwsh.exe -NoProfile -Command \
          "Install-PSResource -Name NerdFonts -TrustRepository; Import-Module NerdFonts; Install-NerdFont -Name $name" </dev/null) && return 0
        warn "pwsh NerdFonts install failed; trying the next method"
      fi
      if command -v oh-my-posh.exe >/dev/null 2>&1; then
        info "Installing $name Nerd Font on Windows via oh-my-posh.exe..."
        (cd /mnt/c && oh-my-posh.exe font install "$name" </dev/null) && return 0
        warn "oh-my-posh.exe font install failed; trying the next method"
      fi
      if command -v powershell.exe >/dev/null 2>&1 && command -v iconv >/dev/null 2>&1 && command -v base64 >/dev/null 2>&1; then
        # Windows PowerShell 5.1 has no Install-PSResource: do a per-user install
        # (no admin) from the official Nerd Fonts release zip instead.
        info "Installing $name Nerd Font on Windows (per-user) from the Nerd Fonts release..."
        local script encoded
        script="\$ErrorActionPreference='Stop'
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
\$zip=Join-Path \$env:TEMP 'nf-$name.zip'; \$dir=Join-Path \$env:TEMP 'nf-$name'
Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/ryanoasis/nerd-fonts/releases/latest/download/$name.zip' -OutFile \$zip
Expand-Archive -Force -Path \$zip -DestinationPath \$dir
\$fonts=Join-Path \$env:LOCALAPPDATA 'Microsoft\\Windows\\Fonts'
New-Item -ItemType Directory -Force -Path \$fonts | Out-Null
Get-ChildItem -Path \$dir -Recurse -Include *.ttf,*.otf | ForEach-Object {
  \$target=Join-Path \$fonts \$_.Name
  if (-not (Test-Path \$target)) { Copy-Item \$_.FullName \$target }
  New-ItemProperty -Force -Path 'HKCU:\\Software\\Microsoft\\Windows NT\\CurrentVersion\\Fonts' -Name (\$_.BaseName + ' (TrueType)') -Value \$target | Out-Null
}
Remove-Item -Recurse -Force \$zip,\$dir"
        encoded="$(printf '%s' "$script" | iconv -f UTF-8 -t UTF-16LE | base64 | tr -d '\n')"
        (cd /mnt/c && powershell.exe -NoProfile -NonInteractive -EncodedCommand "$encoded" </dev/null) && return 0
      fi
      warn "Could not install the font automatically. Install the '$name' Nerd Font on Windows: https://www.nerdfonts.com/font-downloads"
      return 1
      ;;
  esac
}

install_deps() {
  local indices="$1" i method apt_pkgs="" brew_pkgs="" cask_pkgs="" failed="" pw_flags=""

  for i in $indices; do
    method="$(resolve_method "$i")"
    case "$method" in
      apt:*) apt_pkgs="$apt_pkgs ${method#apt:}" ;;
      brew:*) brew_pkgs="$brew_pkgs ${method#brew:}" ;;
      cask:*) cask_pkgs="$cask_pkgs ${method#cask:}" ;;
    esac
  done

  if [ -n "$apt_pkgs" ]; then
    section "apt"
    # shellcheck disable=SC2086 # word splitting is intended
    if ! { sudo apt-get update -qq && sudo apt-get install -y $apt_pkgs; }; then
      warn "apt-get reported an error"
    fi
  fi
  if [ -n "$brew_pkgs" ]; then
    section "brew"
    # shellcheck disable=SC2086
    brew install $brew_pkgs || warn "brew install reported an error"
  fi
  if [ -n "$cask_pkgs" ]; then
    section "brew casks"
    # shellcheck disable=SC2086
    brew install --cask $cask_pkgs || warn "brew install --cask reported an error"
  fi

  # Scripted installs run one at a time, in deps.list order.
  for i in $indices; do
    method="$(resolve_method "$i")"
    case "$method" in
      sh:*)
        section "${D_ID[$i]}"
        info "$ ${method#sh:}"
        bash -c "${method#sh:}" || warn "${D_ID[$i]} installer reported an error"
        ;;
      nerdfont:*)
        section "${D_ID[$i]}"
        install_nerd_font "${method#nerdfont:}"
        ;;
      pip:*)
        section "${D_ID[$i]}"
        ensure_venv && { info "$ $VENV_DIR/bin/pip install ${method#pip:}"; "$VENV_DIR/bin/pip" install "${method#pip:}" && link_venv_site || warn "${D_ID[$i]} install reported an error"; }
        ;;
      pwinstall:*)
        section "${D_ID[$i]}"
        # The playwright row can read as present through another python3 (e.g. mise's), which
        # skips its pip step; the browser install and its check use the venv, so make sure it has playwright.
        if ensure_venv && ! "$VENV_DIR/bin/python" -c 'import playwright' >/dev/null 2>&1; then
          info "$ $VENV_DIR/bin/pip install playwright"
          "$VENV_DIR/bin/pip" install playwright && link_venv_site || warn "playwright install into $VENV_DIR reported an error"
        fi
        if [ -x "$VENV_DIR/bin/python" ]; then
          # Linux/WSL also need Chromium's system libraries; --with-deps fetches them via sudo apt.
          pw_flags=""
          [ "$OS" = "mac" ] || pw_flags="--with-deps"
          info "$ $VENV_DIR/bin/python -m playwright install $pw_flags ${method#pwinstall:}"
          # shellcheck disable=SC2086
          "$VENV_DIR/bin/python" -m playwright install $pw_flags "${method#pwinstall:}" || warn "${D_ID[$i]} install reported an error"
        else
          warn "${D_ID[$i]} needs playwright in $VENV_DIR first"
        fi
        ;;
    esac
  done
  hash -r

  section "Re-checking"
  for i in $indices; do
    if dep_present "${D_CHECK[$i]}"; then
      printf '  %s✔%s %s\n' "$C_GREEN" "$C_RESET" "${D_ID[$i]}"
    else
      printf '  %s✘%s %s (%s)\n' "$C_RED" "$C_RESET" "${D_ID[$i]}" "${D_TIER[$i]}"
      [ "${D_TIER[$i]}" = "required" ] && failed="$failed ${D_ID[$i]}"
    fi
  done
  REQUIRED_STILL_MISSING="$failed"
}

# --- Link planning ------------------------------------------------------------
L_REL=() L_SRC=() L_STATE=() # state: linked | new | conflict
L_KIND=()                      # stow | skill | tool (tool also covers agent files)
CREATE_DIRS=""

is_container() {
  local c
  for c in $STOW_CONTAINERS; do [ "$1" = "$c" ] && return 0; done
  return 1
}

resolve_path() {
  # Portable realpath (older macOS has no readlink -f): follow file symlinks
  # hop by hop, then let cd -P resolve any directory symlinks.
  local target="$1" dir link hops=0
  while [ -L "$target" ] && [ "$hops" -lt 40 ]; do
    link="$(readlink "$target")"
    case "$link" in
      /*) target="$link" ;;
      *) target="$(dirname "$target")/$link" ;;
    esac
    hops=$((hops + 1))
  done
  if [ -d "$target" ]; then
    (cd -P "$target" 2>/dev/null && pwd)
  else
    dir="$(dirname "$target")"
    (cd -P "$dir" 2>/dev/null && printf '%s/%s' "$(pwd)" "$(basename "$target")")
  fi
}

# linked | new | conflict for $HOME/<rel> vs repo <src>
classify_target() {
  local rel="$1" src="$2" dst="$HOME/$1" child
  if [ -L "$dst" ]; then
    if [ -e "$dst" ] && [ "$(resolve_path "$dst")" = "$(resolve_path "$src")" ]; then
      echo linked
    else
      echo conflict
    fi
  elif [ ! -e "$dst" ]; then
    echo new
  elif [ -d "$dst" ] && [ -d "$src" ]; then
    # A real directory whose entries are all our links (stow "unfolded") is fine.
    for child in "$dst"/* "$dst"/.[!.]*; do
      [ -e "$child" ] || [ -L "$child" ] || continue
      [ -L "$child" ] && [ -e "$child" ] || { echo conflict; return; }
      case "$(resolve_path "$child")" in "$(resolve_path "$src")"/*) ;; *) echo conflict; return ;; esac
    done
    [ -n "$(ls -A "$src" 2>/dev/null)" ] && [ -z "$(ls -A "$dst" 2>/dev/null)" ] && { echo conflict; return; }
    echo linked
  else
    echo conflict
  fi
}

add_link() {
  local state
  state="$(classify_target "$1" "$2")"
  [ "$3" = skill ] && [ -L "$HOME/$(dirname "$1")" ] && state=new
  L_REL+=("$1") L_SRC+=("$2") L_KIND+=("$3") L_STATE+=("$state")
}

collect_stow_items() {
  local rel="$1" entry name
  for entry in "$DOTFILES_DIR/$PACKAGE/${rel:+$rel/}"* "$DOTFILES_DIR/$PACKAGE/${rel:+$rel/}".[!.]*; do
    [ -e "$entry" ] || continue
    name="${rel:+$rel/}$(basename "$entry")"
    if [ -d "$entry" ] && is_container "$name"; then
      [ -d "$HOME/$name" ] && [ ! -L "$HOME/$name" ] || CREATE_DIRS="$CREATE_DIRS $name"
      collect_stow_items "$name"
    else
      add_link "$name" "$entry" stow
    fi
  done
}

# Paths stow itself reports as conflicts (dry run, changes nothing).
stow_dry_run_conflicts() {
  stow -n -v -d "$DOTFILES_DIR" -t "$HOME" --restow "$PACKAGE" 2>&1 |
    sed -n \
      -e 's/.*over existing target \(.*\) since.*/\1/p' \
      -e 's/.*existing target is [^:]*: \(.*\)$/\1/p'
}

# A shell rc about to be backed up may hold settings the repo doesn't have
# (version managers, PATH tweaks, aliases). Show them so the user can decide
# what to keep before consenting: move keepers into the repo (every machine)
# or ~/.zshrc.local (this machine only), or answer N and do that first.
show_rc_settings() {
  local file="$1" lines
  case "$(basename "$file")" in .zshrc | .zprofile | .zshenv | .bashrc | .bash_profile) ;; *) return 0 ;; esac
  [ -f "$file" ] && [ ! -L "$file" ] || return 0
  lines="$(grep -vE '^[[:space:]]*(#|$)' "$file" 2>/dev/null)"
  [ -n "$lines" ] || return 0
  printf '      %ssettings in this file (not carried over; keep what you need in the repo or ~/.zshrc.local):%s\n' "$C_DIM" "$C_RESET"
  printf '%s\n' "$lines" | sed 's/^/        /'
}

link_preflight() {
  section "Links into \$HOME"
  L_REL=() L_SRC=() L_STATE=() L_KIND=() CREATE_DIRS=""
  collect_stow_items ""
  collect_skill_items

  local i d
  for d in $CREATE_DIRS; do
    printf '  %s+%s ~/%s/ %s(directory will be created)%s\n' "$C_BLUE" "$C_RESET" "$d" "$C_DIM" "$C_RESET"
  done
  for i in "${!L_REL[@]}"; do
    case "${L_STATE[$i]}" in
      linked) printf '  %s✔%s ~/%s\n' "$C_GREEN" "$C_RESET" "${L_REL[$i]}" ;;
      new) printf '  %s+%s ~/%s %s-> %s%s\n' "$C_BLUE" "$C_RESET" "${L_REL[$i]}" "$C_DIM" "${L_SRC[$i]#"$DOTFILES_DIR"/}" "$C_RESET" ;;
      conflict)
        printf '  %s!%s ~/%s %s(exists and is not ours: will be backed up)%s\n' "$C_YELLOW" "$C_RESET" "${L_REL[$i]}" "$C_DIM" "$C_RESET"
        show_rc_settings "$HOME/${L_REL[$i]}"
        ;;
    esac
  done

  # Cross-check against stow's own dry run: anything it would refuse must be
  # covered by a planned backup, otherwise stop rather than guess.
  UNEXPECTED_CONFLICTS=""
  if command -v stow >/dev/null 2>&1; then
    local path covered
    while IFS= read -r path; do
      [ -n "$path" ] || continue
      covered=0
      for i in "${!L_REL[@]}"; do
        [ "${L_STATE[$i]}" = "conflict" ] || continue
        case "$path" in "${L_REL[$i]}" | "${L_REL[$i]}"/*) covered=1 ;; esac
      done
      [ "$covered" -eq 1 ] || UNEXPECTED_CONFLICTS="$UNEXPECTED_CONFLICTS $path"
    done <<EOF
$(stow_dry_run_conflicts)
EOF
    [ -z "$UNEXPECTED_CONFLICTS" ] || warn "stow reports conflicts not covered by the plan:$UNEXPECTED_CONFLICTS"
  else
    warn "stow is not installed, so the dry run was skipped"
  fi
}

count_state() {
  local want="$1" i n=0
  for i in "${!L_STATE[@]}"; do [ "${L_STATE[$i]}" = "$want" ] && n=$((n + 1)); done
  echo "$n"
}

apply_links() {
  local i d rel
  for d in $CREATE_DIRS; do mkdir -p "$HOME/$d"; done
  for i in "${!L_REL[@]}"; do
    rel="${L_REL[$i]}"
    mkdir -p "$(dirname "$HOME/$rel")"
    if [ "${L_STATE[$i]}" = "conflict" ]; then
      mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
      mv "$HOME/$rel" "$BACKUP_DIR/$rel" || die "Could not back up ~/$rel"
      info "  backed up ~/$rel -> $BACKUP_DIR/$rel"
    fi
  done

  stow -d "$DOTFILES_DIR" -t "$HOME" --restow "$PACKAGE" || die "stow failed (backups are in $BACKUP_DIR)"
  for i in "${!L_REL[@]}"; do
    case "${L_KIND[$i]}" in skill | tool) ln -sfn "${L_SRC[$i]}" "$HOME/${L_REL[$i]}" ;; esac
  done
}

planned_link() {
  local i
  for i in "${!L_REL[@]}"; do [ "${L_REL[$i]}" = "$1" ] && return 0; done
  return 1
}

# Link each folder that has a SKILL.md (anything else, such as Claude Code's
# synced/ cache, is not a skill). The first source to claim a name wins.
link_skill_dirs() {
  local dir name root
  for dir in "$@"; do
    dir="${dir%/}"
    [ -f "$dir/SKILL.md" ] || continue
    name="$(basename "$dir")"
    for root in $SKILL_ROOTS; do
      if planned_link "$root/$name"; then
        [ "$root" = "${SKILL_ROOTS%% *}" ] && warn "skill '$name' from $dir skipped: another source already provides it"
        continue
      fi
      add_link "$root/$name" "$dir" skill
    done
  done
}

# Link each agents/<tool>/*.md of a skill folder into that tool's agents folder. An existing
# file of the same name that is not ours is a conflict, backed up like any other.
link_agent_files() {
  local dir pair tool root file
  for dir in "$@"; do
    dir="${dir%/}"
    for pair in $AGENT_ROOTS; do
      tool="${pair%%:*}"
      root="${pair#*:}"
      for file in "$dir"/agents/"$tool"/*.md; do
        [ -f "$file" ] || continue
        [ -d "$HOME/$root" ] || case " $CREATE_DIRS " in *" $root "*) ;; *) CREATE_DIRS="$CREATE_DIRS $root" ;; esac
        planned_link "$root/$(basename "$file")" && continue
        add_link "$root/$(basename "$file")" "$file" tool
      done
    done
  done
}

collect_skill_items() {
  local root link
  # The old installer linked each root to agent-skills/ as a whole. Back that up
  # like any other conflict, then rebuild the root as a real directory of links.
  for root in $SKILL_ROOTS; do
    if [ -L "$HOME/$root" ] || { [ -e "$HOME/$root" ] && [ ! -d "$HOME/$root" ]; }; then
      L_REL+=("$root") L_SRC+=("") L_KIND+=(legacy) L_STATE+=(conflict)
    elif [ ! -d "$HOME/$root" ]; then
      CREATE_DIRS="$CREATE_DIRS $root"
    fi
  done
  link_skill_dirs "$DOTFILES_DIR"/agent-skills/*/
  [ -d "$KNO_HUB_KITS_DIR" ] && link_skill_dirs "$KNO_HUB_KITS_DIR"/*/
  link_agent_files "$DOTFILES_DIR"/agent-skills/*/
  [ -d "$KNO_HUB_KITS_DIR" ] && link_agent_files "$KNO_HUB_KITS_DIR"/*/
  [ -d "$KNO_HUB_BIN_DIR" ] && link_tool_files "$KNO_HUB_BIN_DIR"/*
  link_global_instructions
  # A skill removed or renamed at its source leaves its link behind. Report only.
  for root in $SKILL_ROOTS; do
    for link in "$HOME/$root"/*; do
      [ -L "$link" ] && [ ! -e "$link" ] && warn "dangling skill link ~/${link#"$HOME"/} (its source is gone; remove it by hand)"
    done
  done
  return 0
}

# Link kno-hub's global instruction file as each installed agent's user-level file. A
# machine without kno-hub, or an agent that is not installed, is skipped. An existing
# file of the same name that is not ours is a conflict and gets backed up, never deleted.
link_global_instructions() {
  local pair tool rel
  [ -f "$KNO_HUB_GLOBAL_FILE" ] || return 0
  for pair in $GLOBAL_INSTRUCTION_TARGETS; do
    tool="${pair%%:*}"
    rel="${pair#*:}"
    command -v "$tool" >/dev/null 2>&1 || [ -d "$HOME/$(dirname "$rel")" ] || continue
    planned_link "$rel" && continue
    add_link "$rel" "$KNO_HUB_GLOBAL_FILE" tool
  done
}

# Link each executable in kno-hub's bin/ into ~/.local/bin, so the doc tools run
# from any repo. Fail soft like the kits: no bin/ on this machine means nothing to
# do. An existing file of the same name that is not ours is a conflict and gets
# backed up like any other, never deleted.
link_tool_files() {
  local file name
  for file in "$@"; do
    [ -f "$file" ] && [ -x "$file" ] || continue
    name="$(basename "$file")"
    case "$name" in _*) continue ;; esac
    planned_link "$TOOL_DIR/$name" && continue
    add_link "$TOOL_DIR/$name" "$file" tool
  done
}

# --- Agent statusLine wiring ----------------------------------------------------
W_LABEL=() W_FILE=() W_VALUE=() W_STATE=() # state: ok | change | skip:<reason>

plan_wiring() {
  W_LABEL=() W_FILE=() W_VALUE=() W_STATE=()
  add_wiring "Claude Code" claude "$HOME/.claude/settings.json" \
    "{\"type\":\"command\",\"command\":\"$HOME/.config/oh-my-posh/claude-statusline.sh\"}"
  add_wiring "Antigravity CLI" "agy antigravity" "$HOME/.gemini/antigravity-cli/settings.json" \
    "{\"type\":\"command\",\"command\":\"oh-my-posh antigravity --config $HOME/.config/oh-my-posh/agy-omp.json\",\"enabled\":true}"
}

add_wiring() {
  # cli: space-separated command names; any one on PATH counts as installed
  local label="$1" cli="$2" file="$3" value="$4" state c found=""
  for c in $cli; do command -v "$c" >/dev/null 2>&1 && { found="$c"; break; }; done
  if [ -z "$found" ]; then
    state="skip:${cli%% *} not installed"
  elif [ ! -d "$(dirname "$file")" ]; then
    state="skip:$(dirname "$file") does not exist yet (start $found once)"
  elif ! command -v jq >/dev/null 2>&1; then
    state="skip:jq not installed"
  elif [ -f "$file" ] && ! jq empty "$file" >/dev/null 2>&1; then
    state="skip:$file is not valid JSON"
  elif [ -f "$file" ] && jq -e --argjson v "$value" '(.statusLine // {}) as $s | all($v | to_entries[]; $s[.key] == .value)' "$file" >/dev/null 2>&1; then
    state="ok"
  else
    state="change"
  fi
  W_LABEL+=("$label") W_FILE+=("$file") W_VALUE+=("$value") W_STATE+=("$state")
}

wiring_report() {
  section "Agent status lines"
  local i
  for i in "${!W_LABEL[@]}"; do
    case "${W_STATE[$i]}" in
      ok) printf '  %s✔%s %s\n' "$C_GREEN" "$C_RESET" "${W_LABEL[$i]}" ;;
      change)
        printf '  %s~%s %s: ~%s\n' "$C_BLUE" "$C_RESET" "${W_LABEL[$i]}" "${W_FILE[$i]#"$HOME"}"
        printf '      %scurrent:%s %s\n' "$C_DIM" "$C_RESET" "$([ -f "${W_FILE[$i]}" ] && jq -c '.statusLine // "none"' "${W_FILE[$i]}" || echo 'no settings file')"
        printf '      %snew:%s     %s\n' "$C_DIM" "$C_RESET" "${W_VALUE[$i]}"
        ;;
      skip:*) printf '  %s-%s %s %s(%s)%s\n' "$C_DIM" "$C_RESET" "${W_LABEL[$i]}" "$C_DIM" "${W_STATE[$i]#skip:}" "$C_RESET" ;;
    esac
  done
}

apply_wiring() {
  local i file tmp rel
  for i in "${!W_LABEL[@]}"; do
    [ "${W_STATE[$i]}" = "change" ] || continue
    file="${W_FILE[$i]}"
    rel="${file#"$HOME"/}"
    if [ -f "$file" ]; then
      mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
      cp -p "$file" "$BACKUP_DIR/$rel"
    else
      printf '{}\n' >"$file"
    fi
    tmp="$(mktemp)"
    if jq --argjson v "${W_VALUE[$i]}" '.statusLine = ((.statusLine // {}) + $v)' "$file" >"$tmp"; then
      cat "$tmp" >"$file" # keeps the file's permissions and any symlink
      info "  updated ${W_LABEL[$i]}$([ -f "$BACKUP_DIR/$rel" ] && printf ' (backup: %s)' "$BACKUP_DIR/$rel")"
    else
      warn "Could not update $file"
    fi
    rm -f "$tmp"
  done
}

# --- Codex CLI config -----------------------------------------------------------
CODEX_STATE="" CODEX_DIFF="" # state: ok | change | skip:<reason>

plan_codex() {
  local rc
  CODEX_DIFF=""
  if [ ! -x "$CODEX_CONFIG_SCRIPT" ]; then
    CODEX_STATE="skip:$CODEX_CONFIG_SCRIPT is missing"
  elif ! command -v codex >/dev/null 2>&1; then
    CODEX_STATE="skip:codex not installed"
  else
    CODEX_DIFF="$("$CODEX_CONFIG_SCRIPT" --check)"
    rc=$?
    case "$rc" in
      0) CODEX_STATE="ok" ;;
      10) CODEX_STATE="change" ;;
      *) CODEX_STATE="skip:$CODEX_CONFIG_SCRIPT failed" ;;
    esac
  fi
}

codex_report() {
  section "Codex CLI config"
  case "$CODEX_STATE" in
    ok) printf '  %s✔%s ~/.codex/config.toml has the defaults\n' "$C_GREEN" "$C_RESET" ;;
    change)
      printf '  %s~%s ~/.codex/config.toml: keys that are not set yet will be added (existing keys are never changed)\n' "$C_BLUE" "$C_RESET"
      printf '%s\n' "$CODEX_DIFF" | sed 's/^/      /'
      ;;
    skip:*) printf '  %s-%s Codex CLI %s(%s)%s\n' "$C_DIM" "$C_RESET" "$C_DIM" "${CODEX_STATE#skip:}" "$C_RESET" ;;
  esac
}

apply_codex() {
  BACKUP_DIR="$BACKUP_DIR" "$CODEX_CONFIG_SCRIPT" --apply >/dev/null && info "  updated ~/.codex/config.toml" || warn "Could not update ~/.codex/config.toml"
}

# --- Terminal.app profile (macOS) -----------------------------------------------
TERMINAL_STATE="" TERMINAL_DIFF="" # state: ok | change | skip:<reason>

plan_terminal() {
  local rc
  TERMINAL_DIFF=""
  if [ "$OS" != "mac" ]; then
    TERMINAL_STATE="skip:macOS only"
  elif [ ! -x "$TERMINAL_PROFILE_SCRIPT" ]; then
    TERMINAL_STATE="skip:$TERMINAL_PROFILE_SCRIPT is missing"
  else
    TERMINAL_DIFF="$("$TERMINAL_PROFILE_SCRIPT" --check)"
    rc=$?
    case "$rc" in
      0) TERMINAL_STATE="ok" ;;
      10) TERMINAL_STATE="change" ;;
      11) TERMINAL_STATE="skip:Google Sans Code font is not installed yet" ;;
      *) TERMINAL_STATE="skip:$TERMINAL_PROFILE_SCRIPT failed" ;;
    esac
  fi
}

terminal_report() {
  [ "$OS" = "mac" ] || return 0
  section "Terminal.app profile"
  case "$TERMINAL_STATE" in
    ok) printf '  %s✔%s Terminal.app already uses the shared "Dotfiles Dark" profile\n' "$C_GREEN" "$C_RESET" ;;
    change)
      printf '  %s~%s Terminal.app: import the shared "Dotfiles Dark" profile and make it the default (nothing is deleted)\n' "$C_BLUE" "$C_RESET"
      printf '%s\n' "$TERMINAL_DIFF" | sed 's/^/      /'
      ;;
    skip:*) printf '  %s-%s Terminal.app profile %s(%s)%s\n' "$C_DIM" "$C_RESET" "$C_DIM" "${TERMINAL_STATE#skip:}" "$C_RESET" ;;
  esac
}

apply_terminal() {
  BACKUP_DIR="$BACKUP_DIR" "$TERMINAL_PROFILE_SCRIPT" || warn "Could not apply the Terminal.app profile"
}

# ==============================================================================
detect_platform
load_deps
dependency_preflight
link_preflight
plan_wiring
wiring_report
plan_codex
codex_report
plan_terminal
terminal_report

if [ "$MODE" = "check" ]; then
  section "Summary (read-only check, nothing was changed)"
  if [ -n "$MISSING_REQ$MANUAL_REQ" ]; then
    info "Missing required dependencies:$(for i in $MISSING_REQ $MANUAL_REQ; do printf ' %s' "${D_ID[$i]}"; done)"
    exit 1
  fi
  [ -z "$MANUAL_OPT" ] || info "Optional, install by hand if wanted:$(for i in $MANUAL_OPT; do printf ' %s' "${D_ID[$i]}"; done)"
  info "All required dependencies are present."
  exit 0
fi

# --- 1. Dependencies ------------------------------------------------------------
REQUIRED_STILL_MISSING=""
[ -z "$MANUAL_OPT" ] || info "
Optional, install by hand if wanted (see 'install:' above):$(for i in $MANUAL_OPT; do printf ' %s' "${D_ID[$i]}"; done)"
if [ -n "$MANUAL_REQ" ]; then
  die "Required dependencies need a manual install first (see 'install:' above):$(for i in $MANUAL_REQ; do printf ' %s' "${D_ID[$i]}"; done). Nothing was changed."
fi
if [ -z "$MISSING_REQ$MISSING_OPT" ]; then
  info ""
  info "All installable dependencies are present."
else
  if [ "$OS" = "mac" ] && [ "$PKG" = "none" ]; then
    # shellcheck disable=SC2016 # the command is printed for the user, not run
    die 'Homebrew is required on macOS. Install it (https://brew.sh), then re-run: /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
  fi
  echo
  if [ -n "$MISSING_REQ" ]; then
    ask "Install missing dependencies? [a]ll / [r]equired only / [N]o:" a
  else
    ask "Install missing optional dependencies? [a]ll / [N]o:" a
  fi
  case "$REPLY_VALUE" in
    a | A | all) install_deps "$MISSING_REQ $MISSING_OPT" ;;
    r | R | required) [ -n "$MISSING_REQ" ] && install_deps "$MISSING_REQ" ;;
    *)
      if [ -n "$MISSING_REQ" ]; then
        info "Aborted. Nothing was changed."
        exit 0
      fi
      info "Skipping optional dependencies."
      ;;
  esac
  if [ -n "$REQUIRED_STILL_MISSING" ]; then
    die "Required dependencies still missing:$REQUIRED_STILL_MISSING. Nothing in \$HOME was changed; fix these and re-run."
  fi
  # Re-plan: stow and jq may have just been installed.
  link_preflight
  plan_wiring
  plan_codex
  plan_terminal # the font may have just been installed
fi

# --- 2. Links -------------------------------------------------------------------
if [ -n "$UNEXPECTED_CONFLICTS" ]; then
  die "Stopping before linking: stow found conflicts the installer can't back up safely:$UNEXPECTED_CONFLICTS"
fi
CONFLICTS="$(count_state conflict)" NEW_LINKS="$(count_state new)"
if [ "$CONFLICTS" -eq 0 ] && [ "$NEW_LINKS" -eq 0 ] && [ -z "$CREATE_DIRS" ]; then
  info ""
  info "All links are already in place."
else
  echo
  [ "$CONFLICTS" -gt 0 ] && info "$CONFLICTS existing item(s) marked ! will be moved to $BACKUP_DIR/ (not deleted)."
  ask "Create/update $((CONFLICTS + NEW_LINKS)) link(s) as listed above? [y/N]:" y
  case "$REPLY_VALUE" in
    y | Y | yes) ;;
    *) info "Aborted before linking. Dependencies (if any) were installed; \$HOME links are unchanged."; exit 0 ;;
  esac
  section "Linking"
  apply_links
  link_preflight
  if [ "$(count_state conflict)" -ne 0 ] || [ "$(count_state new)" -ne 0 ] || [ -n "$UNEXPECTED_CONFLICTS" ]; then
    die "Linking did not complete cleanly; see above. Backups: $BACKUP_DIR"
  fi
fi

# --- 3. Agent wiring ------------------------------------------------------------
CHANGES=0
for s in "${W_STATE[@]}"; do [ "$s" = "change" ] && CHANGES=$((CHANGES + 1)); done
if [ "$CHANGES" -gt 0 ]; then
  wiring_report
  echo
  ask "Update statusLine in $CHANGES settings file(s) as shown? Only the statusLine key changes. [y/N]:" y
  case "$REPLY_VALUE" in
    y | Y | yes) apply_wiring ;;
    *) info "Skipped status line wiring." ;;
  esac
fi
if [ "$CODEX_STATE" = "change" ]; then
  echo
  ask "Seed the Codex CLI keys above into ~/.codex/config.toml? Only keys that are not set yet are added. [y/N]:" y
  case "$REPLY_VALUE" in
    y | Y | yes) apply_codex ;;
    *) info "Skipped Codex config." ;;
  esac
fi
if [ "$TERMINAL_STATE" = "change" ]; then
  echo
  ask "Import the shared Terminal.app profile and make it the default as shown above? Prefs are backed up first. [y/N]:" y
  case "$REPLY_VALUE" in
    y | Y | yes) apply_terminal ;;
    *) info "Skipped Terminal.app profile." ;;
  esac
fi

# --- Summary --------------------------------------------------------------------
section "Done"
[ -d "$BACKUP_DIR" ] && info "Backups: $BACKUP_DIR (move items back to restore; remove the symlink first)"
info "Manual follow-ups, if not done already:"
case "$OS" in
  wsl) info "  - Windows Terminal: Settings > Defaults > Appearance > Font face = a Nerd Font Mono (below)" ;;
  mac) info "  - Terminal.app is handled by scripts/terminal-profile.sh; iTerm2 or others: set the font to a Nerd Font Mono (below)" ;;
  linux) info "  - Terminal emulator: set the font to a Nerd Font Mono (below)" ;;
esac
info "      CaskaydiaCove Nerd Font Mono or GoogleSansCode Nerd Font Mono (listed as ... NFM)."
info "      Use the Mono variant only: NF and NFP (Propo) icons overflow their cells and misalign."
[ "$(basename "${SHELL:-}")" = "zsh" ] || info "  - Make zsh your login shell: chsh -s \"\$(command -v zsh)\""
info "  - Open a new terminal to load the new shell config."
