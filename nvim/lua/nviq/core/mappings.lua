vim.keymap.set("t", "<ESC><ESC>", "<C-\\><C-N>", {
  desc = "Switch to normal mode in terminal"
})

vim.keymap.set("t", "<M-d>", "<C-\\><C-N><Cmd>bd!<CR>", {
  desc = "Close the terminal"
})

vim.keymap.set("n", "<M-g>", ":%s/", {
  desc = "Find and replace",
})

vim.keymap.set("v", "<M-g>", ":s/", {
  desc = "Find and replace",
})

vim.keymap.set("n", "<leader>bh", "<Cmd>noh<CR>", {
  desc = "Stop the search highlighting"
})

vim.keymap.set("n", "<leader>cs", "<Cmd>setlocal spell! spelllang=en_us<CR>", {
  desc = "Toggle spell check"
})

vim.keymap.set("v", "<M-c>", [["+y]], {
  desc = "Copy to system clipboard"
})

vim.keymap.set("v", "<M-x>", [["+x]], {
  desc = "Cut to system clipboard"
})

vim.keymap.set({ "n", "v" }, "<M-v>", [["+p]], {
  desc = "Paste from system clipboard"
})

vim.keymap.set("i", "<M-v>", "<C-R>=@+<CR>", {
  desc = "Paste from system clipboard"
})

vim.keymap.set("n", "<M-a>", "ggVG", {
  desc = "Select all lines in buffer"
})

vim.keymap.set("n", "<M-,>", function()
  local lib = require("nviq.util.lib")
  local exists, opt_file = lib.get_dotfile("nvimrc")
  local cfg_dir = vim.uv.fs_realpath(vim.fn.stdpath("config"))
  if exists and opt_file and cfg_dir then
    lib.edit_file(opt_file)
    vim.api.nvim_set_current_dir(cfg_dir)
  elseif opt_file then
    vim.cmd.new(opt_file)
    local schema_uri = vim.uri.from_fname(vim.fs.joinpath(cfg_dir, "schema.json"))
    vim.api.nvim_buf_set_lines(0, 0, 1, true, {
      "{",
      string.format([[  "$schema": "%s"]], schema_uri),
      "}",
    })
  else
    vim.notify("Configuration directory not found")
  end
end, { desc = "Open nvimrc" })

for dir, key in pairs { h = "left", j = "down", k = "up", l = "right" } do
  vim.keymap.set("n", "<M-" .. dir .. ">", function()
    require("nviq.util.k").feedkeys("<C-W>" .. dir, "nx")
  end, { desc = "Move cursor to window: " .. key })
end

vim.keymap.set("n", "<leader>bg", function()
  if vim.is_callable(_G.NVIQ.handlers.set_theme) then
    local theme = vim.o.background == "dark" and "light" or "dark"
    _G.NVIQ.handlers.set_theme(theme)
  end
end, { desc = "Toggle background theme" })

-- Buffer

vim.keymap.set("n", "<leader>bc", function()
  local dir = require("nviq.util.lib").buf_dir()
  if require("nviq.util.f").is_dir(dir) then
    vim.api.nvim_set_current_dir(dir)
    vim.cmd.pwd()
  end
end, { desc = "Change cwd to current buffer" })

vim.keymap.set("n", "<leader>bd", function()
  require("nviq.util.b").bdelete()
end, { desc = "Delete current buffer" })

vim.keymap.set("n", "<leader>bn", "<Cmd>bn<CR>", {
  desc = "Next buffer"
})

vim.keymap.set("n", "<leader>bp", "<Cmd>bp<CR>", {
  desc = "Previous buffer"
})

-- Open

vim.keymap.set("n", "<leader>oe", function()
  local lib = require("nviq.util.lib")
  vim.ui.open(lib.buf_dir())
end, { desc = "Open file manager" })

vim.keymap.set("n", "<leader>ou", function()
  local lib = require("nviq.util.lib")
  local path = lib.get_url_or_path()
  if not path then
    lib.warn("Path not found")
    return
  end
  vim.ui.open(path)
end, { desc = "Open URL or path under the cursor" })

-- Search

for key, val in pairs {
  Bing       = { "b", "https://www.bing.com/search?q=" },
  DuckDuckGo = { "d", "https://duckduckgo.com/?q=" },
  Google     = { "g", "https://www.google.com/search?q=" },
} do
  vim.keymap.set({ "n", "x" }, "<leader>h" .. val[1], function()
    local lib = require("nviq.util.lib")
    local txt
    local mode = lib.get_mode()
    if mode == lib.Mode.Normal then
      local word = _G.NVIQ.handlers.get_word()
      txt = vim.uri.encode(word)
    elseif mode == lib.Mode.Visual then
      txt = vim.uri.encode(lib.get_gv())
    else
      return
    end
    vim.ui.open(val[2] .. txt)
  end, { desc = "Search <cword>/selection with " .. key })
end

-- Preview

vim.keymap.set("n", "<leader>pt", function()
  if vim.is_callable(vim.b.nviq_handler_preview_toggle) then
    vim.b.nviq_handler_preview_toggle()
  else
    vim.notify("No preview available")
  end
end, { desc = "Toggle preview" })
