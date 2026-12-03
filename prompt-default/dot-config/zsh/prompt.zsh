# prompt-default: the original hand-rolled prompt, now on the gitstatus engine.
#   ~/p/…/dir [branch↓1↑2x1●2+3…4≡1] $              [12:34:56]
# Colors come from ZSH_PALETTE (palette.zsh); `bg-refresh` re-sources this file.

prompt_git_render() {
  PROMPT_GIT=''
  (( PROMPT_GIT_REPO )) || return 0
  local input=${ZSH_PALETTE[input]} ahead=${ZSH_PALETTE[git-ahead]}
  local dirty=${ZSH_PALETTE[git-dirty]} staged=${ZSH_PALETTE[git-staged]}
  local stash=${ZSH_PALETTE[path]}
  local s=" [%F{$input}${PROMPT_GIT_BRANCH}"
  (( PROMPT_GIT_DETACHED ))   && s=" [%F{$ahead}:%F{$input}${PROMPT_GIT_BRANCH}"
  (( PROMPT_GIT_BEHIND ))     && s+="%F{$ahead}↓${PROMPT_GIT_BEHIND}"
  (( PROMPT_GIT_AHEAD ))      && s+="%F{$ahead}↑${PROMPT_GIT_AHEAD}"
  (( PROMPT_GIT_CONFLICTED )) && s+="%F{$dirty}⇵${PROMPT_GIT_CONFLICTED}"
  (( PROMPT_GIT_STAGED ))     && s+="%F{$staged}●${PROMPT_GIT_STAGED}"
  (( PROMPT_GIT_UNSTAGED ))   && s+="%F{$dirty}○${PROMPT_GIT_UNSTAGED}"
  (( PROMPT_GIT_UNTRACKED ))  && s+="%F{$dirty}+${PROMPT_GIT_UNTRACKED}"
  (( PROMPT_GIT_STASHED ))    && s+="%F{$stash}%B≡${PROMPT_GIT_STASHED}%b"
  PROMPT_GIT="${s}%f]"
}

local _path="%F{${ZSH_PALETTE[path]}}%(4~|%-1~/…/%2~|%3~)%f"
local _prompt=${PROMPT_CHAR:-\$}
(( SHLVL > 1 )) && _prompt+='′'

prompt_apply_layout 0 1 \
  "${_path}"'${PROMPT_GIT}' \
  "${_prompt}%b%f%k%F{${ZSH_PALETTE[input]}} " \
  "%F{${ZSH_PALETTE[clock]}}[%*]%f" \
  "${SSH_CLIENT:+⇄}"
