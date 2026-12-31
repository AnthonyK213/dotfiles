local lib = require("nviq.util.lib")
local autil = require("nviq.util.a")
local futil = require("nviq.util.f")

local M = {}

---@class nviq.appl.compile.Spec
---@field cmd string
---@field root string
---@field efm string Error format captured from the original buffer.

---@class nviq.appl.compile.Session
---@field qfid integer
---@field job? nviq.util.a.Job
---@field cancelled boolean

---@type nviq.appl.compile.Spec?
local _last

---@type nviq.appl.compile.Session?
local _active

-- Wait for a cancelled job to exit before reusing its build directory.
local _compile_lock = vim.async.semaphore(1)

---@param root string
---@return boolean
local function validate_root(root)
  if not futil.is_dir(root) then
    lib.warn("Not a directory: " .. root)
    return false
  end
  return true
end

---Reserve each partial line's position so the streams can arrive interleaved.
---@param lines string[]
---@return fun(job_id: integer, data: string[], stream: string)
local function output_collector(lines)
  local pending = {}
  return function(_, data, stream)
    for i, part in ipairs(data) do
      if i == #data and part == "" then
        return
      end
      local idx = pending[stream] or #lines + 1
      local line = (lines[idx] or "") .. part
      if i < #data then
        lines[idx] = line:gsub("\r$", "")
        pending[stream] = nil
      else
        lines[idx] = line
        pending[stream] = idx
      end
    end
  end
end

---@param session nviq.appl.compile.Session
---@param spec nviq.appl.compile.Spec
---@param lines string[]
---@param ok boolean
---@param code any Exit code or job error.
local function update_qflist(session, spec, lines, ok, code)
  -- The user may have cleared the quickfix history while the job ran.
  local id = session.qfid
  if vim.fn.getqflist({ id = id }).id ~= id then
    return
  end

  -- Neovim keeps the synthetic %D line even with the '-' flag.
  local items = vim.fn.getqflist({ lines = lines, efm = spec.efm }).items or {}
  table.remove(items, 1)

  local status
  if session.cancelled then
    status = "Cancelled"
  elseif ok then
    status = code == 0 and "Finished" or ("Failed: %d"):format(code)
  else
    status = "Failed"
    table.insert(items, { text = tostring(code), valid = 0 })
  end
  local title = ("[%s] %s"):format(status, spec.cmd)
  vim.fn.setqflist({}, "r", { id = id, title = title, items = items })
end

---@param session nviq.appl.compile.Session
local function cancel(session)
  session.cancelled = true
  if session.job then
    session.job:stop()
  end
end

---@async
---@param spec nviq.appl.compile.Spec
local function compile(spec)
  vim.fn.setqflist({}, " ", { title = "[Running] " .. spec.cmd, items = {} })
  ---@type nviq.appl.compile.Session
  local session = { qfid = vim.fn.getqflist({ id = 0 }).id, cancelled = false }
  if _active then
    cancel(_active)
  end
  _active = session

  local lines = { ("Entering directory '%s'"):format(spec.root) }

  ---@async
  local function run()
    -- The session may have been cancelled while waiting for the lock.
    if session.cancelled then
      return
    end
    local collect = output_collector(lines)
    session.job = autil.job.start(spec.cmd, {
      cwd = spec.root,
      stdin = "null",
      on_stdout = collect,
      on_stderr = collect,
    })
    return session.job:wait().code
  end

  local ok, code = pcall(_compile_lock.with, _compile_lock, run)
  local current = _active == session
  if current then
    _active = nil
  end
  update_qflist(session, spec, lines, ok, code)
  if current and vim.fn.getqflist({ id = 0 }).id == session.qfid then
    vim.cmd.copen()
  end
end

function M.stop()
  if _active then
    cancel(_active)
  else
    vim.notify("No compilation is running")
  end
end

function M.restart()
  if not _last then
    lib.warn("No previous compilation to restart")
  elseif validate_root(_last.root) then
    autil.task.start(compile, _last)
  end
end

function M.compile()
  local efm = "%DEntering directory '%f'," .. vim.o.errorformat
  local cwd = _last and futil.is_dir(_last.root) and _last.root or lib.buf_dir()
  if not futil.is_dir(cwd) then
    cwd = vim.fn.getcwd()
  end
  autil.task.start(function()
    local root = autil.ui.input {
      prompt = "Select root: ",
      default = cwd,
      completion = "dir",
    }
    if not root then
      return
    end
    if vim.trim(root) == "" then
      lib.warn("Select a compilation directory")
      return
    end
    root = vim.fs.abspath(root)
    if not validate_root(root) then
      return
    end
    local cmd = autil.ui.input {
      prompt = "Compile command: ",
      default = _last and _last.cmd,
      completion = "shellcmdline",
    }
    if not cmd or vim.trim(cmd) == "" then
      return
    end

    _last = { cmd = cmd, root = root, efm = efm }
    compile(_last)
  end)
end

return M
