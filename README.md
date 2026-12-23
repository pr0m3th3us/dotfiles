# Dotfiles (Symlink Farm)

A modular, cross-platform dotfile repository using **GNU Stow** for configuration management and shared cross-agent skills between macOS and Linux/WSL.

---

## 📂 Repository Structure

```text
~/projects/dotfiles/
├── install.sh                  # Consent-first bootstrap for macOS & Linux/WSL
├── deps.list                   # Single list of every dependency (read by install.sh)
├── AGENTS.md                   # Rules for AI agents (CLAUDE.md / GEMINI.md point here)
├── README.md                   # Documentation
├── reviews/                    # Code reviews, one dated folder each: YYYY-MM-DD-<slug>/review.md
├── tests/
│   ├── chrome-debug/           # chrome-debug tests: names, simulated WSL, and `run.sh` against a stand-in browser
│   └── remind/                 # remind CLI tests (`node --test tests/remind/`): help, parsing, symlinked entry points
├── scripts/
│   ├── codex-config.sh         # Seeds ~/.codex/config.toml (status line, trust, fallback files)
│   ├── terminal-profile.sh     # macOS: gives the current user the shared Terminal.app profile (run once per account)
│   └── terminal/               # `Dotfiles Dark.terminal`, the importable profile it applies
├── agent-skills/               # Canonical source for AI Agent Skills
│   ├── remind/                 # Reminders mirrored to Google Tasks and Calendar
│   └── visual/                 # Illustrated HTML and printable explainers
└── common/                     # Stowed package linked directly to $HOME
    ├── .local/bin/remind       # `remind list | show <ID> | auth`: a repo's reminders (runs remind.mjs)
    ├── .local/bin/chrome-debug # `chrome-debug` / `cdebug`: start or attach to Chrome with remote debugging (mac, Linux, WSL)
    ├── .config/
    │   └── oh-my-posh/         # OMP themes (system/claude/agy) + claude-statusline.sh
    ├── .zshrc                  # Modular Zsh entrypoint
    └── .zsh/
        ├── 00-env.zsh          # Homebrew, PATH, pnpm, mise, zoxide
        ├── 10-history.zsh      # History options & keybindings
        ├── 20-completion.zsh   # Compinit, zstyle rules, fzf
        ├── 30-plugins.zsh      # Autosuggestions & syntax highlighting
        ├── 40-aliases.zsh      # Common aliases & binary normalization
        ├── 45-functions.zsh    # Shell functions (restow)
        ├── 50-prompt.zsh       # Oh My Posh initialization
        ├── 55-tab-title.zsh    # Dynamic terminal tab title (folder/command/ssh host)
        └── os/
            ├── mac.zsh         # macOS-specific environment & aliases
            └── wsl.zsh         # WSL-specific clipboard & interop
```

---

## 🚀 Quick Setup

### On a new machine (macOS or WSL)

```bash
cd ~/projects
git clone <your-dotfiles-repo-url> dotfiles
cd dotfiles
./install.sh
```

Prerequisites: `bash`, `sudo` (Linux/WSL), and [Homebrew](https://brew.sh) on macOS.

The installer asks before every change and is safe to re-run:

1. **Dependency check (read-only).** Reads `deps.list`, checks each entry for this platform, and prints what is missing, who needs it, and the exact install command.
2. **Consent:** `[a]ll missing / [r]equired only / [N]o`. `N` with required dependencies missing exits with nothing changed.
3. **Install** via `apt`/`brew`, scripted installers, or the Nerd Font installer (on WSL the font goes onto the Windows host). Everything is re-checked; if a required dependency is still missing it stops before touching `$HOME`.
4. **Link check (read-only).** Shows each item as ✔ linked, `+` new link, or `!` existing and not ours. Cross-checked with `stow -n` (a dry run). If an existing shell rc (e.g. `~/.zshrc`) is marked `!`, its active settings are printed: nothing in it is carried over, so move what you need into the repo (every machine) or `~/.zshrc.local` (this machine only) first.
5. **Consent**, then any `!` items are **moved** to `~/.dotfiles_backup_<timestamp>/` (never deleted), `stow --restow common` links the package, and each skill is linked into `~/.claude/skills`, `~/.gemini/config/skills`, `~/.agents/skills` and `~/.codex/skills` (see [AI Agent Skills](#-ai-agent-skills-antigravity--claude-code)). An older whole-folder `skills` symlink is marked `!` and backed up like any other conflict.
6. **Agent status lines.** With consent, sets only the `statusLine` key in `~/.claude/settings.json` and `~/.gemini/antigravity-cli/settings.json` (backed up first).
7. **Codex CLI config.** With consent, and only if `codex` is installed, `scripts/codex-config.sh` adds the keys that are not set yet to `~/.codex/config.toml`: fallback entry files (`CLAUDE.md`, `GEMINI.md`), reasoning effort, the built-in status line and trust for each repo under `~/projects`. A key that is already set is never changed, so a `/statusline` choice survives. Codex has no status line command hook, so oh-my-posh cannot draw it. `scripts/codex-config.sh --check` shows the plan and changes nothing.

```bash
./install.sh --check   # read-only report; exit 1 if something required is missing
./install.sh --yes     # non-interactive: install all missing deps and accept every prompt
```

### Terminal font

The prompt and agent status lines need a Nerd Font. Either of these works; the installer installs CaskaydiaCove if neither is present:

* **CaskaydiaCove Nerd Font Mono** (`oh-my-posh font install CascadiaCode`)
* **GoogleSansCode Nerd Font Mono** (`oh-my-posh font install GoogleSansCode`)

Always pick the **Mono** variant (shown as `… NFM` in font pickers). The plain `NF` variant draws icons wider than one cell and `NFP` (Propo) is proportional; both make powerline caps and icons misalign, most visibly in macOS Terminal.app. Mono keeps icons small but aligned.

### Same Terminal look on every macOS account

Terminal.app keeps its profiles and fonts per user, so two accounts on one Mac can look different even with identical dotfiles. `scripts/terminal-profile.sh` imports the `Dotfiles Dark` profile (`scripts/terminal/Dotfiles Dark.terminal`: Google Sans Code NF SemiBold 14, 120×30, one set of colors, spacing and anti-aliasing) and makes it the default for new windows. `./install.sh` does this for you on macOS (it shows the plan and asks first, and installs the font if missing), so on a new account `git pull && ./install.sh` is enough. To run it by hand:

```sh
scripts/terminal-profile.sh --check     # read-only: font, profile, current default
scripts/terminal-profile.sh             # apply; backs up Terminal prefs to ~/.dotfiles_backup_<timestamp>/
```

It refuses to run if the font is missing, and it never deletes a profile, so you can switch back in Terminal > Settings > Profiles. The profile mirrors the author's working setup, which uses the `NFP` font variant; it is not the Mono advice above, so icons may sit slightly off in a few themes. To change the shared look, adjust a profile in Terminal, then Profiles > ⋯ > Export, rename it to `Dotfiles Dark`, and replace the `.terminal` file.

### What GNU Stow does with existing files

Stow never overwrites silently: a real file or a foreign symlink where it wants a link makes it abort everything. A real *directory* is different: stow quietly links our files *inside* it, mixing them with yours. That is why `install.sh` backs up the whole existing entry first. `~/.config` and `~/.local` are treated as shared containers: only the entries inside them are linked.

---

## 📦 Dependencies (`deps.list`)

One row per dependency: `id | tier | check | brew | apt | fallback | required_by`. The header of `deps.list` documents every field. **Whenever you add a config or script that needs a new tool, add its row in the same commit** (see `AGENTS.md`), then confirm with `./install.sh --check`.

**Python packages for the agent skills** (`playwright`, its `chromium` browser, `pymupdf`) are installed by `install.sh` into one venv at `~/.venvs/agent-skills` (set `AGENT_VENV` to move it), using the `pip:` and `pwinstall:` installers in `deps.list`. It also drops a `.pth` file in your user site-packages so plain `python3` can import them; the skill scripts need no changes and nothing needs activating. On Debian/Ubuntu the `python3-venv` row installs the venv module first, and Chromium is installed with `--with-deps` so its system libraries come in through `sudo apt` in the same run. The chromium step creates the venv and installs playwright into it if they are missing, even when another python3 (mise's, say) already has playwright. If Homebrew upgrades Python and the packages stop importing, delete `~/.venvs/agent-skills` and re-run `./install.sh`.

---

## 🧠 AI Agent Skills (Claude Code, Antigravity & Codex)

Skills in this repo reside in `agent-skills/<skill-name>/SKILL.md`.

* **Claude Code** looks up: `~/.claude/skills/<skill-name>` $\rightarrow$ the skill's folder
* **Antigravity / Gemini CLI** looks up: `~/.gemini/config/skills/<skill-name>` $\rightarrow$ the skill's folder
* **Codex CLI** looks up: `~/.agents/skills/<skill-name>` and `~/.codex/skills/<skill-name>` $\rightarrow$ the skill's folder (it scans both and lists a skill once)

Every `skills` folder is a real directory holding one symlink per skill. `install.sh` links every folder that has a `SKILL.md`, from two places:

1. `agent-skills/` in this repo.
2. kno-hub's `kits/`, only on a machine where kno-hub is cloned (default `~/projects/kno-hub/kits`; set `KNO_HUB_KITS_DIR` to change it). A machine without kno-hub skips this silently. If a name exists in both places, `agent-skills/` wins and the installer warns.

The installer also links `agents/claude/<name>.md` and `agents/agy/<name>.md` from each skill folder into the corresponding agent's directory. The runbook skill and its step runners come from `kits/runbook/` in kno-hub. Start a new agent session after relinking to load the new definitions.

**Benefit**: Editing a skill's files is instantly shared across all tools and tracked in Git, because the links point at the repo. **Adding or removing a skill folder needs `./install.sh` to be re-run**; a link whose skill was removed is reported as dangling and left for you to delete. Claude Code keeps its own `synced/` cache inside `~/.claude/skills`, which is outside this repo.

### Global agent instructions

Pramit's user-level rules live in kno-hub (private), not here: this repo is public. On a machine where kno-hub is cloned, `install.sh` links `kno-hub/agent-config/global-instructions.md` as `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`, for each agent that is installed (set `KNO_HUB_GLOBAL_FILE` to change the source). An existing file of the same name is marked `!` and moved to the backup folder. agy has no user-level instruction file wired in yet.

### `cdebug` v2

`cdebug` starts or focuses your default Chrome debug profile. Set `CDEBUG_DEFAULT_PROFILE`
in `~/.zshrc.local` to choose the default (otherwise `kalpchitra`). An optional
`[PROFILE]` always uses this default when omitted, including with `--port`.

| Command | Action |
| --- | --- |
| `cdebug start [PROFILE]` or `cdebug open [PROFILE]` | Start or focus the profile. Repeat `--url URL` to open specific pages. |
| `cdebug list` | Show all known profiles and their running state. |
| `cdebug status [PROFILE]` | Show the profile’s session and tabs. |
| `cdebug stop [PROFILE]` | Stop the profile’s session. |
| `cdebug set PROFILE` or `cdebug update PROFILE` | Update `--name LABEL`, `--account EMAIL`, or both without starting Chrome. |
| `cdebug help [COMMAND]` | Show the overview or examples and options for one command. |

In a terminal, enter `yes` or `y` within 60 seconds to create a missing profile and
open Chrome for sign-in. An explicit `no` or `n` cancels with exit 0. A timeout, closed
input, or invalid answer exits 1. Without a terminal, a missing profile fails immediately.
Scripts can use `chrome-debug --v2 start work --create` to create it without prompting.
Existing profiles open without a prompt. Use `--dir PATH` for a custom directory.

Start options also work on their own. For example, `cdebug --url https://example.com`
opens a page in your default profile. The shortcuts `cdebug-kalpchitra` and `cdebug-dsn`
start their respective profiles.

The zsh alias selects `chrome-debug --v2`. Scripts can use that executable and flag directly.
Use `cdebug --version` to check the active interface. In an already-open zsh session,
run `source ~/.zsh/40-aliases.zsh` to pick up the updated alias.

### `chrome-debug` legacy interface

Starts Chrome with remote debugging (defaults to port 9222) and an isolated profile, or attaches to the session already running and opens the given URLs in it (with no URL, brings its window forward and exits non-zero if it cannot; `open` and `--open` are accepted and mean the same, and a profile folder named `open` is still selected by `open` on its own). Supports named profiles (e.g. `chrome-debug kalpchitra`, `chrome-debug dsn`), automatic port allocation for concurrent profiles (assigns next free port >= 9222), `--port <port>` (if the profile is already running on another port, checks that `<port>` is free, stops the current instance and reopens on `<port>`; refuses if unavailable), `--name <label>` and `--account <email>` (set the display name in `.name` and account label in `.account` without opening Chrome; combine with `--open` or `--port` to apply and open, and a legacy second line in `.account` is still read as a fallback), `--status [profile]` (lists active sessions and open tabs), `--stop [profile]` and `--list` (existing profiles, the Google account each is signed in to, running or not, with a warning when two profiles share an account). Profiles are stored under `~/.chrome-debug-<profile>` on macOS/Linux and `%USERPROFILE%\.chrome-debug-<profile>` when using Windows Chrome on WSL (reusing an existing `~/.chrome-debug-<profile>` if present; pass `-d <path>` if both exist). A folder with exactly the typed name wins over an alias, over the email shorthand (`user@example.com` for `user`) and over reading a dotted word as a URL. A name with no folder yet is refused unless `--new` is given; an explicit directory path is created as given. Works on macOS, Linux and WSL (uses Windows Chrome there). Under WSL2 NAT networking Windows Chrome is reachable from Windows only; for WSL-side tools set `networkingMode=mirrored` under `[wsl2]` in `%UserProfile%\.wslconfig` and run `wsl --shutdown`. Chrome and `ss` (`iproute2` on Linux/WSL) are optional dependencies in `deps.list`.

A session counts as a profile's only when the process listening on its port is that profile's browser: `--status`, `--list` and attaching to a running profile check the listener's PID (`/proc` on Linux, `Get-NetTCPConnection` for Windows Chrome, `lsof` on macOS) and refuse to show tabs or open one otherwise. `--stop` signals only processes whose real executable is Chrome or Chromium. Launches are serialized per user through a lock in `$TMPDIR`; one that cannot get the lock within 40 seconds (`CHROME_DEBUG_LOCK_WAIT`) exits without starting anything. Set `CHROME_DEBUG_CHROME` to use a specific browser binary, for example Linux Chromium under WSL. After changing the launcher run `tests/chrome-debug/profiles.sh` (names, profile creation and the alias; macOS, Linux or WSL) `tests/chrome-debug/wsl.sh` (the WSL paths against a simulated Windows; Linux or WSL) and `tests/chrome-debug/run.sh`, which drives the real script against a stand-in browser on Linux or WSL (about 30 seconds; needs `python3`).

### kno-hub commands in `~/.local/bin`

`install.sh` also links kno-hub's commands, `sdoc` (the doc command: check, lint, reword, approve, upgrade and more), `pin` (the ideaboard helper), and `runbook` (the runbook board and checklist helper), into `~/.local/bin`, so they run from any repo. The earlier `doc-lint`, `doc-reword` and `doc-approve` commands no longer exist; delete any links to them left in `~/.local/bin` from an earlier run. Each is an executable in kno-hub's `bin/` (default `~/projects/kno-hub/bin`; set `KNO_HUB_BIN_DIR` to change it); a name starting with `_` is a helper and is not linked. Like the kits, this only happens on a machine where kno-hub is cloned and is skipped silently elsewhere. An existing file of the same name is marked `!` and moved to the backup folder, never deleted. The commands need Node 22 or newer (`node` in `deps.list`, optional). Adding a command to kno-hub's `bin/` needs `./install.sh` to be re-run.

For the runbook migration, update both checkouts before rerunning `./install.sh`. The installer offers to back up the old runbook links and put the kno-hub links in their place. Runbook requires a local kno-hub checkout.

---

## ⚙️ Adding New Configs to Dotfiles

### Adding an app inside `~/.config`

1. Move the configuration folder into `common/.config/<app>`:

   ```bash
   mkdir -p ~/projects/dotfiles/common/.config/git
   mv ~/.config/git/config ~/projects/dotfiles/common/.config/git/
   ```

2. Add any tools the config needs to `deps.list`.

3. Re-run the installer (it backs up the old path and links the new one):

   ```bash
   ./install.sh
   ```

   If nothing needs backing up, `restow` is the quick equivalent for the linking step (`stow -d ~/projects/dotfiles -t ~ --restow common`; `restow -d <dir>` for another clone). Editing an already-linked file needs neither.

### Runtimes (Python, Java, …)

Use `mise` (activated in `00-env.zsh`) rather than per-language managers like pyenv or SDKMAN, e.g. `mise use -g python@3.12 java@temurin-21`.

### Multiple users on one machine

Each user keeps their own clone at `~/projects/dotfiles` and runs `./install.sh` once; sync with `git pull` like any other environment. On macOS, Homebrew must have a single owner: other users run it as that owner rather than with their own account.

### Machine-Specific Untracked Secrets

Create `~/.zshrc.local` for machine-local tokens, API keys, or work-specific paths. It is automatically sourced at the end of `.zshrc` and ignored by Git.
