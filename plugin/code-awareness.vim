" code-awareness.vim - Code Awareness plugin entry point
" Maintainer: Code Awareness
" License: MIT

if exists('g:loaded_code_awareness')
  finish
endif
let g:loaded_code_awareness = 1

" Detect implementation mode
let s:use_lua = has('nvim')

" Check version requirements
if has('nvim')
  " Neovim 0.5.0+ required
  if !has('nvim-0.5.0')
    echohl WarningMsg
    echom 'code-awareness requires Neovim >= 0.5.0'
    echohl None
    finish
  endif
else
  " Vim 8.2+ required
  if v:version < 802
    echohl WarningMsg
    echom 'code-awareness requires Vim >= 8.2'
    echohl None
    finish
  endif

  " Python3 required for Vim
  if !has('python3')
    echohl WarningMsg
    echom 'code-awareness requires Python3 support in Vim'
    echohl None
    finish
  endif

  " Signs required for Vim highlighting
  if !has('signs')
    echohl WarningMsg
    echom 'code-awareness requires +signs support in Vim'
    echohl None
    finish
  endif
endif

" Define user commands based on implementation
if s:use_lua
  " Neovim: Use Lua implementation
  command! -nargs=* CodeAwareness lua require('code-awareness.commands').execute(<f-args>)
else
  " Vim: Use VimScript implementation
  command! -nargs=* CodeAwareness call code_awareness#vim_impl#execute_command(<f-args>)
endif

" Auto-start on VimEnter if configured
function! s:OnVimEnter() abort
  if s:use_lua
    lua require('code-awareness').on_vim_enter()
  else
    call code_awareness#vim_impl#on_vim_enter()
  endif
endfunction

augroup CodeAwarenessInit
  autocmd!
  autocmd VimEnter * call s:OnVimEnter()
augroup END
