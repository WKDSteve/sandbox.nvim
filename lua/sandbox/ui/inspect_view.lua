---@module 'sandbox.ui.inspect_view'
--- Render inspected metadata as a folded, indented Lua-table view (via
--- `vim.inspect`) instead of a flat dump, so large nested structures
--- (mounts, network settings, ...) can be collapsed to scan the shape
--- before diving into a section. Press `q` to close.
---
--- A failed inspect arrives as a list of strings (the CLI's message); it is
--- shown as that text, unfolded.
--- @param data table | string[]
--- @param container_id string
return function(data, container_id)
  -- Metadata is an object, so only the error list has a string at [1].
  local is_error = type(data[1]) == "string"
  local lines

  if is_error then
    local text = table.concat(data, "\n"):gsub("%s+$", "")
    lines = vim.split(text, "\r?\n")
  else
    lines = vim.split(vim.inspect(data), "\n", { plain = true })
  end

  local list_opts = require("sandbox.ui.list_actions").window_opts()
  local bufnr, winid = require("lib.nvim.window").open_named_scratch(
    "sandbox.nvim://inspect/" .. container_id,
    lines,
    { filetype = is_error and "text" or "lua", split = list_opts.split, size = list_opts.size, modifiable = false }
  )

  vim.wo[winid].foldenable = not is_error
  if not is_error then
    vim.wo[winid].foldmethod = "indent"
    vim.wo[winid].foldlevel = 1
  end

  -- Declared rather than hardcoded so `keymaps.inspect = { close = "<Esc>" }`
  -- can move it: `q` in a read-only scratch buffer is a reasonable default,
  -- not a universal one -- somebody who records macros wants it back.
  require("sandbox.ui.list_actions").bind_close(bufnr, "inspect", "close inspect buffer")
end
