# --- Common Aliases -------------------------------------------
alias ll='ls -AlFh --color=auto'
alias al='ls -Alhrt --color=auto'
alias alt='ls -Alrt --color=auto'
alias lt='ls -lhrt --color=auto'

alias gs='git status -sb'
alias gfs='git fetch 2>/dev/null; git status -sb'
alias gl='git log --oneline --graph --decorate -20'
alias c='code .'

# Command normalization across distributions
if command -v batcat >/dev/null 2>&1; then
  alias bat='batcat'
fi

if command -v fdfind >/dev/null 2>&1; then
  alias fd='fdfind'
fi

# Antigravity CLI: the Homebrew cask ships `agy`; other installs ship `antigravity`
if ! command -v agy >/dev/null 2>&1 && command -v antigravity >/dev/null 2>&1; then
  alias agy='antigravity'
fi

# Chrome remote debugging sessions. A machine picks its own bare `cdebug` profile by
# setting CDEBUG_DEFAULT_PROFILE in ~/.zshrc.local.
alias cdebug='CHROME_DEBUG_DEFAULT_PROFILE=${CDEBUG_DEFAULT_PROFILE:-kalpchitra} chrome-debug --v2'
alias cdebug-kalpchitra='chrome-debug --v2 start kalpchitra'
alias cdebug-dsn='chrome-debug --v2 start dsn'
