local lib = require("nviq.util.lib")
local butil = require("nviq.util.b")
local futil = require("nviq.util.f")
local sutil = require("nviq.util.s")

local M = {}

-- Paths and directory entries

local function available(path)
  local stat, err, code = vim.uv.fs_lstat(path)
  if code == "ENOENT" then return true end
  lib.warn(stat and "Path already exists." or (err or "Unknown error."))
  return false
end

local function get_dir(bufnr)
  local dir = vim.api.nvim_buf_get_name(bufnr)
  -- joinpath collapses the leading double separator of UNC paths.
  if dir:match("^[/\\][/\\]") or not futil.is_dir(dir) then
    lib.warn("Unsupported or missing directory: " .. dir)
    return
  end
  return dir
end

local function get_entry(bufnr)
  local dir = get_dir(bufnr)
  if not dir then return end
  -- Match nvim.dir's directory suffix and newline encoding.
  local line = vim.api.nvim_get_current_line()
  local name = line:gsub("/$", ""):gsub("%z", "\n")
  if not futil.is_valid_name(name) then return end
  local path = vim.fs.joinpath(dir, name)
  local stat, err = vim.uv.fs_lstat(path)
  if not stat then
    lib.warn(err or "Unknown error.")
    return
  end
  -- nvim.dir displays links to directories with a trailing slash.
  local is_dir = stat.type == "directory" or (stat.type == "link" and futil.is_dir(path))
  if is_dir ~= vim.endswith(line, "/") then
    lib.warn("Entry type changed. Refresh the directory and try again.")
    return
  end
  return { path = path, name = name, stat = stat }
end

-- Shared buffer handling

local function collect_buffers(source, target)
  local buffers = { moves = {}, modified = {}, loaded = 0 }

  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local path = vim.api.nvim_buf_get_name(buf)
    if futil.is_within(path, source) then
      if target then
        -- Windows case variants can have different UTF-8 byte lengths.
        buffers.moves[buf] = target .. sutil.sub(path, sutil.len(source) + 1)
      end
      if vim.api.nvim_buf_is_loaded(buf) then buffers.loaded = buffers.loaded + 1 end
      if vim.bo[buf].modified then table.insert(buffers.modified, buf) end
    elseif target and vim.api.nvim_buf_is_loaded(buf) and futil.is_within(path, target) then
      lib.warn("Destination already open: " .. path)
      return
    end
  end
  return buffers
end

local function refresh(bufnr, name)
  if not vim.api.nvim_buf_is_loaded(bufnr) then return end
  vim.api.nvim_buf_call(bufnr, function()
    vim.cmd.edit()
    if not name then return end
    local entry = name:gsub("\n", "\0")
    vim.fn.search([[\C\m^\V]] .. vim.fn.escape(entry, [[\]]) .. [[\m/\?$]], "cw")
  end)
end

-- An action may return the entry to select after reloading.
local function change(bufnr, action)
  local ok, result = pcall(action)
  if not ok then lib.warn(tostring(result)) end
  -- A recursive operation can partially succeed before raising an error.
  refresh(bufnr, ok and result or nil)
end

-- Create

local function parse_relative_path(name)
  if not name or name == "" then return end
  if lib.has_win() then name = name:gsub("\\", "/") end
  local is_dir = vim.endswith(name, "/")
  name = name:gsub("/$", "")
  for part in vim.gsplit(name, "/", { plain = true }) do
    if not futil.is_valid_name(part) then
      lib.warn("Invalid relative path.")
      return
    end
  end
  return name, is_dir
end

local function create(bufnr)
  local dir = get_dir(bufnr)
  if not dir then return end
  vim.ui.input({ prompt = "Name: " }, function(input)
    local name, is_dir = parse_relative_path(input)
    if not name then return end
    if not futil.is_dir(dir) then
      lib.warn("Directory no longer exists.")
      return
    end

    local path = vim.fs.joinpath(dir, name)
    if not available(path) then return end
    if vim.fn.bufloaded(path) == 1 then
      lib.warn("Destination already open: " .. path)
      return
    end
    change(bufnr, function()
      if is_dir then
        vim.fs.mkdir(path, { parents = true })
      else
        local ok, err = futil.create_file(path, { parents = true })
        if not ok then
          lib.warn(err or "Unknown error.")
          return
        end
      end
      return name:match("^[^/]+")
    end)
  end)
end

-- Delete

local function check_delete(path)
  local buffers = collect_buffers(path)
  if not buffers then return end
  if #buffers.modified > 0 then
    local paths = vim.tbl_map(vim.api.nvim_buf_get_name, buffers.modified)
    lib.warn("Cannot delete entries with unsaved changes:\n" .. table.concat(paths, "\n"))
    return
  end
  return buffers.loaded
end

local function delete(bufnr)
  local entry = get_entry(bufnr)
  if not entry then return end
  local loaded = check_delete(entry.path)
  if not loaded then return end

  local kind = entry.stat.type == "directory" and "directory and all its contents" or entry.stat.type
  local prompt = ('Permanently delete %s?\n"%s"'):format(kind, entry.path)
  if loaded > 0 then
    prompt = prompt .. ("\n%d loaded buffer(s) will remain open."):format(loaded)
  end
  if vim.fn.confirm(prompt, "&Yes\n&No", 2) ~= 1 then return end

  change(bufnr, function()
    if not check_delete(entry.path) then return end
    local ok, err = futil.remove(entry.path, { recursive = true, expected = entry.stat })
    if not ok then lib.warn(err or "Unknown error.") end
  end)
end

-- Rename

local function save_buffer(buf, preserve_inode)
  -- The default backup strategy can replace the very inode we need to verify.
  local backupcopy = vim.bo[buf].backupcopy
  local ok, err = pcall(vim.api.nvim_buf_call, buf, function()
    if preserve_inode then vim.bo[buf].backupcopy = "yes" end
    vim.cmd.update()
  end)
  if preserve_inode and vim.api.nvim_buf_is_valid(buf) then
    vim.bo[buf].backupcopy = backupcopy
  end
  return ok, err
end

local function save_before_rename(entry, modified)
  local paths = vim.tbl_map(vim.api.nvim_buf_get_name, modified)
  local prompt = "Save changes before renaming?\n" .. table.concat(paths, "\n")
  if vim.fn.confirm(prompt, "&Save\n&Cancel", 2) ~= 1 then return false end

  local preserve_inode = entry.stat.type == "file" and entry.stat.nlink == 1
  for i, buf in ipairs(modified) do
    if not futil.same_entry(entry.path, entry.stat) or not vim.api.nvim_buf_is_loaded(buf)
        or vim.api.nvim_buf_get_name(buf) ~= paths[i] then
      lib.warn("Rename cancelled: source or buffer changed before saving.")
      return false
    end
    local ok, err = save_buffer(buf, preserve_inode)
    if not ok then
      local reason = tostring(err):match("E%d+:[^\n]+") or tostring(err):match("^[^\n]+")
      lib.warn(("Rename cancelled. Could not save %s: %s"):format(paths[i], reason))
      return false
    end
  end
  return true
end

local function prepare_rename(entry, target)
  if not futil.same_entry(entry.path, entry.stat) then
    lib.warn("Rename cancelled: source changed. Refresh the directory and retry.")
    return
  end
  local buffers = collect_buffers(entry.path, target)
  if not buffers then return end
  if #buffers.modified == 0 then return buffers.moves end
  if not available(target) or not save_before_rename(entry, buffers.modified) then return end

  -- Write autocmds may have changed the buffers or created the target.
  buffers = collect_buffers(entry.path, target)
  if not buffers then return end
  if #buffers.modified > 0 then
    lib.warn("Rename cancelled: unsaved changes remain.")
    return
  end
  return buffers.moves
end

local function update_buffer(buf, path)
  vim.api.nvim_buf_set_name(buf, path)
  -- Reload under the new name so a normal :write won't fail with E13.
  if vim.api.nvim_buf_is_loaded(buf) and (vim.bo[buf].buftype == "" or vim.b[buf].nvim_dir) then
    vim.api.nvim_buf_call(buf, function()
      vim.cmd.edit()
    end)
  end
end

local function rename(bufnr)
  local entry = get_entry(bufnr)
  if not entry then return end
  vim.ui.input({ prompt = "New name: ", default = entry.name }, function(name)
    if not name or name == "" or name == entry.name then return end
    if not futil.is_valid_name(name) then
      lib.warn("Enter a single file or directory name.")
      return
    end

    local target = vim.fs.joinpath(vim.fs.dirname(entry.path), name)
    local moves = prepare_rename(entry, target)
    if not moves then return end

    change(bufnr, function()
      local renamed, rename_err = futil.rename(entry.path, target, { expected = entry.stat })
      if not renamed then
        lib.warn(rename_err or "Unknown error.")
        return
      end
      for buf, path in pairs(moves) do
        local ok, err = pcall(update_buffer, buf, path)
        if not ok then
          lib.warn("Renamed on disk, but could not update " .. path .. ": " .. tostring(err))
        end
      end
      return name
    end)
  end)
end

-- Keymaps and setup

local function on_dir_read(args)
  local buf = args.buf
  vim.bo[buf].buflisted = false
  vim.bo[buf].bufhidden = "wipe"
  if vim.b[buf].nviq_dired then return end

  vim.keymap.set("n", "v", "<Plug>(nvim-dir-vsplit)", { buf = buf })
  vim.keymap.set("n", "a", function() create(buf) end, { buf = buf, desc = "Create entry" })
  vim.keymap.set("n", "dd", function() delete(buf) end, { buf = buf, desc = "Delete entry" })
  vim.keymap.set("n", "r", function() rename(buf) end, { buf = buf, desc = "Rename entry" })
  vim.keymap.set("n", "q", function() butil.bdelete() end, { buf = buf })
  vim.b[buf].nviq_dired = true
end

function M.setup()
  vim.keymap.set("n", "<leader>op", function()
    if vim.bo.filetype == "directory" then
      butil.bdelete()
    else
      local dir = lib.buf_dir()
      if not futil.is_dir(dir) then
        dir = "."
      end
      pcall(vim.cmd.edit, {
        args = { dir },
        magic = { file = false, bar = false },
      })
    end
  end)

  local group = vim.api.nvim_create_augroup("nviq.appl.dired", { clear = true })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "DirReadPost",
    callback = on_dir_read,
  })
end

return M
