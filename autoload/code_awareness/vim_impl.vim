" code_awareness/vim_impl.vim - Pure VimScript implementation for Vim 8.2+
" This provides the same functionality as the Lua implementation but using VimScript

" Guard against multiple loads
if exists('g:loaded_code_awareness_vim_impl')
  finish
endif
let g:loaded_code_awareness_vim_impl = 1

" State management
let s:state = {
      \ 'enabled': v:false,
      \ 'initialized': v:false,
      \ 'connected': v:false,
      \ 'client_guid': '',
      \ 'temp_guid': '',
      \ }

" Get the default socket directory with macOS sandbox awareness
function! s:GetDefaultSocketDir() abort
  if has('mac')
    let l:container_dir = expand('~/Library/Containers/com.codeawareness.muninn/Data/Library/Application Support/Kawa Code/sockets')
    if isdirectory(l:container_dir)
      return l:container_dir
    endif
    return expand('~/Library/Application Support/Kawa Code/sockets')
  endif
  return expand('~/.kawa-code/sockets')
endfunction

" Configuration (merged with user config)
let s:config = {
      \ 'enabled': v:true,
      \ 'debug': v:false,
      \ 'catalog_name': 'catalog',
      \ 'socket_dir': s:GetDefaultSocketDir(),
      \ 'connection_timeout': 5000,
      \ 'max_poll_attempts': 10,
      \ 'highlight': {
      \   'enabled': v:true,
      \   'colors': {
      \     'light': '#00b1a420',
      \     'dark': '#03445f',
      \   },
      \ },
      \ }

" ============================================================================
" Utility Functions
" ============================================================================

function! s:Log(level, message) abort
  if s:config.debug || a:level !=# 'DEBUG'
    echom '[code-awareness] ' . a:level . ': ' . a:message
  endif
endfunction

function! s:GetSocketPath(name) abort
  if has('win32')
    return '\\\\.\\pipe\\caw.' . a:name
  else
    return s:config.socket_dir . '/caw.' . a:name
  endif
endfunction

function! s:GenerateGUID() abort
  let l:pid = getpid()
  let l:random = localtime() + reltimestr(reltime())[-6:]
  return l:pid . '-' . l:random
endfunction

function! s:GetGitRoot(filepath) abort
  if empty(a:filepath)
    return ''
  endif
  let l:dir = fnamemodify(a:filepath, ':h')
  let l:git_dir = finddir('.git', l:dir . ';')
  if !empty(l:git_dir)
    return fnamemodify(l:git_dir, ':h')
  endif
  return ''
endfunction

" ============================================================================
" Setup and Configuration
" ============================================================================

function! code_awareness#vim_impl#setup(user_config) abort
  " Merge user config with defaults
  call extend(s:config, a:user_config, 'force')
  let s:state.initialized = v:true

  call s:Log('INFO', 'Kawa Code initialized (VimScript mode)')

  " Auto-enable if configured
  if s:config.enabled
    call code_awareness#vim_impl#enable()
  endif
endfunction

" ============================================================================
" Enable/Disable/Toggle
" ============================================================================

function! code_awareness#vim_impl#enable() abort
  if s:state.enabled
    return
  endif

  call s:Log('INFO', 'Enabling Kawa Code')

  " Initialize IPC connection
  call s:Connect(function('s:OnConnected'))
endfunction

function! s:OnConnected(err) abort
  if !empty(a:err)
    call s:Log('ERROR', 'Failed to connect: ' . a:err)
    return
  endif

  call s:Log('INFO', 'Connected to Kawa Code')
  let s:state.enabled = v:true

  " Set up autocommands
  call s:SetupAutocommands()

  " Initialize highlights
  call s:InitHighlights()

  " Immediately send active path for current buffer if it's a normal file
  if s:IsNormalBuffer(bufnr('%'))
    call s:SendActivePathRequest(bufnr('%'))
  endif
endfunction

function! code_awareness#vim_impl#disable() abort
  if !s:state.enabled
    return
  endif

  call s:Log('INFO', 'Disabling Kawa Code')

  " Clear highlights
  call s:ClearAllHighlights()

  " Disconnect IPC
  call s:Disconnect()

  " Remove autocommands
  call s:TeardownAutocommands()

  let s:state.enabled = v:false
endfunction

function! code_awareness#vim_impl#toggle() abort
  if s:state.enabled
    call code_awareness#vim_impl#disable()
  else
    call code_awareness#vim_impl#enable()
  endif
endfunction

" ============================================================================
" IPC / Connection Management
" ============================================================================

function! s:Connect(callback) abort
  " Generate temporary GUID
  let s:state.temp_guid = s:GenerateGUID()
  call s:Log('DEBUG', 'Generated temp GUID: ' . s:state.temp_guid)

  " Register with catalog
  call s:RegisterWithCatalog(s:state.temp_guid, a:callback)
endfunction

function! s:RegisterWithCatalog(temp_guid, callback) abort
  let l:catalog_path = s:GetSocketPath('catalog')
  call s:Log('DEBUG', 'Registering with catalog: ' . l:catalog_path)

  " Check if catalog exists (Unix only)
  if !has('win32') && empty(getftype(l:catalog_path))
    call a:callback('Catalog socket not found: ' . l:catalog_path)
    return
  endif

  " For now, just use the temp GUID as client GUID
  " In full implementation, we would communicate with catalog
  let s:state.client_guid = a:temp_guid
  call s:Log('INFO', 'Using client GUID: ' . s:state.client_guid)

  " Mark as connected (simplified - no actual socket connection yet)
  let s:state.connected = v:true
  call a:callback('')
endfunction

function! s:Disconnect() abort
  if s:state.connected
    " Close socket if we have one
    try
      call code_awareness#socket#close()
    catch
      " Ignore errors during disconnect
    endtry
    let s:state.connected = v:false
  endif
endfunction

" ============================================================================
" Autocommands
" ============================================================================

let s:augroup_name = 'CodeAwarenessVim'

function! s:SetupAutocommands() abort
  augroup CodeAwarenessVim
    autocmd!
    autocmd BufEnter * call s:OnBufEnter()
    autocmd BufWritePost * call s:OnBufWrite()
    autocmd VimLeavePre * call code_awareness#vim_impl#disable()
  augroup END
endfunction

function! s:TeardownAutocommands() abort
  augroup CodeAwarenessVim
    autocmd!
  augroup END
endfunction

function! s:OnBufEnter() abort
  if !s:IsNormalBuffer(bufnr('%'))
    return
  endif

  call s:Log('DEBUG', 'BufEnter: ' . expand('%:p'))
  call s:SendActivePathRequest(bufnr('%'))
endfunction

function! s:OnBufWrite() abort
  if !s:IsNormalBuffer(bufnr('%'))
    return
  endif

  call s:Log('DEBUG', 'BufWrite: ' . expand('%:p'))
  " TODO: Send file update message
endfunction

" ============================================================================
" IPC Message Sending
" ============================================================================

function! s:SendActivePathRequest(bufnr) abort
  let l:filepath = fnamemodify(bufname(a:bufnr), ':p')
  let l:git_root = s:GetGitRoot(l:filepath)

  if empty(l:git_root)
    call s:Log('DEBUG', 'Skipping active path - not in git repo: ' . l:filepath)
    return
  endif

  call s:Log('INFO', 'Sending active path request: ' . l:filepath)

  " TODO: Actually send IPC message to Kawa Code
  " Format: {"flow":"req","domain":"repo","action":"active-path","caw":"<client_guid>","data":{"path":"<filepath>"}}
endfunction

function! s:IsNormalBuffer(bufnr) abort
  if !bufexists(a:bufnr) || !bufloaded(a:bufnr)
    return v:false
  endif

  let l:buftype = getbufvar(a:bufnr, '&buftype')
  if !empty(l:buftype)
    return v:false
  endif

  let l:filepath = bufname(a:bufnr)
  if empty(l:filepath)
    return v:false
  endif

  return v:true
endfunction

" ============================================================================
" Highlighting
" ============================================================================

let s:namespace_id = 'code_awareness_hl'
let s:highlight_sign_group = 'code_awareness'
let s:highlights_by_buffer = {}

function! s:InitHighlights() abort
  " Define highlight groups
  if &background ==# 'dark'
    let l:color = s:config.highlight.colors.dark
  else
    let l:color = s:config.highlight.colors.light
  endif

  execute 'highlight default CodeAwarenessHighlight guibg=' . l:color

  " Define sign for highlighting
  call sign_define('CodeAwarenessHighlight', {
        \ 'linehl': 'CodeAwarenessHighlight',
        \ })
endfunction

function! s:SetHighlight(bufnr, line) abort
  " Store highlights by buffer
  if !has_key(s:highlights_by_buffer, a:bufnr)
    let s:highlights_by_buffer[a:bufnr] = []
  endif

  " Place sign at line
  let l:sign_id = 9000 + a:line
  call sign_place(l:sign_id, s:highlight_sign_group, 'CodeAwarenessHighlight', a:bufnr, {
        \ 'lnum': a:line,
        \ })

  call add(s:highlights_by_buffer[a:bufnr], l:sign_id)
endfunction

function! s:ClearHighlights(bufnr) abort
  call sign_unplace(s:highlight_sign_group, {'buffer': a:bufnr})

  if has_key(s:highlights_by_buffer, a:bufnr)
    unlet s:highlights_by_buffer[a:bufnr]
  endif
endfunction

function! s:ClearAllHighlights() abort
  call sign_unplace(s:highlight_sign_group)
  let s:highlights_by_buffer = {}
endfunction

" ============================================================================
" Commands
" ============================================================================

function! code_awareness#vim_impl#execute_command(...) abort
  if a:0 == 0
    call s:ShowStatus()
    return
  endif

  let l:cmd = a:1

  if l:cmd ==# 'enable'
    call code_awareness#vim_impl#enable()
  elseif l:cmd ==# 'disable'
    call code_awareness#vim_impl#disable()
  elseif l:cmd ==# 'toggle'
    call code_awareness#vim_impl#toggle()
  elseif l:cmd ==# 'status'
    call s:ShowStatus()
  else
    echohl ErrorMsg
    echom 'Unknown command: ' . l:cmd
    echohl None
  endif
endfunction

function! s:ShowStatus() abort
  echo 'Kawa Code Status:'
  echo '  Mode: VimScript'
  echo '  Initialized: ' . (s:state.initialized ? 'yes' : 'no')
  echo '  Enabled: ' . (s:state.enabled ? 'yes' : 'no')
  echo '  Connected: ' . (s:state.connected ? 'yes' : 'no')
  if !empty(s:state.client_guid)
    echo '  Client GUID: ' . s:state.client_guid
  endif
endfunction

" ============================================================================
" VimEnter hook
" ============================================================================

function! code_awareness#vim_impl#on_vim_enter() abort
  if !s:state.initialized
    " User didn't call setup(), use defaults
    call code_awareness#vim_impl#setup({})
  endif
endfunction
