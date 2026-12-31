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

---Follow the output only if the user was already at the bottom of this list.
---@param action "a"|"r"
---@param what vim.fn.setqflist.what
local function write_qflist(action, what)
  local qf = vim.fn.getqflist({ id = 0, winid = 0, size = 0 })
  -- Appending after the history was cleared would create a new list.
  if qf.id ~= what.id and vim.fn.getqflist({ id = what.id }).id ~= what.id then
    return
  end
  local visible = qf.id == what.id and qf.winid ~= 0
  local row = visible and vim.api.nvim_win_get_cursor(qf.winid)[1]

  vim.fn.setqflist({}, action, what)
  if row and row >= qf.size then
    vim.cmd.cbottom()
  elseif row and action == "r" then
    -- The final list no longer includes the synthetic directory line.
    local last = vim.api.nvim_buf_line_count(vim.api.nvim_win_get_buf(qf.winid))
    vim.api.nvim_win_set_cursor(qf.winid, { math.min(last, math.max(1, row - 1)), 0 })
  end
end

---Buffer partial lines independently and append completed lines in batches.
---@param session nviq.appl.compile.Session
---@param spec nviq.appl.compile.Spec
---@param lines string[]
---@return fun(job_id: integer, data: string[], stream: string)
local function output_collector(session, spec, lines)
  local pending = { stdout = "", stderr = "" }
  local flushed = 0
  local scheduled = false

  local function flush()
    scheduled = false
    if _active ~= session or session.cancelled then
      return
    end
    write_qflist("a", {
      id = session.qfid,
      lines = vim.list_slice(lines, flushed + 1),
      efm = spec.efm,
    })
    flushed = #lines
  end

  return function(_, data, stream)
    local line = pending[stream] .. data[1]
    for i = 2, #data do
      lines[#lines + 1] = line:gsub("\r$", "")
      line = data[i]
    end
    -- At EOF the last line may have no terminating newline.
    if #data == 1 and data[1] == "" and line ~= "" then
      lines[#lines + 1] = line:gsub("\r$", "")
      line = ""
    end
    pending[stream] = line

    if not scheduled and #lines > flushed then
      scheduled = true
      vim.defer_fn(flush, 100)
    end
  end
end

---@param session nviq.appl.compile.Session
---@param spec nviq.appl.compile.Spec
---@param lines string[]
---@param ok boolean
---@param code any Exit code or job error.
---@return string status
local function update_qflist(session, spec, lines, ok, code)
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
  write_qflist("r", { id = session.qfid, title = title, items = items })
  return status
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
  -- Keep building even if there is no room for the quickfix window.
  vim.api.nvim_win_call(0, function() vim.cmd("silent! copen") end)

  local lines = { ("Entering directory '%s'"):format(spec.root) }

  ---@async
  local function run()
    -- The session may have been cancelled while waiting for the lock.
    if session.cancelled then
      return
    end
    local collect = output_collector(session, spec, lines)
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

  local status = update_qflist(session, spec, lines, ok, code)
  if current then
    vim.notify("Compilation " .. status:lower())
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
