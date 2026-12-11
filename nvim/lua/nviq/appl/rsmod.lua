local lib = require("nviq.util.lib")
local futil = require("nviq.util.f")
local putil = require("nviq.util.p")
local autil = require("nviq.util.a")

local M = {}

local function get_rust_targets_dir()
  return vim.fs.joinpath(vim.fn.stdpath("data"), "rust-targets")
end

---Returns the directory stores the binaries.
---@param name string
---@return string
local function get_release_dir(name)
  return vim.fs.joinpath(get_rust_targets_dir(), name, "target/release")
end

---Finds all crates in this configuration.
---@return table<string,{path:string}> crates
local function find_crates()
  local crates = {}
  local crates_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "rust")

  for name, type_ in vim.fs.dir(crates_dir) do
    if type_ == "directory" then
      local dir = vim.fs.joinpath(crates_dir, name)
      crates[name] = {
        path = dir
      }
    end
  end

  return crates
end

---Returns dynamic library path in this config.
---@param name string
---@return string?
function M.get_dylib_path(name)
  local dylib_ext = putil.dylib_ext()
  if not dylib_ext then
    lib.warn("Unsupported OS.")
    return
  end

  local dylib_dir = get_release_dir(name)
  local dylib_prefix = lib.has_win() and "" or "lib"
  local dylib_name = name:gsub("%-", "_")
  local dylib_file = dylib_prefix .. dylib_name .. dylib_ext
  local dylib_path = vim.fs.joinpath(dylib_dir, dylib_file)
  if not futil.is_file(dylib_path) then
    lib.warn(dylib_file .. " was not found.")
    return
  end

  return dylib_path
end

---Returns binary/executable file path in this config.
---@param name string
---@return string?
function M.get_bin_path(name)
  local bin_dir = get_release_dir(name)
  local bin_ext = lib.has_win() and ".exe" or ""
  local bin_file = name .. bin_ext
  local bin_path = vim.fs.joinpath(bin_dir, bin_file)
  if not futil.is_file(bin_path) then
    lib.warn(bin_file .. " was not found.")
    return
  end

  return bin_path
end

---
---@return string[]
function M.get_crate_list()
  local crates = find_crates()
  return vim.iter(crates):map(function(k, _)
    if vim.startswith(k, "_") then
      return nil
    end
    return k
  end):totable()
end

---Builds crates in this configuration.
---@param crate_list string[]
function M.build_crates(crate_list)
  if not lib.has_exe("cargo", true) then
    return
  end

  local crates = find_crates()
  if not crates or vim.tbl_isempty(crates) then
    lib.warn("No crates to build")
    return
  end

  -- Copy crates into rust-targets.
  for crate_name, crate_info in pairs(crates) do
    local dst_path = vim.fs.joinpath(get_rust_targets_dir(), crate_name)
    local ok, err = futil.copy_dir(crate_info.path, dst_path)
    if ok then
      crate_info.path = dst_path
    else
      lib.warn("Failed to copy " .. crate_name .. ": " .. (err or ""))
      crates[crate_name] = nil
    end
  end

  autil.task.start("rsmod.build_crates", function()
    vim.notify("Building...")

    for _, crate_name in ipairs(crate_list) do
      local crate_info = crates[crate_name]
      if crate_info then
        local result = autil.process.run({ "cargo", "build", "--release" }, {
          cwd = crate_info.path,
          text = true,
        })
        if result.code == 0 then
          vim.notify(crate_name .. ": Done")
        else
          local message = crate_name .. ": Failed to build the crate"
          if result.stderr and result.stderr ~= "" then
            message = message .. "\n" .. result.stderr
          end
          lib.warn(message)
        end
      end
    end

    vim.notify("Done")
  end)
end

return M
