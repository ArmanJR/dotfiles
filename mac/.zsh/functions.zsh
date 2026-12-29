# =============================================================================
# Advanced Functions and Utilities
# Complex functions for enhanced productivity
# =============================================================================

# =============================================================================
# Project Management Functions
# =============================================================================

# Create a project in the current directory, push it to a new GitHub repo, then open it in Zed
# Usage: newproject <name> [description] [--python|--go|--web|--ext|--ts] [--public|--local]
#   --web     React frontend (Vite)
#   --ext     Chrome extension with React (WXT)
#   --ts      plain TypeScript on Node
#   --public  make the GitHub repo public (default: private)
#   --local   skip GitHub entirely
newproject() {
    emulate -L zsh

    local usage="Usage: newproject <name> [description] [--python|--go|--web|--ext|--ts] [--public|--local]"
    local project_type="general" visibility="private"
    local -a args

    while (( $# )); do
        case "$1" in
            --python|--go|--web|--ext|--ts) project_type="${1#--}" ;;
            --public|--local) visibility="${1#--}" ;;
            -h|--help)        echo "$usage"; return 0 ;;
            -*)               echo "newproject: unknown option: $1\n$usage" >&2; return 1 ;;
            *)                args+=("$1") ;;
        esac
        shift
    done

    if (( ${#args} < 1 || ${#args} > 2 )); then
        echo "newproject: expected a name and an optional quoted description\n$usage" >&2
        return 1
    fi

    local name="${args[1]}" description="${args[2]}"
    local dir="$PWD/$name" repo="ArmanJR/$name"
    local name_pattern='^[a-z0-9]+([.-][a-z0-9]+)*$'

    if [[ ! "$name" =~ $name_pattern || "$name" == *.git ]]; then
        echo "newproject: invalid name '$name' (use lowercase letters, digits, dashes and dots)" >&2
        return 1
    fi

    if [[ -e "$dir" || -L "$dir" ]]; then
        echo "newproject: $dir already exists" >&2
        return 1
    fi

    if [[ "$visibility" != local ]]; then
        echo "newproject: checking that $repo is free on GitHub"
        local response
        if response=$(gh api "repos/$repo" --jq .full_name 2>&1); then
            echo "newproject: GitHub repo already exists: $response" >&2
            return 1
        elif [[ "$response" != *"HTTP 404"* ]]; then
            # Only a 404 means the name is free; anything else is a network or auth problem
            echo "newproject: could not check GitHub: $response" >&2
            return 1
        fi
    fi

    echo "newproject: creating $project_type project in $dir"
    mkdir "$dir" || return 1

    if ! (
        builtin cd -q "$dir" || exit 1
        _newproject_files "$name" "$project_type" "$description" || exit 1
        git init -q -b main || exit 1
        prek-init "$project_type" || echo "newproject: continuing without pre-commit hooks" >&2
        git add -A || exit 1
        # A commit stops when a hook fixes a file, so let the hooks tidy generated files first
        [[ -f .pre-commit-config.yaml ]] && prek run >/dev/null 2>&1
        git add -A && git commit -q -m "chore: initial commit"
    ); then
        echo "newproject: setup failed, incomplete project left in $dir" >&2
        return 1
    fi

    # GitHub comes last so that a local failure never leaves an empty remote repo behind
    if [[ "$visibility" != local ]]; then
        local -a create_repo=(gh repo create "$repo" "--$visibility" --source="$dir" --remote=origin --push)
        [[ -n "$description" ]] && create_repo+=(--description "$description")

        echo "newproject: creating $visibility GitHub repo $repo"
        if ! "${create_repo[@]}"; then
            echo "newproject: GitHub step failed, but the project is committed in $dir. Retry with:" >&2
            if git -C "$dir" remote get-url origin >/dev/null 2>&1; then
                echo "  git -C ${(q-)dir} push -u origin main" >&2
            else
                echo "  ${(@q-)create_repo}" >&2
            fi
            return 1
        fi
    fi

    cd "$dir" || return 1
    echo "newproject: $name is ready"

    if command -v zed >/dev/null 2>&1; then
        zed .
    else
        echo "newproject: zed not found, skipping editor" >&2
    fi
}

# Write the starter files for newproject into the current directory
# Usage: _newproject_files <name> <type> <description>
_newproject_files() {
    emulate -L zsh

    local name="$1" project_type="$2" description="$3"
    local title="${(C)name//[.-]/ }"
    local -a header=("# $title") commands=("None yet.") layout=("None yet.")
    local -a ignore=(
        "# Environment" .env ".env.*" "!.env.example" ""
        "# OS, editor and logs" .DS_Store .idea/ .vscode/ "*.log" .claude/settings.local.json
    )
    [[ -n "$description" ]] && header+=("" "$description")

    case "$project_type" in
        python)
            local -a uv_args=(--name "$name" --no-readme --vcs none --no-workspace --author-from none)
            if [[ -n "$description" ]]; then
                # uv writes the description into TOML unescaped
                local escaped="${description//\\/\\\\}"
                uv_args+=(--description "${escaped//\"/\\\"}")
            else
                uv_args+=(--no-description)
            fi
            uv init "${uv_args[@]}" || return 1
            commands=("- Run: \`uv run ${name//./-}\`" "- Add a dependency: \`uv add <package>\`")
            layout=("- \`src/\`: package code")
            ignore+=("" "# Python" __pycache__/ "*.py[cod]" .venv/ dist/ build/ "*.egg-info/" .pytest_cache/ .ruff_cache/ .mypy_cache/)
            ;;
        go)
            go mod init "github.com/ArmanJR/$name" || return 1
            commands=("- Run: \`go run .\`" "- Test: \`go test ./...\`")
            ignore+=("" "# Go" /bin/ "*.test" "*.out" go.work)
            ;;
        web|ext|ts)
            _newproject_typescript "$name" "$project_type" "$description" || return 1
            commands=("- Dev: \`pnpm dev\`" "- Check: \`pnpm lint\` and \`pnpm typecheck\`")
            ignore+=("" "# Node" node_modules/ dist/ coverage/ "*.local" "*.tsbuildinfo")
            case "$project_type" in
                web)
                    commands+=("- Build: \`pnpm build\` (output in \`dist/\`)")
                    layout=("- \`src/main.tsx\`: entry point" "- \`src/App.tsx\`: root component")
                    ;;
                ext)
                    commands+=("- Build: \`pnpm build\` (output in \`.output/\`)" "- Package for the store: \`pnpm zip\`")
                    layout=("- \`entrypoints/\`: background script, content script and popup" "- \`wxt.config.ts\`: manifest settings such as permissions")
                    ignore+=(.output/ .wxt/ "stats*.json" stats.html web-ext.config.ts)
                    ;;
                ts)
                    commands+=("- Run: \`pnpm start\`")
                    layout=("- \`src/index.ts\`: entry point")
                    ;;
            esac
            ;;
    esac

    print -rl -- "${header[@]}" > README.md &&
        print -rl -- "${header[@]}" "" "## Commands" "" "${commands[@]}" "" "## Layout" "" "${layout[@]}" > CLAUDE.md &&
        ln -s CLAUDE.md AGENTS.md &&
        print -rl -- "${ignore[@]}" > .gitignore &&
        touch .env.example codebook.toml
}

# Scaffold a TypeScript project in the current directory and install its packages
# Usage: _newproject_typescript <name> <web|ext|ts> <description>
_newproject_typescript() {
    emulate -L zsh

    local name="$1" project_type="$2" description="$3"
    local -a dev_packages settings=("name=$name" version=0.1.0 scripts.lint=oxlint)

    case "$project_type" in
        web)
            pnpm create vite@latest . --template react-ts --no-interactive --no-immediate || return 1
            settings+=("scripts.typecheck=tsc -b")
            ;;
        ext)
            pnpm dlx wxt@latest init . --template react --pm pnpm --no-git || return 1
            # Drop the placeholder description, which would end up in the extension manifest
            pnpm pkg delete description scripts.compile || return 1
            settings+=("scripts.typecheck=tsc --noEmit")
            dev_packages=(oxlint)
            ;;
        ts)
            mkdir src &&
                print -r -- "console.log(\"Hello from $name!\");" > src/index.ts &&
                print -r -- '{ "private": true, "type": "module" }' > package.json &&
                print -rl -- '{' '  "compilerOptions": {' \
                    '    "target": "es2023",' '    "module": "nodenext",' '    "types": ["node"],' \
                    '    "strict": true,' '    "noEmit": true,' '    "allowImportingTsExtensions": true,' \
                    '    "verbatimModuleSyntax": true,' '    "erasableSyntaxOnly": true' \
                    '  },' '  "include": ["src"]' '}' > tsconfig.json || return 1
            settings+=("scripts.dev=node --watch src/index.ts" "scripts.start=node src/index.ts")
            settings+=(scripts.typecheck=tsc)
            dev_packages=(typescript @types/node oxlint)
            ;;
    esac

    [[ -n "$description" ]] && settings+=("description=$description")
    pnpm pkg set "${settings[@]}" || return 1

    pnpm install || return 1
    if (( ${#dev_packages} )); then
        pnpm add --save-dev "${dev_packages[@]}" || return 1
    fi
}

# Initialize prek pre-commit hooks in the current repo
# Usage: prek-init [type]   — type: python | go | web | ext | ts | general (default)
# Copies a template .pre-commit-config.yaml if one doesn't exist, then installs the git hook.
prek-init() {
    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        echo "prek-init: not inside a git repository" >&2
        return 1
    fi

    if ! command -v prek >/dev/null 2>&1; then
        echo "prek-init: prek not found. Install with: uv tool install prek" >&2
        return 1
    fi

    local project_type="${1:-general}"
    local config_dest=".pre-commit-config.yaml"
    local template_dir="${XDG_CONFIG_HOME:-$HOME/.config}/prek"

    if [[ -f "$config_dest" ]]; then
        echo "prek-init: $config_dest already exists, skipping template copy"
    else
        local template
        case "$project_type" in
            python) template="$template_dir/python.yaml" ;;
            go)     template="$template_dir/go.yaml" ;;
            web|ext|ts) template="$template_dir/typescript.yaml" ;;
            *)      template="$template_dir/default.yaml" ;;
        esac

        if [[ ! -f "$template" ]]; then
            echo "prek-init: template not found at $template" >&2
            return 1
        fi

        cp "$template" "$config_dest"
        echo "prek-init: copied $template -> $config_dest"
    fi

    if ! prek install --install-hooks; then
        echo "prek-init: hook installation failed" >&2
        return 1
    fi
    echo "prek-init: hooks installed"
}

# Generate .gitignore from gitignore.io templates
# Usage: gi python,node,macos
gi() { curl -sLw "\n" "https://www.toptal.com/developers/gitignore/api/$*" }

# Run a command with the project's .env loaded, without leaking it into this shell
# Usage: with-env <command> [args...]
# Looks for .env in the current directory, then in each parent up to the git root.
with-env() (
    emulate -L zsh

    if (( $# == 0 )); then
        echo "Usage: with-env <command> [args...]" >&2
        return 1
    fi

    local dir=${PWD:A} root
    root=$(git rev-parse --show-toplevel 2>/dev/null) || root=$dir
    while [[ ! -f $dir/.env && $dir != ${root:A} && $dir != / ]]; do
        dir=${dir:h}
    done

    if [[ ! -f $dir/.env ]]; then
        echo "with-env: no .env found from $PWD up to $root" >&2
        return 1
    fi

    echo "with-env: loading $dir/.env" >&2
    set -a
    source "$dir/.env" || return 1
    set +a

    "$@"
)

# List variable names from .env and .env.example with their state, never their values
# Usage: what-env
# States: set, empty, missing (only in .env.example). Finds each file the way with-env does.
# Files are parsed, not sourced; quoted multi-line values are skipped over.
what-env() {
    emulate -L zsh

    local root file dir line name rest quote c i
    local -a match mbegin mend names
    local -A found state
    root=$(git rev-parse --show-toplevel 2>/dev/null) || root=$PWD

    for file in .env .env.example; do
        dir=${PWD:A}
        while [[ ! -f $dir/$file && $dir != ${root:A} && $dir != / ]]; do
            dir=${dir:h}
        done
        if [[ ! -f $dir/$file ]]; then
            echo "# $file: not found"
            continue
        fi
        if [[ ! -r $dir/$file ]]; then
            echo "what-env: cannot read $dir/$file" >&2
            return 1
        fi
        echo "# $file: $dir/$file"
        found[$file]=1

        quote=""  # open quote character, or \ for a line continuation
        while IFS= read -r line || [[ -n $line ]]; do
            line=${line%$'\r'}
            if [[ -n $quote ]]; then
                rest=$line
                [[ $quote == "\\" ]] && quote=""
            elif [[ $line =~ '^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$' ]]; then
                name=$match[2] rest=$match[3]
                names+=($name)
                state[$file:$name]=empty
            else
                continue
            fi

            for (( i = 1; i <= $#rest; i++ )); do
                c=$rest[i]
                if [[ -n $quote && $c == $quote ]]; then
                    quote=""
                    continue
                elif [[ -z $quote && $c == [\'\"] ]]; then
                    quote=$c
                    continue
                elif [[ $c == "\\" && $quote != "'" ]]; then
                    (( i == $#rest )) && [[ -z $quote ]] && quote="\\"
                    (( i++ ))
                elif [[ -z $quote && $c == [[:space:]] ]]; then
                    continue
                elif [[ -z $quote && $c == "#" ]] && (( i == 1 )); then
                    break
                elif [[ -z $quote && $c == "#" && $rest[i-1] == [[:space:]] ]]; then
                    break
                fi
                state[$file:$name]=set
            done
        done < "$dir/$file"

        [[ -n $quote ]] && echo "what-env: unclosed quote in $dir/$file, later variables may be hidden" >&2
    done

    if (( $#found == 0 )); then
        echo "what-env: no .env or .env.example found from $PWD up to $root" >&2
        return 1
    fi

    local note
    for name in ${(ou)names}; do
        note=""
        [[ -n $found[.env.example] && -z $state[.env.example:$name] ]] && note="  (not in .env.example)"
        printf '%-8s %s%s\n' "${state[.env:$name]:-missing}" "$name" "$note"
    done
}

# Quick commit function
qcommit() {
    local message="$*"
    if [[ -z "$message" ]]; then
        echo "Usage: qcommit <commit message>"
        return 1
    fi

    git add .
    git commit -m "$message"

    # Ask if user wants to push
    echo -n "Push to remote? (y/N): "
    read -r response
    if [[ "$response" =~ ^[Yy]$ ]]; then
        git push
    fi
}

# =============================================================================
# Development Server Functions
# =============================================================================

# Live reload development server
devserver() {
    local port="${1:-3000}"
    local dir="${2:-.}"

    echo "Starting development server on port $port..."
    echo "Serving directory: $dir"

    if command -v live-server >/dev/null 2>&1; then
        live-server --port="$port" --open="$dir"
    elif command -v python3 >/dev/null 2>&1; then
        cd "$dir" && python3 -m http.server "$port"
    else
        echo "No suitable server found. Install live-server or use Python."
    fi
}

# Port checker and killer
port() {
    local port_num="$1"

    if [[ -z "$port_num" ]]; then
        echo "Usage: port <port_number>"
        return 1
    fi

    local pid=$(lsof -ti tcp:"$port_num")

    if [[ -n "$pid" ]]; then
        echo "Port $port_num is in use by PID $pid"
        ps -p "$pid" -o pid,ppid,comm
        echo -n "Kill process? (y/N): "
        read -r response
        if [[ "$response" =~ ^[Yy]$ ]]; then
            kill -9 "$pid"
            echo "Process $pid killed"
        fi
    else
        echo "Port $port_num is free"
    fi
}

# =============================================================================
# File and Directory Operations
# =============================================================================

# Smart find function
smartfind() {
    local query="$1"
    local path="${2:-.}"

    if [[ -z "$query" ]]; then
        echo "Usage: smartfind <search_term> [path]"
        return 1
    fi

    if command -v fd >/dev/null 2>&1; then
        fd "$query" "$path"
    else
        find "$path" -iname "*$query*" 2>/dev/null
    fi
}

# Duplicate file finder
finddupes() {
    local directory="${1:-.}"

    echo "Finding duplicate files in: $directory"

    if command -v fdupes >/dev/null 2>&1; then
        fdupes -r "$directory"
    else
        find "$directory" -type f -exec md5 {} \; | sort | uniq -d -w 32 | cut -c 35-
    fi
}

# Disk usage analyzer
usage() {
    local path="${1:-.}"
    local depth="${2:-1}"

    if command -v ncdu >/dev/null 2>&1; then
        ncdu "$path"
    elif command -v dust >/dev/null 2>&1; then
        dust -d "$depth" "$path"
    else
        du -h -d "$depth" "$path" | sort -hr
    fi
}

# =============================================================================
# Network and System Functions
# =============================================================================

# Network connectivity test
nettest() {
    local hosts=("8.8.8.8" "1.1.1.1" "google.com" "github.com")

    for host in "${hosts[@]}"; do
        if ping -c 1 -W 1000 "$host" >/dev/null 2>&1; then
            echo "✅ $host - Connected"
        else
            echo "❌ $host - Failed"
        fi
    done
}

# Speed test
speedtest() {
    if command -v speedtest-cli >/dev/null 2>&1; then
        speedtest-cli
    else
        echo "Installing speedtest-cli..."
        pip3 install speedtest-cli
        speedtest-cli
    fi
}

# System resource monitor
resources() {
    echo "=== CPU Usage ==="
    top -l 1 -n 10 | grep "CPU usage"

    echo -e "\n=== Memory Usage ==="
    vm_stat | head -n 10

    echo -e "\n=== Disk Usage ==="
    df -h | head -n 5

    echo -e "\n=== Network Connections ==="
    lsof -i -nP 2>/dev/null | grep ESTABLISHED | wc -l | awk '{print $1 " established connections"}'

    echo -e "\n=== Load Average ==="
    uptime
}

portwho() {
  local port="${1:-8080}"

  echo "Processes listening on port $port:"
  lsof -nP -iTCP:"$port" -sTCP:LISTEN

  echo
  echo "With working directories:"
  lsof -nP -iTCP:"$port" -sTCP:LISTEN -t | while read -r pid; do
    echo "PID: $pid"
    ps -p "$pid" -o pid,ppid,user,command
    echo "CWD: $(lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed 's/^n//')"
    echo
  done
}

portkill() {
  local port="${1:-8080}"
  local pids
  pids=$(lsof -nP -iTCP:"$port" -sTCP:LISTEN -t)

  if [[ -z "$pids" ]]; then
    echo "No process listening on port $port"
    return 0
  fi

  echo "Killing process(es) on port $port:"
  echo "$pids"
  kill $pids
}

portnuke() {
  local port="${1:-8080}"
  portwho "$port"

  echo -n "Kill process(es) listening on port $port? [y/N] "
  read -r confirm

  if [[ "$confirm" == "y" || "$confirm" == "Y" ]]; then
    lsof -nP -iTCP:"$port" -sTCP:LISTEN -t | xargs kill
  else
    echo "Not killing anything."
  fi
}

# =============================================================================
# Docker and Container Functions
# =============================================================================

# Docker cleanup with options
docker-nuke() {
    echo "⚠️  This will remove ALL Docker containers, images, and volumes!"
    echo -n "Are you sure? Type 'yes' to continue: "
    read -r response

    if [[ "$response" == "yes" ]]; then
        local -a ids

        ids=("${(@f)$(docker ps -aq)}")
        (( ${#ids} )) && docker stop "${ids[@]}"

        ids=("${(@f)$(docker ps -aq)}")
        (( ${#ids} )) && docker rm "${ids[@]}"

        ids=("${(@f)$(docker images -q)}")
        (( ${#ids} )) && docker rmi "${ids[@]}"

        ids=("${(@f)$(docker volume ls -q)}")
        (( ${#ids} )) && docker volume rm "${ids[@]}"

        ids=("${(@f)$(docker network ls -q)}")
        (( ${#ids} )) && docker network rm "${ids[@]}"

        docker system prune -af
        echo "Docker cleanup complete!"
    else
        echo "Cancelled"
    fi
}

# Container stats monitoring
docker-monitor() {
    if [[ $(docker ps -q | wc -l) -gt 0 ]]; then
        docker stats --format "table {{.Container}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}\t{{.BlockIO}}"
    else
        echo "No running containers"
    fi
}

# =============================================================================
# Git Advanced Functions
# =============================================================================

# Git repository analysis
git-stats() {
    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        echo "Not a git repository"
        return 1
    fi

    echo "=== Repository Statistics ==="
    echo "Branch: $(git branch --show-current)"
    echo "Total commits: $(git rev-list --all --count)"
    echo "Contributors: $(git log --format='%aN' | sort -u | wc -l)"
    echo "Files tracked: $(git ls-files | wc -l)"

    echo -e "\n=== Recent Activity ==="
    git log --oneline -10

    echo -e "\n=== Top Contributors ==="
    git log --format='%aN' | sort | uniq -c | sort -nr | head -5
}

# Interactive git add
git-add-interactive() {
    if command -v fzf >/dev/null 2>&1; then
        git status --porcelain | fzf -m --preview 'git diff --color=always {2}' | awk '{print $2}' | xargs git add
    else
        git add -i
    fi
}

# =============================================================================
# Productivity and Workflow Functions
# =============================================================================

# Focus mode - block distracting websites
focus() {
    local mode="${1:-on}"
    local hosts_file="/etc/hosts"
    local focus_marker="# FOCUS MODE"
    local sites=("reddit.com" "twitter.com" "facebook.com" "youtube.com" "instagram.com")

    case "$mode" in
        on)
            echo "Enabling focus mode..."
            for site in "${sites[@]}"; do
                if ! grep -q "$site" "$hosts_file"; then
                    echo "127.0.0.1 $site $focus_marker" | sudo tee -a "$hosts_file" >/dev/null
                    echo "127.0.0.1 www.$site $focus_marker" | sudo tee -a "$hosts_file" >/dev/null
                fi
            done
            sudo dscacheutil -flushcache
            echo "✅ Focus mode enabled"
            ;;
        off)
            echo "Disabling focus mode..."
            sudo sed -i '' "/$focus_marker/d" "$hosts_file"
            sudo dscacheutil -flushcache
            echo "✅ Focus mode disabled"
            ;;
        *)
            echo "Usage: focus [on|off]"
            ;;
    esac
}

# Pomodoro timer (runs in background)
pomodoro() {
    local duration=${1:-25}
    (sleep $((duration * 60)) && \
        osascript -e 'display notification "Pomodoro complete!" with title "Focus Timer"' && \
        afplay /System/Library/Sounds/Glass.aiff 2>/dev/null &)
    echo "Pomodoro started for ${duration}m (running in background)"
}

# =============================================================================
# Learning and Documentation Functions
# =============================================================================

# Quick cheatsheet lookup
cheat() {
    local tool="$1"
    if [[ -z "$tool" ]]; then
        echo "Usage: cheat <tool/command>"
        return 1
    fi

    if command -v cheat >/dev/null 2>&1; then
        command cheat "$tool"
    else
        curl -s "cheat.sh/$tool"
    fi
}

# Man page with better formatting
man() {
    env \
        LESS_TERMCAP_mb="$(printf '\e[1;31m')" \
        LESS_TERMCAP_md="$(printf '\e[1;31m')" \
        LESS_TERMCAP_me="$(printf '\e[0m')" \
        LESS_TERMCAP_se="$(printf '\e[0m')" \
        LESS_TERMCAP_so="$(printf '\e[1;44;33m')" \
        LESS_TERMCAP_ue="$(printf '\e[0m')" \
        LESS_TERMCAP_us="$(printf '\e[1;32m')" \
        man "$@"
}
