# fawdots — agnoster-style powerline prompt, colored from the wallpaper.
#
# Segment colors come from ~/.local/state/fawdots/zsh-colors.zsh, which
# matugen regenerates on every wallpaper change / light-dark toggle (see
# matugen/templates/zsh-colors.zsh). It's re-sourced in precmd, so already
# open shells pick up a new palette on their next prompt.
#
#   [✘ status] user@host ▶ ~/path ▶  branch ± ▶
#
# Needs a Nerd/Powerline font for  and  (kitty falls back to
# Symbols Nerd Font automatically).

setopt prompt_subst
autoload -Uz add-zsh-hook

FAW_COLORS_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/fawdots/zsh-colors.zsh"
FAW_SEP=$''     #
FAW_BRANCH=$''  #

# Neutral fallbacks for a first run before matugen has ever generated colors.
FAW_USER_BG='#3a3a3a' FAW_USER_FG='#e0e0e0'
FAW_DIR_BG='#539bf5'  FAW_DIR_FG='#0d1117'
FAW_GIT_CLEAN_BG='#57ab5a' FAW_GIT_CLEAN_FG='#0d1117'
FAW_GIT_DIRTY_BG='#c69026' FAW_GIT_DIRTY_FG='#0d1117'
FAW_ERR_BG='#e5534b'  FAW_ERR_FG='#ffffff'

_faw_bg=''

# _faw_segment BG FG TEXT — opens a segment, drawing the arrow from the
# previous one.
_faw_segment() {
	if [[ -n $_faw_bg ]]; then
		_faw_prompt+="%K{$1}%F{$_faw_bg}${FAW_SEP}%F{$2} $3 "
	else
		_faw_prompt+="%K{$1}%F{$2} $3 "
	fi
	_faw_bg=$1
}

_faw_end() {
	_faw_prompt+="%k%F{$_faw_bg}${FAW_SEP}%f "
}

_faw_git() {
	local branch
	branch=$(git symbolic-ref --short -q HEAD 2>/dev/null) \
		|| branch=$(git rev-parse --short HEAD 2>/dev/null) \
		|| return
	# Referenced as ${_faw_branch} rather than spliced into PROMPT: with
	# prompt_subst on (oh-my-zsh sets it), a branch named like $(cmd) would
	# otherwise execute. Expansion results aren't re-expanded; %% escaped.
	_faw_branch=${branch//\%/%%}
	if [[ -n $(git status --porcelain --ignore-submodules=dirty 2>/dev/null | head -n1) ]]; then
		_faw_segment "$FAW_GIT_DIRTY_BG" "$FAW_GIT_DIRTY_FG" "${FAW_BRANCH} "'${_faw_branch}'" ±"
	else
		_faw_segment "$FAW_GIT_CLEAN_BG" "$FAW_GIT_CLEAN_FG" "${FAW_BRANCH} "'${_faw_branch}'
	fi
}

_faw_precmd() {
	local last=$?
	[[ -r $FAW_COLORS_FILE ]] && source "$FAW_COLORS_FILE"
	_faw_prompt='' _faw_bg=''
	(( last != 0 )) && _faw_segment "$FAW_ERR_BG" "$FAW_ERR_FG" "✘ $last"
	_faw_segment "$FAW_USER_BG" "$FAW_USER_FG" '%n@%m'
	_faw_segment "$FAW_DIR_BG" "$FAW_DIR_FG" '%~'
	_faw_git
	_faw_end
	# %{…%} not needed: zsh measures %K/%F escapes itself.
	PROMPT=$_faw_prompt
}

add-zsh-hook precmd _faw_precmd
RPROMPT=''
