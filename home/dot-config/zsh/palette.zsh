# Background-aware colors for the prompt and command-line highlighting.
#
# Mode selection, first match wins:
#   1. ZSH_BG=light|dark   (set it in ~/.config/zsh/local.zsh or the environment)
#   2. OSC 11 query: ask the terminal for its background color, 0.1 s timeout
#   3. dark
#
# Consumers read ZSH_PALETTE[<role>]. Run `bg-refresh` after switching the
# terminal between light and dark themes in an open shell.

typeset -gA ZSH_PALETTE

# Roles. Dark values are the original One Dark-ish colors. Light values follow
# the Rex "Coastal Linen" theme (bg #faf6ee): its accent for the path, its text
# color for input, and its terminal ANSI colors for everything else.
typeset -gA _zsh_palette_dark=(
  path         '#86b8c9'
  input        '#c6c6c0'
  git-ahead    '#83c3bd'
  git-dirty    '#d88c82'
  git-staged   '#b4c982'
  time         '#9ca3b5'
  clock        '246'
  hl-command   '#98c379'
  hl-unknown   '#e06c75'
  hl-path      '#61afef'
  hl-string    '#e5c07b'
  hl-variable  '#c678dd'
  autosuggest  '#5c6370'
)
typeset -gA _zsh_palette_light=(
  path         '#12758a'  # accent
  input        '#3d4652'  # text
  git-ahead    '#2f8fa6'  # ANSI 6 cyan
  git-dirty    '#c25547'  # ANSI 1 red
  git-staged   '#57904d'  # ANSI 2 green
  time         '#7a828c'  # ANSI 8 bright black
  clock        '#7a828c'
  hl-command   '#57904d'  # ANSI 2 green
  hl-unknown   '#c25547'  # ANSI 1 red
  hl-path      '#3a74ad'  # ANSI 4 blue
  hl-string    '#ac8125'  # ANSI 3 yellow
  hl-variable  '#91589a'  # ANSI 5 magenta
  autosuggest  '#a3a5a7'  # scrollbar-hover gray, dimmer than input
)

# Set REPLY to the terminal background, "light" or "dark"; return 1 when unknown.
zsh_palette_query_background() {
  emulate -L zsh
  REPLY=''
  [[ -o interactive && -t 0 && -t 1 && $TERM != (dumb|linux) ]] || return 1
  [[ -r /dev/tty && -w /dev/tty ]] || return 1

  local saved reply='' c
  saved=$(stty -g </dev/tty 2>/dev/null) || return 1
  stty -echo -icanon </dev/tty 2>/dev/null
  printf '\e]11;?\e\\' >/dev/tty
  # Wait 0.1 s for the first byte; the rest of a reply arrives immediately.
  if read -rs -t 0.1 -k 1 c </dev/tty; then
    reply=$c
    while read -rs -t 0.05 -k 1 c </dev/tty; do
      reply+=$c
      [[ $c == $'\a' || $reply == *$'\e\\' ]] && break
    done
  fi
  stty $saved </dev/tty 2>/dev/null

  zsh_palette_classify "$reply"
}

# Set REPLY to "light" or "dark" from an OSC 11 reply; return 1 when unparsable.
zsh_palette_classify() {
  emulate -L zsh
  REPLY=''
  [[ $1 =~ 'rgb:([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4})' ]] || return 1
  local -a rgb=(); local h
  for h in $match; do
    # Channels may have 1-4 hex digits; scale each to 0-255.
    rgb+=$(( 16#$h * 255 / (16 ** ${#h} - 1) ))
  done
  (( 299 * rgb[1] + 587 * rgb[2] + 114 * rgb[3] > 127500 )) && REPLY=light || REPLY=dark
}

# Fill ZSH_PALETTE for the given mode (light|dark); anything else means dark.
zsh_palette_load() {
  emulate -L zsh
  local mode=dark
  [[ $1 == light ]] && mode=light
  if [[ $mode == light ]]; then
    ZSH_PALETTE=("${(@kv)_zsh_palette_light}")
  else
    ZSH_PALETTE=("${(@kv)_zsh_palette_dark}")
  fi
  ZSH_PALETTE[mode]=$mode
}

# Pick the mode from ZSH_BG, the terminal, or the dark default, then load it.
zsh_palette_detect() {
  emulate -L zsh
  local REPLY=dark
  case ${ZSH_BG-} in
    light|dark) REPLY=$ZSH_BG ;;
    *) zsh_palette_query_background || REPLY=dark ;;
  esac
  zsh_palette_load $REPLY
}

# Push the palette into fast-syntax-highlighting and zsh-autosuggestions.
zsh_palette_apply_highlight() {
  if (( ${+FAST_HIGHLIGHT_STYLES} )); then
    FAST_HIGHLIGHT_STYLES[command]="fg=${ZSH_PALETTE[hl-command]}"
    FAST_HIGHLIGHT_STYLES[builtin]="fg=${ZSH_PALETTE[hl-command]}"
    FAST_HIGHLIGHT_STYLES[alias]="fg=${ZSH_PALETTE[hl-command]}"
    FAST_HIGHLIGHT_STYLES[unknown-token]="fg=${ZSH_PALETTE[hl-unknown]},bold"
    FAST_HIGHLIGHT_STYLES[path]="fg=${ZSH_PALETTE[hl-path]},underline"
    FAST_HIGHLIGHT_STYLES[single-quoted-argument]="fg=${ZSH_PALETTE[hl-string]}"
    FAST_HIGHLIGHT_STYLES[double-quoted-argument]="fg=${ZSH_PALETTE[hl-string]}"
    FAST_HIGHLIGHT_STYLES[variable]="fg=${ZSH_PALETTE[hl-variable]}"
  fi
  # Keep suggestions dimmer than the command being edited.
  typeset -g ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE="fg=${ZSH_PALETTE[autosuggest]}"
}

# Re-detect the background and recolor the prompt and highlighting.
bg-refresh() {
  zsh_palette_detect
  zsh_palette_apply_highlight
  local layout=${XDG_CONFIG_HOME:-$HOME/.config}/zsh/prompt.zsh
  [[ ${DOTFILES_HIDE_PATH:-0} != 1 && -r $layout ]] && source $layout
  print -r -- "palette: ${ZSH_PALETTE[mode]}"
}

[[ -n ${ZSH_PALETTE[mode]-} ]] || zsh_palette_detect
