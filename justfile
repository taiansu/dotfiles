set shell := ["zsh", "-cu"]
# set windows-shell := ["powershell.exe", "-NoLogo", "-Command"]

default: homebrew mise vim npm bun agents uv omp finish

# Start a recording subshell with generic prompt and tab titles.
[no-cd]
hide-path:
    #!/usr/bin/env zsh
    printf '\e[22;0t'
    trap 'printf "\e[23;0t"' EXIT
    DOTFILES_HIDE_PATH=1 zsh -i

# Update Homebrew formulae and casks.
homebrew:
    -brew update
    -brew upgrade -y --greedy-latest

# Update Neovim plugins and Mason tools.
vim:
    -nvim --headless "+Lazy! sync" +qa
    -nvim --headless -c "autocmd User MasonUpdateAllComplete quitall" -c "MasonUpdateAll"

# Update mise and its plugins.
mise:
    -@mise self-update --yes
    -mise plugin update --yes

# Update global npm packages.
npm:
    # @npm update -g npm
    -npm update -g

# Update global Bun packages.
bun:
    -bun update -g

# Update uv-managed tools.
uv:
    -uv tool upgrade --all

agents:
    omp update
    pi update
    pi update --extensions

# Bootstrap basic CLI tools.
bootstrap: ensure-brew install-tools setup-config
      @echo "🎉 Development environment ready!"

# Regenerate the OMP zsh completion cache.
omp:
    mkdir -p ~/.cache/zsh/completions
    omp completions zsh > ~/.cache/zsh/completions/omp.zsh

# Install or update peon-ping with the local OMP adapter patch.
peon-ping: ensure-brew
    #!/usr/bin/env bash
    set -euo pipefail
    brew install peonping/tap/peon-ping
    peon-ping-setup
    bash "$(brew --prefix peonping/tap/peon-ping)/libexec/adapters/omp.sh"

    readonly adapter_dir="$HOME/.omp/agent/extensions/peon-ping"
    readonly adapter_file="$adapter_dir/peon-ping.ts"
    readonly patch_file={{quote(justfile_directory())}}/patches/peon-ping/omp-notification-lifecycle.patch

    if [[ ! -f "$adapter_file" ]]; then
        printf 'Error: upstream OMP adapter not found: %s\n' "$adapter_file" >&2
        exit 1
    fi
    if [[ ! -f "$patch_file" ]]; then
        printf 'Error: tracked OMP adapter patch not found: %s\n' "$patch_file" >&2
        exit 1
    fi
    if ! git -C "$adapter_dir" apply --check "$patch_file"; then
        printf 'Error: peon-ping OMP adapter changed upstream; refresh patch: %s\n' "$patch_file" >&2
        exit 1
    fi

    git -C "$adapter_dir" apply "$patch_file"

# Configure Pushover using credentials supplied via environment variables.
peon-ping-pushover:
    #!/usr/bin/env bash
    set -euo pipefail
    : "${PUSHOVER_USER_KEY:?Set PUSHOVER_USER_KEY before running this recipe}"
    : "${PUSHOVER_APP_TOKEN:?Set PUSHOVER_APP_TOKEN before running this recipe}"
    peon mobile pushover "$PUSHOVER_USER_KEY" "$PUSHOVER_APP_TOKEN"
    peon mobile test

# Install or update Collie and Herdr Plus.
herdr-plugins:
    herdr plugin install AltanS/collie --yes
    herdr plugin install cloudmanic/herdr-plus --yes
    # `install` swaps the checkout but restarts nothing: the launchd bridge keeps running the old binary.
    herdr plugin action invoke restart --plugin herdr.collie

# Invoke a Collie action through Herdr, mainly `stop`/`restart`; async, see `herdr plugin log list`.
collie action:
    herdr plugin action invoke {{quote(action)}} --plugin herdr.collie

# Start, stop or inspect the local Herdr server and Telegram bridge without enabling login items.
[no-cd]
herdr-telegram action:
    #!/usr/bin/env bash
    set -euo pipefail
    domain="gui/$(id -u)"
    prefix=com.herdr-remote
    cache="$HOME/Library/Caches/herdr-telegram"
    loaded() { launchctl print "$domain/$1" >/dev/null 2>&1; }
    running() { herdr status server --json | jq -e '.running' >/dev/null; }

    case {{quote(action)}} in
      start)
        mkdir -p "$cache"
        for worker in relay telegram; do
          label="$prefix.$worker"
          if loaded "$label"; then
            echo "Cannot start manual bridge: $label is already loaded." >&2
            exit 1
          fi
          # Keep the installed agent's command, environment and logs, but not its login registration.
          plutil -replace Label -string "$label.manual" -o "$cache/$worker.plist" \
            "$HOME/Library/LaunchAgents/$label.plist"
        done
        if ! running; then
          nohup herdr server </dev/null >>"$cache/server.log" 2>&1 &
          server=$!
          for ((i=0; i<100; i++)); do
            running && break
            kill -0 "$server" 2>/dev/null || break
            sleep 0.1
          done
          running || { echo "Herdr did not start; see $cache/server.log" >&2; exit 1; }
        fi
        for worker in relay telegram; do
          loaded "$prefix.$worker.manual" || launchctl bootstrap "$domain" "$cache/$worker.plist"
        done
        ;;
      stop)
        for worker in telegram relay; do
          label="$prefix.$worker.manual"
          if loaded "$label"; then launchctl bootout "$domain/$label"; fi
        done
        if running; then herdr server stop; fi
        ;;
      status)
        # A loaded job may be waiting to restart; only a live PID identifies a worker.
        worker() {
          local label pid
          for label in "$prefix.$1.manual" "$prefix.$1"; do
            if pid=$(launchctl print "$domain/$label" 2>/dev/null | awk '/^\tpid = / {print $3}'); then
              echo "${pid:-loaded (no PID)}"
              return
            fi
          done
          echo stopped
        }
        relay=$(worker relay)
        bot=$(worker telegram)
        printf 'Herdr server: %s\n' "$(herdr status server --json | jq -er '.status' || echo unknown)"
        printf 'Relay worker: %s\nTelegram bot worker: %s\n' "$relay" "$bot"

        bridge='not observed'
        api='not observed'
        # launchd gives each job its own process group, including uv's Python child.
        if [[ $bot =~ ^[0-9]+$ ]]; then
          if [[ $relay =~ ^[0-9]+$ ]] && /usr/sbin/lsof -nP -a -g "$bot,$relay" -iTCP -sTCP:ESTABLISHED -Fgn |
            awk -v bot="$bot" -v relay="$relay" '
              /^g/ { group = substr($0, 2) }
              /^n/ && split(substr($0, 2), addr, "->") == 2 {
                if (group == bot) clients[substr($0, 2)] = 1
                if (group == relay) peers[addr[2] "->" addr[1]] = 1
              }
              END { for (c in clients) if (c in peers) exit 0; exit 1 }
            '; then bridge=established; fi
          if /usr/sbin/lsof -nP -a -g "$bot" -iTCP@api.telegram.org:443 -sTCP:ESTABLISHED >/dev/null 2>&1; then
            api=established
          fi
        fi
        printf 'Bot <-> relay TCP: %s\nBot <-> api.telegram.org:443 direct TCP: %s\n' "$bridge" "$api"
        ;;
      *) echo "Usage: just herdr-telegram start|stop|status" >&2; exit 2 ;;
    esac

# Accept Tailscale DNS settings and refresh the macOS DNS cache.
tail-dns-on:
  tailscale set --accept-dns=true
  dscacheutil -flushcache

# Stop accepting Tailscale DNS settings and refresh the macOS DNS cache.
tail-dns-off:
  tailscale set --accept-dns=false
  dscacheutil -flushcache

karabiner_repo := justfile_directory() / "home/dot-config/karabiner/karabiner.json"
karabiner_live := home_directory() / ".config/karabiner/karabiner.json"

# Sync the newer Karabiner file; the app replaces symlinks when saving.
karabiner-sync:
    #!/usr/bin/env bash
    set -euo pipefail
    repo="{{karabiner_repo}}"; live="{{karabiner_live}}"
    if [[ -L "$live" ]]; then rm "$live"; fi
    if [[ ! -e "$live" ]]; then
        install -m 600 "$repo" "$live"; echo "repo → live (live was missing)"; exit 0
    fi
    jq empty "$repo" "$live"
    if (( $(wc -c < "$live") < 1000 )); then
        echo "refusing: live file looks like Karabiner's empty default; run again after fixing it" >&2; exit 1
    fi
    if diff -q <(jq -S . "$repo") <(jq -S . "$live") >/dev/null; then
        echo "in sync"; exit 0
    fi
    if [[ "$live" -nt "$repo" ]]; then
        cp "$live" "$repo"; echo "live → repo"
        git -C "{{justfile_directory()}}" --no-pager diff --stat -- home/dot-config/karabiner/karabiner.json
    else
        install -m 600 "$repo" "$live"; echo "repo → live"
    fi

[private]
ensure-brew:
    #!/usr/bin/env bash
    if ! command -v brew >/dev/null 2>&1; then
        echo "📦 Installing Homebrew..."
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    else
        echo "✓ Homebrew already installed"
    fi

[private]
install-tools: ensure-brew
      brew install git gh fzf fd ripgrep

[private]
setup-config:

[private]
finish:
    @printf '\n%.0s' {1,3}
    @printf '%.s─' $(seq 1 $(tput cols))
    @printf '%.s─' $(seq 1 $(tput cols))
    @printf '\n%.0s' {1,3}
    @fortune | $(just onesay)

[private]
onesay:
    @if command -v pokemonsay >/dev/null 2>&1; then \
        echo pokemonsay; \
    elif command -v cowsay >/dev/null 2>&1; then \
        echo cowsay; \
    else \
        echo echo; \
    fi
