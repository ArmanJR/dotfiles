# macOS Dotfiles

Zsh-based development environment for macOS Apple Silicon. Managed via `sync.sh`, which diffs local files against this repo and applies changes interactively through `fzf`.

## Structure

```
Brewfile                 # Homebrew bundle for new-device package setup
.zshrc                    # Entry point — loads modules from .zsh/
.zshenv                   # Cargo env (sourced before .zshrc)
.zprofile                 # Homebrew shellenv
.zsh/
  homebrew.zsh            # Homebrew paths, env vars
  theme.zsh               # Powerlevel10k config
  languages.zsh           # Python (uv/pyenv), Go, Node (fnm), Rust, Bun
  cloud-tools.zsh         # AWS, GCP, Terraform, Pulumi
  dev-tools.zsh           # Docker, k8s, SSH, networking
  editors.zsh             # Neovim, VSCode, Zed, fzf integration
  ai-tools.zsh            # Codex runner and AI tool aliases
  aliases.zsh             # General aliases and shell utilities
  functions.zsh           # Utility functions, project scaffolding
  .p10k.zsh               # Powerlevel10k theme file
.gitignore_global         # Global gitignore
.ripgreprc                # ripgrep defaults
ghostty.config            # Ghostty terminal config
.config/
  nvim/                   # Neovim config
  opencode/               # OpenCode cloud/local config
  pnpm/                   # pnpm config (7-day wait before installing new releases)
  prek/                   # Pre-commit hook templates (default, python, go, typescript)
  zed/                    # Zed editor settings + keymap
.codex/                   # Global Codex instructions
.claude/                  # Claude Code settings, statusline, custom commands
vscode/                   # VSCode settings, keybindings, extensions list
sync.sh                   # Sync script
```

## New Device Setup

```bash
# 1. Homebrew
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
eval "$(/opt/homebrew/bin/brew shellenv)"

# 2. Clone dotfiles
git clone https://github.com/ArmanJR/dotfiles ~/code/dotfiles

# 3. Homebrew packages
brew bundle --file ~/code/dotfiles/mac/Brewfile

# 4. Rust toolchain (needed for cargo binaries, sourced in .zshenv)
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh

# 5. Claude Code (optional)
eval "$(fnm env --shell zsh)"
fnm install --lts
fnm default lts-latest
fnm use lts-latest
npm install -g @anthropic-ai/claude-code

# 6. Sync configs
~/code/dotfiles/mac/sync.sh --all

# 7. VSCode extensions (optional)
~/code/dotfiles/mac/vscode/install-extensions.sh

# 8. Reload
exec zsh
```

## Syncing

`sync.sh` pulls the latest repo, compares files against their targets, shows diffs via `fzf`, and applies selected changes with backups.

```
sync.sh --all          # Sync all configs
sync.sh --dry-run      # Preview changes without applying
sync.sh --agentic      # Non-interactive JSON manifest for AI agents
sync.sh --apply PATH --ids 1,3  # Apply specific changes from a manifest
```

Individual targets:

| Flag | What it syncs |
|------|---------------|
| `--zsh` | `~/.zsh/` |
| `--zshrc` | `~/.zshrc` |
| `--dotfiles` | `~/.zshenv`, `~/.zprofile`, `~/.gitignore_global`, `~/.ripgreprc`, `ghostty.config` |
| `--codex` | Global Codex instructions in `~/.codex/AGENTS.md` |
| `--claude` | `~/.claude/` |
| `--opencode` | `~/.config/opencode/` |
| `--vscode` | `~/Library/Application Support/Code/User/settings.json` |
| `--nvim` | `~/.config/nvim/` |
| `--zed` | `~/.config/zed/` |
| `--prek` | `~/.config/prek/` |
| `--pnpm` | `~/.config/pnpm/config.yaml` |
| `--tmux` | `~/.tmux.conf` |

Flags can be combined: `sync.sh --zsh --codex --dotfiles`.

## Codex permissions

Add to `~/.codex/config.toml` before the first table header. Allows workspace/Git writes, development cache writes, and network access; blocks `.agentignore` everywhere; and lets the agent request approval for exceptions.

```toml
model_reasoning_effort = "medium"
default_permissions = "protected-workspace"
approval_policy = "on-request"

[permissions.protected-workspace]
extends = ":workspace"

[permissions.protected-workspace.filesystem]
"/Users/arman/.cache" = "write"
"/Users/arman/Library/Caches/go-build" = "write"
"/**/.agentignore" = "deny"

[permissions.protected-workspace.filesystem.":workspace_roots"]
".git" = "write"

[permissions.protected-workspace.network]
enabled = true
```

Remove legacy `sandbox_mode` / `sandbox_workspace_write` settings, then start a new session with `codex` or `ai`. Keep CC Safety Net enabled. `codexskip` bypasses these protections. [Permission reference](https://learn.chatgpt.com/docs/permissions).

## Codex MCP selection

`ai` requires `jq` and a configured `context7` server. Other custom MCP servers are opt-in:

```sh
ai                              # Context7 only
ai --mcp chrome                 # Connect to your running Chrome
ai --mcp chrome-anon            # Launch Chrome with a temporary profile
ai --mcp another-server         # Any configured server; repeat --mcp for multiple
```

Aliases are defined in [.zsh/ai-tools.zsh](.zsh/ai-tools.zsh). For `chrome`, start Chrome 144+ and enable remote debugging at `chrome://inspect/#remote-debugging`.

Personal skills are opt-in too and stay out of this repo. `ai --skill NAME` attaches `~/.claude/armans/skills/NAME/SKILL.md` (override the folder with `AI_SKILLS_DIR`) for that session only; a skill that isn't on the machine is skipped with a warning:

```sh
ai --mcp chrome --skill eats    # Repeat --skill for multiple; invoke with /eats
```

Selected skills load as a session-only plugin named `armans` (via `--plugin-dir`), so no folder-trust prompt appears. If another command already uses the name, invoke it as `/armans:eats`.

To allow Chrome tool calls with `approval_policy = "never"`, add this to the existing `[mcp_servers.chrome-devtools]` section in `~/.codex/config.toml`:

```toml
default_tools_approval_mode = "approve"
```

## Notes

- `~/.codex/config.toml` is the authoritative, machine-local Codex configuration and is intentionally not managed by this repository. The `--codex` target syncs only global instructions.
- Shell scripts synced via `--claude` (e.g. `statusline.sh`) must be executable in git. Fix with: `git update-index --chmod=+x <file>`.
- `--all` syncs everything. Use `--dry-run` first to preview changes on a fresh machine.
