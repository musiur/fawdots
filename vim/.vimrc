" fawdots — vim follows the desktop light/dark mode.
"
" Colors come from the terminal: no termguicolors, so the default scheme
" uses kitty's 16 ANSI colors, which matugen themes from the wallpaper.
" 'background' picks the light or dark variant; theme-toggle sends SIGUSR1
" so open vims switch along with everything else.

" A ~/.vimrc stops vim loading defaults.vim on its own; keep its defaults.
unlet! skip_defaults_vim
source $VIMRUNTIME/defaults.vim

function! s:FawdotsMode() abort
  let l:f = expand('~/.local/state/fawdots/theme-mode')
  let l:mode = filereadable(l:f) ? get(readfile(l:f, '', 1), 0, 'dark') : 'dark'
  let &background = l:mode ==# 'light' ? 'light' : 'dark'
endfunction
call s:FawdotsMode()

augroup fawdots_theme
  autocmd!
  autocmd SigUSR1 * call s:FawdotsMode() | redraw!
augroup END
