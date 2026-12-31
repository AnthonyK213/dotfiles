local lib = require("nviq.util.lib")
local futil = require("nviq.util.f")
local autil = require("nviq.util.a")

local M = {}

---@class nviq.appl.run.Args
---@field file_type string
---@field file_dir string
---@field file_name string
---@field prod_name? string

---@class nviq.appl.run.TaskSpec
---@field cmd string|string[]
---@field args string[]
---@field mode? "term"|"cmdline"|"qflist"
---@field prod? "temp"|string[] What to run after a successful qflist task. Omit to only notify.

---@alias nviq.appl.run.Recipe table<string|1, nviq.appl.run.TaskSpec>

---@type table<string, nviq.appl.run.Recipe>
local _recipe_table = {
  c = {
    {
      cmd = { "clang", "gcc" },
      args = { "${file_name}", "-o", "${prod_name}/${prod_name}${prod_ext}" },
      mode = "qflist",
      prod = "temp",
    },
    msvc = {
      cmd = "cl",
      args = {
        "/nologo",
        "${file_name}",
        "/Fo${prod_name}\\${prod_name}",
        "/Fe${prod_name}\\${prod_name}",
        "/Fd${prod_name}\\compiler.pdb",
      },
      mode = "qflist",
      prod = "temp",
    }
  },
  cpp = {
    {
      cmd = { "clang++", "g++" },
      args = { "${file_name}", "-o", "${prod_name}/${prod_name}${prod_ext}" },
      mode = "qflist",
      prod = "temp",
    },
    msvc = {
      cmd = "cl",
      args = {
        "/nologo",
        "/EHsc",
        "${file_name}",
        "/Fo${prod_name}\\${prod_name}",
        "/Fe${prod_name}\\${prod_name}",
        "/Fd${prod_name}\\compiler.pdb",
      },
      mode = "qflist",
      prod = "temp",
    }
  },
  cs = {
    {
      cmd = "dotnet",
      args = { "build", "--nologo" },
      mode = "qflist",
      prod = { "dotnet", "run", "--no-build" },
    },
    test = { cmd = "dotnet", args = { "test" } },
  },
  fennel = {
    { cmd = "fennel", args = { "${file_name}" } },
    luajit = { cmd = "fennel", args = { "--use-bit-lib", "${file_name}" } }
  },
  lisp = {
    {
      cmd = "sbcl",
      args = { "--noinform", "--load", "${file_name}", "--eval", "(exit)" }
    }
  },
  lua = {
    { cmd = { "lua", "luajit" }, args = { "${file_name}" } },
    luajit = { cmd = "luajit", args = { "${file_name}" } },
    nvim = {
      cmd = "luafile",
      args = { "${file_name}" },
      mode = "cmdline"
    },
  },
  python = { { cmd = { "python3", "python" }, args = { "${file_name}" } } },
  ruby = { { cmd = "ruby", args = { "${file_name}" } } },
  rust = {
    {
      cmd = "cargo",
      args = { "build", "--color=never" },
      mode = "qflist",
      prod = { "cargo", "run" },
    },
    check = {
      cmd = "cargo",
      args = { "check", "--color=never" },
      mode = "qflist",
    },
    test = { cmd = "cargo", args = { "test" } },
  },
  vim = {
    {
      cmd = "source",
      args = { "${file_name}" },
      mode = "cmdline"
    }
  },
}

---
---@param filetype string
---@return nviq.appl.run.Recipe?
function M.get_recipe(filetype)
  return _recipe_table[filetype]
end

---
---@param recipe nviq.appl.run.Recipe
---@return string[]
function M.recipe_get_options(recipe)
  local options = {}
  for option, _ in pairs(recipe) do
    if type(option) == "string" then
      table.insert(options, option)
    end
  end
  return options
end

---Find an executable. If not found, return the first element in `cmd`.
---@param cmd string|string[]
---@return string
local function extract_cmd(cmd)
  if type(cmd) == "string" then
    return cmd
  end
  for _, exe in ipairs(cmd) do
    if vim.fn.executable(exe) == 1 then
      return exe
    end
  end
  return cmd[1]
end

---
---@param arg string
---@param arg_map nviq.appl.run.Args
---@return string?
local function extract_cmd_arg(arg, arg_map)
  local has_unknown_arg = false
  local cmd_arg = arg:gsub("%${([^{}]+)}", function(arg_name)
    local value = arg_map[arg_name]
    if type(value) == "string" then
      return value
    end
    if arg_name == "prod_name" then
      arg_map.prod_name = vim.fn.strftime("nviq_run_%Y%m%d%H%M%S")
      return arg_map.prod_name
    end
    if arg_name == "prod_ext" then
      return lib.has_win() and ".exe" or ""
    end
    has_unknown_arg = true
  end)
  if not has_unknown_arg then
    return cmd_arg
  end
end

---
---@param cmd string[]
---@param options? table
---@return nviq.util.a.Terminal?
local function term_new(cmd, options)
  if not lib.has_exe(cmd[1], true) then
    return
  end

  local height = vim.fn.winheight(0)
  vim.api.nvim_open_win(0, true, {
    split  = "below",
    win    = 0,
    height = lib.clamp(math.floor(height * 0.382), 1, 15),
  })

  local ok, term = pcall(autil.terminal.start, cmd, options)
  if not ok then
    lib.warn(tostring(term))
    return
  end
  return term
end

---@param title string
---@param result vim.SystemCompleted
---@param efm string
local function show_failure(title, result, efm)
  local lines = vim.split(result.stderr or "", "\n", { trimempty = true })
  vim.list_extend(lines, vim.split(result.stdout or "", "\n", { trimempty = true }))
  if #lines == 0 then
    lib.warn(string.format("%s failed (exit %d)", title, result.code))
    return
  end

  vim.fn.setqflist({}, " ", { title = title, lines = lines, efm = efm })
  vim.cmd.copen()
end

local function close_qf_list()
  vim.fn.setqflist({}, "r")
  vim.cmd.cclose()
end

---@param name string
---@param dir string
---@return string[]
local function temp_command(name, dir)
  if not lib.has_win() then return { vim.fs.joinpath(dir, name) } end
  -- Handle negative return values on Windows.
  local cmd = string.format(
    [[".\\%s\\%s.exe & call echo [Process exited !ERRORLEVEL!] & exit /b 0"]],
    name, name
  )
  return { "cmd", "/V:ON", "/c", cmd }
end

---@param cmd string[]
---@param args nviq.appl.run.Args
---@param prod? "temp"|string[]
local function run_qflist(cmd, args, prod)
  if not lib.has_exe(cmd[1], true) then return end

  local cwd, efm = args.file_dir, vim.o.errorformat
  local prod_dir
  ---@type string[]?
  local launch
  if type(prod) == "table" then
    launch = prod
  elseif prod == "temp" then
    if not args.prod_name then
      lib.warn("Missing temporary product name")
      return
    end
    prod_dir = vim.fs.joinpath(cwd, args.prod_name)
    if futil.is_dir(prod_dir) then
      lib.warn("Directory " .. prod_dir .. " already exists")
      return
    end
    vim.fs.mkdir(prod_dir)
    launch = temp_command(args.prod_name, prod_dir)
  end

  autil.task.start("run.qflist", function()
    local result = autil.process.run(cmd, { cwd = cwd, text = true })
    if result.code ~= 0 then
      show_failure(cmd[1], result, efm)
      return
    end

    close_qf_list()
    if launch then
      local term = term_new(launch, { cwd = cwd })
      if term then term:wait() end
    else
      vim.notify(table.concat(cmd, " ") .. " : no errors")
    end
  end):on_complete(function()
    if prod_dir and futil.is_dir(prod_dir) then
      vim.fs.rm(prod_dir, { recursive = true })
    end
  end)
end

---@param task nviq.appl.run.TaskSpec
---@param args nviq.appl.run.Args
function M.task_run(task, args)
  local cmd = { extract_cmd(task.cmd) }
  for _, value in ipairs(task.args) do
    local arg = extract_cmd_arg(value, args)
    if not arg then
      lib.warn(string.format("Unknown argument: %s", value))
      return
    end
    table.insert(cmd, arg)
  end

  if task.mode == "qflist" then
    run_qflist(cmd, args, task.prod)
  elseif task.mode == "cmdline" then
    vim.cmd(table.concat(cmd, " "))
  else
    term_new(cmd, { cwd = args.file_dir })
  end
end

return M
