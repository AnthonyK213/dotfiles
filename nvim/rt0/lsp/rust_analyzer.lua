---@type vim.lsp.Config
return {
  cmd = { "rust-analyzer" },
  filetypes = { "rust" },
  root_dir = function(bufnr, on_dir)
    local crate_dir = vim.fs.root(bufnr, "Cargo.toml")
    if not crate_dir then
      on_dir(vim.fs.root(bufnr, { "rust-project.json", ".git" }))
      return
    end

    local cmd = {
      "cargo", "metadata", "--no-deps", "--format-version", "1",
      "--manifest-path", vim.fs.joinpath(crate_dir, "Cargo.toml"),
    }

    local function fallback(reason)
      vim.notify_once("rust-analyzer: cargo metadata failed: " .. reason, vim.log.levels.WARN)
      on_dir(crate_dir)
    end

    local started, err = pcall(vim.system, cmd, {
      cwd = crate_dir, text = true
    }, vim.schedule_wrap(function(result)
      if result.code ~= 0 then
        local stderr = vim.trim(result.stderr or "")
        fallback(stderr ~= "" and stderr or ("exit code " .. result.code))
        return
      end

      local ok, metadata = pcall(vim.json.decode, result.stdout or "")
      if not ok or type(metadata) ~= "table" or type(metadata.workspace_root) ~= "string"
          or metadata.workspace_root == "" then
        fallback("missing workspace_root in Cargo output")
        return
      end

      on_dir(vim.fs.normalize(metadata.workspace_root))
    end))
    if not started then
      fallback(tostring(err))
    end
  end,
  capabilities = {
    experimental = {
      serverStatusNotification = true,
      commands = {
        commands = {
          "rust-analyzer.showReferences",
          "rust-analyzer.runSingle",
          "rust-analyzer.debugSingle",
        },
      },
    },
  },
}
