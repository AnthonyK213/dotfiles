-- Buffer utilities.

local M = {}

---Returns an array of listed buffer handles.
---@return integer[] bufs Loaded buffer handles.
function M.listed_bufs()
  return vim.tbl_filter(function(h)
    return vim.api.nvim_buf_is_loaded(h) and vim.bo[h].buflisted
  end, vim.api.nvim_list_bufs())
end

---Deletes current buffer and preserves the windows layout.
function M.bdelete()
  if vim.wo.winfixbuf then
    pcall(vim.cmd.close)
    return
  end

  local buf = vim.api.nvim_get_current_buf()

  vim.api.nvim_buf_call(buf, function()
    local no_layout = vim.list_contains({
      "help", "terminal", "quickfix", "nofile"
    }, vim.bo.buftype)

    if not no_layout then
      for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        if vim.api.nvim_win_is_valid(win) and
            vim.api.nvim_win_get_buf(win) == buf then
          vim.api.nvim_win_call(win, function()
            -- Try using alternate buffer
            local alt = vim.fn.bufnr("#")
            if alt ~= buf and vim.fn.buflisted(alt) == 1 then
              vim.api.nvim_win_set_buf(win, alt)
              return
            end

            -- Try using previous buffer
            local has_previous = pcall(vim.cmd.bprevious)
            if has_previous and buf ~= vim.api.nvim_win_get_buf(win) then
              return
            end

            -- Create new listed buffer
            local new_buf = vim.api.nvim_create_buf(true, false)
            vim.api.nvim_win_set_buf(win, new_buf)
          end)
        end
      end
    end

    if vim.api.nvim_buf_is_valid(buf) then
      pcall(vim.cmd.bdelete, buf)
    end
  end)
end

return M
