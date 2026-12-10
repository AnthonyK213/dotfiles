local lib = require("nviq.util.lib")
local lsp = require("nviq.appl.lsp")
local kutil = require("nviq.util.k")
local autil = require("nviq.util.a")

-- Vim options

vim.o.mouse = "nvic"

-- dir

vim.keymap.set("n", "<leader>op", function()
  if vim.bo.filetype == "directory" then
    pcall(vim.cmd.bdelete)
  else
    pcall(vim.cmd.edit, ".")
  end
end)

vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("nviq.appl.offline.dir", { clear = true }),
  pattern = "directory",
  callback = function(tbl)
    vim.bo[tbl.buf].buflisted = false
    vim.bo[tbl.buf].bufhidden = "wipe"
  end
})

-- LSP
-- From [nvim-lspconfig](https://github.com/neovim/nvim-lspconfig)

vim.lsp.config("clangd", {
  cmd = { "clangd" },
  filetypes = { "c", "cpp", "objc", "objcpp", "cuda" },
  root_markers = {
    ".clangd",
    ".clang-tidy",
    ".clang-format",
    "compile_commands.json",
    "compile_flags.txt",
    "configure.ac", -- AutoTools
    ".git",
  },
  get_language_id = function(_, ftype)
    local t = {
      objc   = "objective-c",
      objcpp = "objective-cpp",
      cuda   = "cuda-cpp"
    }
    return t[ftype] or ftype
  end,
  capabilities = {
    textDocument = {
      completion = {
        editsNearCursor = true,
      },
    },
    offsetEncoding = { "utf-8", "utf-16" },
  },
})

vim.lsp.config("lua_ls", {
  cmd = { "lua-language-server" },
  filetypes = { "lua" },
  root_markers = { {
    ".emmyrc.json",
    ".luarc.json",
    ".luarc.jsonc",
  }, {
    ".luacheckrc",
    ".stylua.toml",
    "stylua.toml",
    "selene.toml",
    "selene.yml",
  }, {
    ".git",
  } },
  settings = {
    Lua = {
      codeLens = { enable = true },
      hint = { enable = true, semicolon = "Disable" },
    },
  },
})

vim.lsp.config("rust_analyzer", {
  cmd = { "rust-analyzer" },
  filetypes = { "rust" },
  root_markers = {
    "Cargo.toml",
    ".git",
  },
  capabilities = {
    experimental = {
      serverStatusNotification = true,
    },
  },
})

vim.lsp.config("jsonls", {
  cmd = function(dispatchers, config)
    local cmd = "vscode-json-language-server"
    if (config or {}).root_dir then
      local local_cmd = vim.fs.joinpath(config.root_dir, "node_modules/.bin", cmd)
      if vim.fn.executable(local_cmd) == 1 then
        cmd = local_cmd
      end
    end
    return vim.lsp.rpc.start({ cmd, "--stdio" }, dispatchers)
  end,
  filetypes = { "json", "jsonc" },
  init_options = {
    provideFormatter = true,
  },
  root_markers = { ".git" },
})

lsp.setup()

-- Treesitter

require("nviq.appl.treesitter").setup()

-- Completion

vim.o.completeopt = "fuzzy,menu,menuone,noinsert,popup"

lsp.register_client_on_attach(function(client, bufnr)
  if client:supports_method("textDocument/completion", bufnr) then
    vim.lsp.completion.enable(true, client.id, bufnr, { autotrigger = true })
  end
end)

require("nviq.appl.snippet").setup()

kutil.new_keymap("i", "<CR>", function(fallback)
  if vim.fn.pumvisible() ~= 0 then
    kutil.feedkeys("<C-Y>", "in")
  else
    fallback()
  end
end)

kutil.new_keymap("i", "<Tab>", function(fallback)
  if vim.fn.pumvisible() ~= 0 then
    kutil.feedkeys("<C-N>", "in")
    return
  end

  if vim.snippet.active { direction = 1 } then
    vim.snippet.jump(1)
    return
  end

  local clients = vim.lsp.get_clients { bufnr = 0 }
  local context = lib.get_half_line(-1)

  if #clients == 0 then
    if vim.regex("\\v[A-Za-z_\\u4e00-\\u9fa5]$"):match_str(context.b) then
      if vim.bo.omnifunc ~= "" then
        kutil.feedkeys("<C-X><C-O>", "in")
      else
        kutil.feedkeys("<C-X><C-I>", "in")
      end
      return
    end
  else
    if context.b:match("[%w._:]$") then
      vim.lsp.completion.get()
      return
    end
  end

  fallback()
end)

kutil.new_keymap("i", "<S-Tab>", function(fallback)
  if vim.fn.pumvisible() ~= 0 then
    kutil.feedkeys("<C-P>", "in")
  elseif vim.snippet.active { direction = -1 } then
    vim.snippet.jump(-1)
  else
    fallback()
  end
end)

-- Git

require("nviq.appl.diff").setup()

vim.keymap.set("n", "<leader>gj", function()
  require("nviq.appl.diff").jump(1)
end)

vim.keymap.set("n", "<leader>gk", function()
  require("nviq.appl.diff").jump(-1)
end)

vim.keymap.set("n", "<leader>gn", function()
  require("nviq.appl.git").status()
end)

vim.keymap.set("n", "<leader>gb", function()
  require("nviq.appl.git").blame_line()
end)

vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("nviq.appl.offline.git", { clear = true }),
  pattern = "nviq-git",
  callback = function(tbl)
    local opt = { buf = tbl.buf, silent = true }
    vim.keymap.set("n", "gq", "<Cmd>close<CR>", opt)
    vim.keymap.set("n", "+", function()
      autil.task.start(function()
        local root = vim.b[tbl.buf].nviq_git_root
        local git = require("nviq.appl.git")
        local task = git.add()
        if task then
          local code = vim.async.await(task)
          if code == 0 then
            git.status(root)
          end
        end
      end)
    end, opt)
    vim.keymap.set("n", "-", function()
      autil.task.start(function()
        local root = vim.b[tbl.buf].nviq_git_root
        local git = require("nviq.appl.git")
        local task = git.reset()
        if task then
          local code = vim.async.await(task)
          if code == 0 then
            git.status(root)
          end
        end
      end)
    end, opt)
    vim.keymap.set("n", "X", function()
      autil.task.start(function()
        local root = vim.b[tbl.buf].nviq_git_root
        ---@type nviq.appl.git.ChangeEntry[]
        local entries = vim.b[tbl.buf].nviq_git_entries
        if not root or not entries then return end
        local lnum = vim.api.nvim_win_get_cursor(0)[1]
        local entry = entries[lnum]
        if not entry or entry == vim.NIL then return end
        local git = require("nviq.appl.git")
        local task = git.discard(root, entry, true)
        if task then
          local code = vim.async.await(task)
          if code == 0 then
            git.status(root)
          end
        end
      end)
    end, opt)
    vim.keymap.set("n", "cc", function()
      autil.task.start(function()
        local root = vim.b[tbl.buf].nviq_git_root
        local git = require("nviq.appl.git")
        local task = git.commit()
        if task then
          local code = vim.async.await(task)
          if code == 0 then
            git.status(root)
          end
        end
      end)
    end, opt)
    vim.keymap.set("n", "<leader>gp", function()
      autil.task.start(function()
        local root = vim.b[tbl.buf].nviq_git_root
        local git = require("nviq.appl.git")
        local job = git.pull()
        if job then
          vim.notify("Pulling...")
          local result = job:wait()
          if result.code == 0 then
            git.status(root)
          end
        end
      end)
    end, opt)
    vim.keymap.set("n", "<leader>gP", function()
      autil.task.start(function()
        local root = vim.b[tbl.buf].nviq_git_root
        local git = require("nviq.appl.git")
        local job = git.push()
        if job then
          vim.notify("Pushing...")
          local result = job:wait()
          if result.code == 0 then
            git.status(root)
          end
        end
      end)
    end, opt)
  end
})

-- Select UI

---
local function close_current_window()
  if vim.api.nvim_win_is_valid(0) then
    vim.api.nvim_win_close(0, true)
  end
end

---
---@generic T
---@param items T[]
---@param opts {prompt?:string,format_item?:(fun(item:T):string),kind?:string}
---@param on_choice fun(item: T?, idx: integer?)
local function ui_select(items, opts, on_choice)
  if #items == 0 then
    on_choice(nil, nil)
    return
  end

  local bufnr = vim.api.nvim_create_buf(false, true)
  local format_item = opts.format_item or tostring
  local lines = {}
  for _, item in ipairs(items) do
    local line = format_item(item);
    table.insert(lines, line)
  end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].modifiable = false

  local width = math.min(math.floor(vim.o.columns * 0.6), 80)
  local height = math.min(math.floor(vim.o.lines * 0.6), 12)
  local win = vim.api.nvim_open_win(bufnr, true, {
    relative = "editor",
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2),
    style = "minimal",
    title = opts.prompt or "Select one of:",
  })
  vim.wo[win].winfixbuf = true
  vim.wo[win].cursorline = true

  local selected = false

  vim.keymap.set("n", "<CR>", function()
    selected = true
    local idx = vim.api.nvim_win_get_cursor(0)[1]
    close_current_window()
    on_choice(items[idx], idx)
  end, { buf = bufnr })

  vim.keymap.set("n", "q", close_current_window, { buf = bufnr })
  vim.keymap.set("n", "<Esc>", close_current_window, { buf = bufnr })

  vim.api.nvim_create_autocmd("WinClosed", {
    buf = bufnr,
    callback = function()
      vim.api.nvim_buf_delete(bufnr, {})
      if not selected then
        on_choice(nil, nil)
      end
    end
  })
end

vim.ui.select = ui_select

-- Find symbols

---Returns a new list filtered by symbol kind.
---@param items table[]
---@return table[]
local function get_filtered_symbols(items)
  return vim.iter(items):filter(function(item)
    return vim.list_contains(lsp.filter_symbols_kind(), item.kind)
  end):totable()
end

---Shows a filtered location list of document symbols.
---@param options vim.fn.setqflist.what
local function show_filtered_symbols_in_loclist(options)
  options.items = get_filtered_symbols(options.items)
  vim.fn.setloclist(0, {}, " ", options)
  vim.cmd.lopen()
end

---Shows a filtered quickfix list of document symbols.
---@param options vim.fn.setqflist.what
local function show_filtered_symbols_in_qflist(options)
  options.items = get_filtered_symbols(options.items)
  vim.fn.setqflist({}, " ", options)
  vim.cmd.copen()
end

---Finds symbol (fuzzy) with the input query.
---@param options vim.fn.setqflist.what
local function find_in_filtered_symbols(options)
  local winid = vim.api.nvim_get_current_win()

  autil.task.start("offline.find_document_symbols", function()
    local query = autil.ui.input { prompt = "Find symbols: " }
    if not query then return end

    local new_items = get_filtered_symbols(options.items)
    new_items = vim.fn.matchfuzzy(new_items, query, { key = "text" })
    if #new_items == 0 then
      vim.notify("Nothing found")
      return
    end

    options.items = new_items
    vim.fn.setloclist(winid, {}, " ", options --[[@as vim.fn.setqflist.what]])
    vim.cmd.lopen()
  end)
end

---Show document symbols.
local function show_document_symbols()
  vim.lsp.buf.document_symbol { on_list = show_filtered_symbols_in_loclist }
end

---Find document symbols.
local function find_document_symbols()
  vim.lsp.buf.document_symbol { on_list = find_in_filtered_symbols }
end

---Find workspace symbols.
local function find_workspace_symbols()
  autil.task.start("offline.find_workspace_symbols", function()
    local query = autil.ui.input { prompt = "Find workspace symbols: " }
    if query then
      vim.lsp.buf.workspace_symbol(query, {
        on_list = show_filtered_symbols_in_qflist
      })
    end
  end)
end

lsp.register_client_on_attach(function(_, bufnr)
  vim.keymap.set("n", "<leader>mv", show_document_symbols, {
    buf = bufnr,
    desc = "Show document symbols"
  })

  vim.keymap.set("n", "<leader>fa", find_document_symbols, {
    buf = bufnr,
    desc = "Find workspace symbols"
  })

  vim.keymap.set("n", "<leader>fs", find_workspace_symbols, {
    buf = bufnr,
    desc = "Find workspace symbols"
  })
end)

-- Pick buffers

vim.keymap.set("n", "<leader>fb", ":buffer<space>", { desc = "Pick buffers" })

-- Find files

---Finds files in dir recursively.
---@param dir string
---@return string[] files File paths (relative).
local function ls_files_default(dir)
  local files = {}
  for name, type_ in vim.fs.dir(dir, { depth = 37 }) do
    if type_ == "file" then
      table.insert(files, name)
    end
  end
  return files
end

---Finds files in dir that managed by git.
---@async
---@param dir string
---@return string[]? files File paths (relative).
local function ls_files_git(dir)
  if not lib.has_exe("git", false) then
    return
  end

  local result = autil.process.run({
    "git", "ls-files", "--cached", "--others", "--exclude-standard",
  }, {
    cwd = dir,
    text = true,
  })
  if result.code ~= 0 then return end

  return vim.split(result.stdout or "", "\n", {
    plain = true,
    trimempty = true,
  })
end

---Find files in dir.
---@async
---@param dir string
---@return string[]
local function ls_files(dir)
  return ls_files_git(dir) or ls_files_default(dir)
end

vim.keymap.set("n", "<leader>ff", function()
  autil.task.start("offline.find_files", function()
    local query = autil.ui.input { prompt = "Find files: " }
    if not query then return end

    local cwd = vim.fn.getcwd()

    local files = ls_files(cwd)
    files = vim.fn.matchfuzzy(files, query, { limit = 20 })
    if #files == 0 then
      vim.notify("Nothing found")
      return
    end

    --- Prefer vim.ui.select instead of qflist, since the qflist always jumps to
    --- the beginning of the file even though it has been openned in a buffer.

    -- Avoid filling the window since there is no select-ui...
    -- local n_take = math.max(math.floor(vim.o.lines * 0.38) - 2, 1)
    -- if #files > n_take then
    --   files = vim.iter(files):take(n_take):totable()
    -- end

    ---@type string?
    local file = autil.ui.select(files, { prompt = "Pick file: " })
    if not file then return end

    lib.edit_file(vim.fs.joinpath(cwd, file))
  end)
end, { desc = "Find files" })

-- Grep

---Grep via vimgrep.
---@param query string vim regex (very magic).
---@param dir string
---@return boolean ok
---@return any err
local function grep_default(query, dir)
  local files = ls_files(dir)
  if #files == 0 then
    return false, "Nothing found"
  end

  local query_escaped = string.format([[/\v%s/j]], vim.fn.escape(query, "/"))
  local files_escaped = vim.iter(files):map(function(file)
    return vim.fn.escape(file, [[\ ]])
  end):join(" ")

  local ok, err = pcall(vim.cmd --[[@as function]], {
    cmd  = "vimgrep",
    args = { query_escaped, files_escaped },
    bang = true,
    mods = { silent = true }
  })

  return ok, err
end

---Grep via ripgrep.
---@param query string
---@param dir string
---@return boolean ok
---@return any err
local function grep_rg(query, dir)
  local query_escaped = vim.fn.escape(query, [[\"]])
  local dir_escaped = vim.fn.escape(dir, [[\"]])
  local expr = string.format(
    [[system(["rg","--vimgrep","--hidden","-g","!.git/*","-i","-e","%s","%s"])]],
    query_escaped, dir_escaped)

  local ok, err = pcall(vim.cmd --[[@as function]], {
    cmd  = "cgetexpr",
    args = { expr },
    mods = { silent = true }
  })

  return ok, err
end

vim.keymap.set("n", "<leader>fg", function()
  autil.task.start("offline.grep", function()
    local query = autil.ui.input { prompt = "Grep: " }
    if not query then return end

    local cwd = vim.fn.getcwd()

    local ok, err
    if lib.has_exe("rg") then
      ok, err = grep_rg(query, cwd)
    else
      ok, err = grep_default(query, cwd)
    end

    if ok then
      vim.cmd.copen()
    else
      vim.notify(err, vim.log.levels.ERROR)
    end
  end)
end, { desc = "Grep" })

-- Wiki

vim.keymap.set("n", "<leader>ww", function()
  local wiki_dir = _G.NVIQ.settings.path.vimwiki
  if not wiki_dir then return end
  local index_path = vim.fs.joinpath(wiki_dir, "index.md")
  lib.edit_file(index_path, { chdir = true, silent = true })
end, { desc = "Open wiki index" })
