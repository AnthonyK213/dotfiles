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
---@field mode? "term"|"qflist"|"cmdline"
---@field prod? boolean|string[]

---@alias nviq.appl.run.Recipe table<string|1, nviq.appl.run.TaskSpec>

---@type table<string, nviq.appl.run.Recipe>
local _recipe_table = {
  c = {
    {
      cmd = { "clang", "gcc" },
      args = { "${file_name}", "-o", "${prod_name}/${prod_name}${prod_ext}" },
      prod = true,
    },
    msvc = {
      cmd = "cl",
      args = {
        "${file_name}",
        "/Fo${prod_name}\\${prod_name}",
        "/Fe${prod_name}\\${prod_name}",
        "/Fd${prod_name}\\compiler.pdb",
      },
      prod = true,
    }
  },
  cpp = {
    {
      cmd = { "clang++", "g++" },
      args = { "${file_name}", "-o", "${prod_name}/${prod_name}${prod_ext}" },
      prod = true,
    },
    msvc = {
      cmd = "cl",
      args = {
        "/EHsc",
        "${file_name}",
        "/Fo${prod_name}\\${prod_name}",
        "/Fe${prod_name}\\${prod_name}",
        "/Fd${prod_name}\\compiler.pdb",
      },
      prod = true,
    }
  },
  cs = {
    { cmd = "dotnet", args = { "run" } },
    clean = { cmd = "dotnet", args = { "clean" } },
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

---
---@param recipe nviq.appl.run.Recipe
---@param option? string
---@return nviq.appl.run.TaskSpec?
function M.recipe_get_task(recipe, option)
  local opt = option or 1
  return recipe[opt]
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
  local win = vim.api.nvim_open_win(0, true, {
    split  = "below",
    win    = 0,
    height = lib.clamp(math.floor(height * 0.382), 1, 15),
  })

  if win == 0 then
    lib.warn("Failed to create a new window")
    return
  end

  local ok, term = pcall(autil.terminal.start, cmd, options)
  if not ok then
    lib.warn(tostring(term))
    return
  end
  return term
end

---
---@param title string
---@param chunk string?
---@return boolean
local function open_qf_list(title, chunk)
  local lines = vim.split(chunk or "", "\n", { trimempty = true })
  vim.fn.setqflist({}, " ", {
    title = title,
    lines = lines,
    efm = vim.o.errorformat,
  })
  if #vim.fn.getqflist() > 0 then
    vim.cmd.copen()
    return true
  end
  return false
end

local function close_qf_list()
  vim.fn.setqflist({}, "r")
  vim.cmd.cclose()
end

---
---@param task nviq.appl.run.TaskSpec
---@param args nviq.appl.run.Args
function M.task_run(task, args)
  local cmd = extract_cmd(task.cmd)

  local cmd_args = {}
  for index, value in ipairs(task.args) do
    local cmd_arg = extract_cmd_arg(value, args)
    if not cmd_arg then
      lib.warn(string.format("Unknown argument: %s", value))
      return
    end
    cmd_args[index] = cmd_arg
  end

  if task.prod == true then
    if vim.fn.executable(cmd) == 0 then
      lib.warn("No available compiler toolchain found")
      return
    end

    if not args.prod_name then return end

    local prod_dir = vim.fs.joinpath(args.file_dir, args.prod_name)
    if futil.is_dir(prod_dir) then
      lib.warn("Directory " .. prod_dir .. " already exists")
      return
    end
    vim.fs.mkdir(prod_dir)

    autil.task.start("run.build", function()
      local result = autil.process.run(vim.list_extend({ cmd }, cmd_args), {
        cwd = args.file_dir,
        text = true,
      })
      local prod_path = vim.fs.joinpath(prod_dir, args.prod_name)

      if result.code == 0 then
        close_qf_list()
        local run
        if lib.has_win() then
          -- Handle negative return value on Windows.
          local cmd_wrap = string.format(
            [[".\\%s\\%s.exe & call echo [Process exited !ERRORLEVEL!] & exit /b 0"]],
            args.prod_name, args.prod_name
          )
          run = term_new({ "cmd", "/V:ON", "/c", cmd_wrap }, { cwd = args.file_dir })
        else
          run = term_new({ prod_path }, { cwd = args.file_dir })
        end
        if run then
          run:wait()
          return
        end
      else
        if not open_qf_list(cmd, result.stderr) then
          lib.warn("Build failed")
        end
      end
    end):on_complete(function()
      if futil.is_dir(prod_dir) then
        vim.fs.rm(prod_dir, { recursive = true })
      end
    end)

    return
  elseif type(task.prod) == "table" then
    if vim.fn.executable(cmd) == 0 then
      lib.warn("No available compiler toolchain found")
      return
    end

    autil.task.start("run.build", function()
      local result = autil.process.run(vim.list_extend({ cmd }, cmd_args), {
        cwd = args.file_dir,
        text = true,
      })
      if result.code == 0 then
        close_qf_list()
        local run = term_new(task.prod --[[@as string[] ]], { cwd = args.file_dir })
        if run then
          run:wait()
          return
        end
      else
        if not open_qf_list(cmd, result.stderr) then
          lib.warn("Build failed")
        end
      end
    end)

    return
  end

  table.insert(cmd_args, 1, cmd)
  if task.mode == "qflist" then
    vim.system(cmd_args, { text = true }, vim.schedule_wrap(function(obj)
      if obj.code ~= 0 then
        if not open_qf_list(cmd, obj.stderr) then
          lib.warn("Build failed")
        end
      else
        close_qf_list()
        vim.notify(table.concat(cmd_args, " ") .. " : no errors")
      end
    end))
  elseif task.mode == "cmdline" then
    vim.cmd(table.concat(cmd_args, " "))
  else
    term_new(cmd_args, { cwd = args.file_dir })
  end
end

return M
