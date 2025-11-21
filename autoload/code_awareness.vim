" code_awareness.vim - VimScript compatibility layer for Code Awareness
" Helper functions for Code Awareness

" Guard against multiple loads
if exists('g:loaded_code_awareness_autoload')
  finish
endif
let g:loaded_code_awareness_autoload = 1

" Helper for Lua to call autocmd callbacks
function! code_awareness#_autocmd_callback(group_id, event) abort
  " Delegate to Lua platform layer
  lua require('code-awareness.platform.vim')._autocmd_dispatch(
        \ vim.eval('a:group_id'),
        \ vim.eval('a:event'))
endfunction

" Global callback function for socket reads (called from Python3 thread)
function! CodeAwarenessReadCallback(message) abort
  " Call into Lua global function
  lua _G.CodeAwarenessReadCallback(vim.eval('a:message'))
endfunction
