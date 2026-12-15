-- File utilities.

local M = {}

---Checks whether `path` exists.
---@param path string The path.
---@return boolean
function M.exist(path)
  local stat = vim.uv.fs_stat(path)
  return (stat ~= nil) and (stat.type ~= nil)
end

---Checks whether `path` is a file.
---@param path string The path.
---@return boolean
function M.is_file(path)
  local stat = vim.uv.fs_stat(path)
  return (stat ~= nil) and (stat.type == "file")
end

---Checks whether `path` is a directory.
---@param path string The path.
---@return boolean
function M.is_dir(path)
  local stat = vim.uv.fs_stat(path)
  return (stat ~= nil) and (stat.type == "directory")
end

---Checks whether `path` is a relative path.
---@param path string The path
---@return boolean
function M.is_relative(path)
  if jit.os == "Windows" then
    if path:match("^%a:[\\/]") then
      return false
    end
  else
    if path:match("^/") then
      return false
    end
  end
  return true
end

---Checks a single file name, without resolving it on disk.
---@param name string
---@return boolean
function M.is_valid_name(name)
  if name == "" or name == "." or name == ".." or name:find("[/%z]") then
    return false
  end
  if jit.os ~= "Windows" then return true end
  return not name:find('[<>:"\\|?*\1-\31]') and not name:find("[. ]$")
end

local function path_key(path)
  return jit.os == "Windows" and vim.fn.tolower(path):gsub("\\", "/") or path
end

---Checks whether a normalized path equals or is below a directory.
---This is a lexical comparison and does not resolve symbolic links.
---@param path string
---@param dir string
---@return boolean
function M.is_within(path, dir)
  local key, root = path_key(path), path_key(dir)
  if key == root then return true end
  if not vim.endswith(root, "/") then root = root .. "/" end
  return vim.startswith(key, root)
end

---Compares an entry with an earlier lstat, without following links.
---@param path string
---@param expected uv.fs_stat.result
---@param check_time? boolean Also compare the modification time.
---@return boolean
function M.same_entry(path, expected, check_time)
  local stat = vim.uv.fs_lstat(path)
  return stat ~= nil and stat.type == expected.type and stat.dev == expected.dev
      and stat.ino == expected.ino and vim.deep_equal(stat.birthtime, expected.birthtime)
      and (not check_time or vim.deep_equal(stat.mtime, expected.mtime))
end

---Opens a text file, reads all the text in the file into a string, and then
---closes the file.
---@param path string The file to open for reading.
---@return string? content A string containing all the text in the file.
function M.read_all_text(path)
  local file = io.open(path, "r")
  if file then
    local content = file:read("*a")
    file:close()
    return content
  end
end

---Convert exceptions from vim.fs and failed libuv calls into a common result.
---@param action fun()
---@return boolean ok
---@return string? err
local function try_operation(action)
  local ok, err = pcall(action)
  if not ok then
    return false, tostring(err)
  end
  return true
end

---Creates an empty file exclusively.
---@param path string
---@param opts? { parents?: boolean }
---@return boolean ok
---@return string? err
function M.create_file(path, opts)
  return try_operation(function()
    if opts and opts.parents then
      vim.fs.mkdir(vim.fs.dirname(path), { parents = true })
    end
    local fd = assert(vim.uv.fs_open(path, "wx", 420))
    assert(vim.uv.fs_close(fd))
  end)
end

---@param path string
---@param stat uv.fs_stat.result
---@param recursive boolean
local function remove_entry(path, stat, recursive)
  if stat.type ~= "directory" then
    -- Unlink the link itself, including links to directories.
    assert(vim.uv.fs_unlink(path))
    return
  end

  if not recursive then
    assert(vim.uv.fs_rmdir(path))
    return
  end

  -- vim.fs.rm expands environment variables when scanning subdirectories.
  for name, _, err in vim.fs.dir(path, { plain = true, err = true }) do
    if err then error(err) end
    assert(M.same_entry(path, stat), "Directory changed, stopping deletion: " .. path)
    local child = vim.fs.joinpath(path, name)
    local info = assert(vim.uv.fs_lstat(child))
    assert(info.dev == stat.dev, "Refusing to cross filesystem boundary: " .. child)
    remove_entry(child, info, true)
  end
  assert(M.same_entry(path, stat), "Directory changed, stopping deletion: " .. path)
  assert(vim.uv.fs_rmdir(path))
end

---Removes a file, link or empty directory. Recursive removal may partially succeed.
---@param path string Path to the entry itself, without a trailing separator.
---@param opts? { recursive?: boolean, expected?: uv.fs_stat.result }
---@return boolean ok
---@return string? err
function M.remove(path, opts)
  return try_operation(function()
    -- A trailing separator can make lstat follow a directory link.
    local name = vim.fs.basename(path)
    if not M.is_valid_name(name) or path:match("^[/\\][/\\]") then
      error("Unsupported removal path: " .. path, 0)
    end
    local expected = opts and opts.expected
    if expected then
      assert(M.same_entry(path, expected, true), "Entry changed, stopping deletion: " .. path)
    end
    local stat = expected or assert(vim.uv.fs_lstat(path))
    remove_entry(path, stat, opts ~= nil and opts.recursive == true)
  end)
end

---Renames an entry after checking the destination, including dangling links.
---@param src string
---@param dst string
---@param opts? { expected?: uv.fs_stat.result }
---@return boolean ok
---@return string? err
function M.rename(src, dst, opts)
  return try_operation(function()
    if opts and opts.expected then
      assert(M.same_entry(src, opts.expected), "Rename cancelled: source changed. Check the directory and retry.")
    end
    local stat, err, code = vim.uv.fs_lstat(dst)
    if stat then error("Path already exists.", 0) end
    if code ~= "ENOENT" then error(err or "Unknown error.", 0) end
    -- TODO: Use atomic no-replace rename when available. A target created
    -- after the check above can still be overwritten by fs_rename.
    assert(vim.uv.fs_rename(src, dst))
  end)
end

---Copies a directory recursively.
---@param src string Source directory.
---@param dst string Destination directory.
---@return boolean ok
---@return string? err Error message.
function M.copy_dir(src, dst)
  vim.fs.mkdir(dst, { parents = true })
  for rel_path, tp in vim.fs.dir(src, { depth = math.huge }) do
    local src_path = vim.fs.joinpath(src, rel_path)
    local dst_path = vim.fs.joinpath(dst, rel_path)
    if tp == "directory" then
      vim.fs.mkdir(dst_path, { parents = true })
    else
      local ok, err = vim.uv.fs_copyfile(src_path, dst_path)
      if not ok then
        return false, err
      end
    end
  end
  return true
end

return M
