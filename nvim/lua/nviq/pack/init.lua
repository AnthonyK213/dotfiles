-- No plugins when offline.
if _G.NVIQ.settings.general.offline then return end

-- Disable some built-in plugins.

vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1
vim.g.loaded_nvim_dir_plugin = 1

-- Setup packer.

local packer = require("nviq.appl.packer")

packer.begin { confirm = false }

require("nviq.pack.ui")
require("nviq.pack.treesitter")
require("nviq.pack.kits")
require("nviq.pack.lsp")
require("nviq.pack.comp")
require("nviq.pack.git")
require("nviq.pack.dap")
require("nviq.pack.dev")
require("nviq.pack.mark")

packer.end_()

-- Packer commands.

vim.api.nvim_create_user_command("PacksUpdate", "packupdate <args>", {
  nargs = "*",
  complete = function(_, cmdline, cursorpos)
    local args = cmdline:sub(1, cursorpos):match("PacksUpdate%s+(.*)$") or ""
    return vim.fn.getcompletion("packupdate " .. args, "cmdline")
  end,
  desc = "Update packages managed by vim.pack."
})

vim.api.nvim_create_user_command("PacksClean", "packdel ++all", {
  desc = "Clean inactive packages."
})

vim.api.nvim_create_user_command("PacksInfo", function(_)
  packer.info()
end, { desc = "Show information of installed packages." })
