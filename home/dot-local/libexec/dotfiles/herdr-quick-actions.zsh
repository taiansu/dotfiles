#!/bin/zsh
# Run in a temporary Herdr terminal, keeping the caller's working directory.
set -eu -o pipefail

pick() { fzf --no-multi --layout=reverse --prompt="$1 > " }

actions=(
  'Edit Config Files'
  'Switch output audio device'
  'Switch mic input device'
  'spf — Superfile'
  'nzo — Find and open files'
  'nlof — Open recent files'
)
action=$(print -rl -- "${actions[@]}" | pick 'Quick Actions') || exit 0
case "$action" in
  'Edit Config Files')
    configs=(.zshrc .config/zsh/aliasrc .config/nvim .config/herdr-app/keys.json
             .config/herdr-app/settings.json .config/herdr/config.toml .config/ghostty/config)
    config=$(print -rl -- "${configs[@]}" | pick 'Edit') || exit 0
    exec nvim -- "$HOME/$config"
    ;;
  'Switch '*)
    kind=output
    [[ $action == 'Switch mic '* ]] && kind=input
    device=$(SwitchAudioSource -a -t "$kind" | pick "$kind") || exit 0
    exec SwitchAudioSource -t "$kind" -s "$device"
    ;;
  spf*)  exec spf ;;
  nzo*)  exec "$HOME/.local/libexec/dotfiles/zoxide_openfiles_nvim.sh" ;;
  nlof*) exec "$HOME/.local/libexec/dotfiles/fzf_listoldfiles.sh" ;;
esac
