" Options

filetype on
filetype indent on
filetype plugin on
syntax on

set ruler number cursorline hidden
set cmdheight=1
set scrolloff=8
set laststatus=2
set colorcolumn=80
set shortmess+=c
set noshowmode showcmd
set list listchars=tab:>-,trail:·
set background=dark
set encoding=utf-8
set fileencodings=utf-8,chinese,ucs-bom,latin-1,shift-jis,gb18030,gbk,gb2312,cp936
set fileformats=unix,dos,mac
set formatoptions+=mB
set autoindent nosmartindent
set tabstop=2 shiftwidth=2 softtabstop=2
set wrap linebreak showbreak=^
set expandtab smarttab
set backspace=2
set splitbelow splitright
set noerrorbells novisualbell
set winaltkeys=no
set history=500
set notimeout
set hlsearch incsearch
set ignorecase smartcase
set nobackup writebackup
set noswapfile noundofile
set autoread autowrite
set confirm
set nomodeline
set nostartofline

set mouse=nvic

if exists("+signcolumn")
  set signcolumn=yes
endif
if exists("+modelineexpr")
  set nomodelineexpr
endif
if exists("+termguicolors")
  set termguicolors
endif

" Keymaps

let g:mapleader = " "

nn <silent> <M-,> :<C-U>execute "edit " . fnameescape($MYVIMRC)<CR>

cno <C-A> <C-B>
cno <C-B> <LEFT>
cno <C-F> <RIGHT>
cno <M-b> <C-LEFT>
cno <M-f> <C-RIGHT>
cno <M-BS> <C-W>
ino <M-BS> <C-W>
ino <M-b> <C-\><C-O>b
ino <M-f> <C-\><C-O>e<Right>
ino <M-d> <C-\><C-O>dw
ino <C-A> <C-\><C-O>g0
ino <C-E> <C-\><C-O>g$
ino <C-K> <C-\><C-O>D
ino <expr><silent> <C-B> col(".") == 1 ? '<C-\><C-O>-<C-\><C-O>$' : '<C-G>U<Left>'
ino <expr><silent> <C-F> col(".") >= col("$") ? '<C-\><C-O>+<C-\><C-O>0' : '<C-G>U<Right>'
ino <silent> <C-N> <C-\><C-O>gj
ino <silent> <C-P> <C-\><C-O>gk
ino <M-x> <C-\><C-O>:
nn <M-x> :
nn <silent> <M-p> :<C-U>m.-2<CR>
nn <silent> <M-n> :<C-U>m.+1<CR>
xn <silent> <M-p> :<C-U>exe "'<,'>move" max([line("'<") - 2, 0])<CR>gv
xn <silent> <M-n> :<C-U>exe "'<,'>move" min([line("'>") + 1, line("$")])<CR>gv

nn <M-a> ggVG
nn <M-g> :%s/
xn <M-g> :s/

vn <M-c> "+y
vn <M-x> "+x
nn <M-v> "+p
vn <M-v> "+p
ino <M-v> <C-R>=@+<CR>

nn <M-h> <C-W>h
nn <M-j> <C-W>j
nn <M-k> <C-W>k
nn <M-l> <C-W>l

nn <silent> <leader>bc :<C-U>cd %:p:h<CR>
nn <leader>bd :<C-U>bd<CR>
nn <leader>bn :<C-U>bn<CR>
nn <leader>bp :<C-U>bp<CR>
nn <leader>bh :<C-U>noh<CR>

nn <silent> <leader>bg :<C-U>let &bg = &bg ==# "dark" ? "light" : "dark"<CR>

nn <silent> <leader>cs :<C-U>setlocal spell! spelllang=en_us<CR>

if exists("+packpath") && !empty(globpath(&packpath, "pack/*/opt/comment", 1, 1))
  packadd comment
  nmap <leader>kc gcc
  xmap <leader>kc gc
endif
nn <leader>ku <Nop>
xn <leader>ku <Nop>

" netrw

let g:netrw_altv = 1
let g:netrw_banner = 0
let g:netrw_winsize = 20
let g:netrw_liststyle = 0
let g:netrw_browse_split = 0
let g:netrw_clipboard = 0
let g:netrw_fastbrowse = 0
let g:netrw_timefmt = "%Y-%m-%d %H:%M"
let g:netrw_sort_by = "name"

nn <silent> <leader>op :<C-U>Explore<CR>

augroup VimrcNetrw
  au!
  au FileType netrw setlocal nobuflisted bufhidden=wipe
  au FileType netrw nn <buffer> <leader>op :<C-U>Rexplore<CR>
augroup END

" Search

function! s:Grep() abort
  let query = input("Grep: ")
  if empty(query)
    return
  endif

  if executable("rg")
    let cmd = "rg --vimgrep --hidden -g " . shellescape("!.git/*") . " -i -f - -- ."
    silent cgetexpr system(cmd, query . "\n")
  else
    " Escape slashes preceded by zero or an even number of backslashes.
    let pattern = substitute(query, '\\\@<!\%(\\\\\)*\zs/', '\\/', "g")
    try
      execute "silent vimgrep /\\v" . pattern . "/j **/*"
    catch /^Vim\%((\a\+)\)\=:E480:/
      cwindow
      echomsg "Nothing found"
      return
    endtry
  endif

  cwindow
  if empty(getqflist())
    echomsg "Nothing found"
  endif
endfunction

nn <leader>fb :buffer<space>
nn <leader>ff :edit<space>**/
nn <silent> <leader>fg :<C-U>call <SID>Grep()<CR>
