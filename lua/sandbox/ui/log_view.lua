---@module 'sandbox.ui.log_view'
--- Display logs of a container in a vertical split buffer
--- If a buffer for the container already exists, it will be reused and updated

--- @param lines string[]: Lines of log output
--- @param container_id string: ID or name of the container
return function(lines, container_id)
  local bufnr = require("lib.nvim.window").open_named_scratch(
    "sandbox.nvim://logs/" .. container_id,
    lines,
    { filetype = "log", split = "left" }
  )
  vim.bo[bufnr].modifiable = false
  -- `logs-follow` of the same container uses this buffer too: its lines would go on arriving below the snapshot.
  require("sandbox.ui.log_stream_plain").release(bufnr)
end
