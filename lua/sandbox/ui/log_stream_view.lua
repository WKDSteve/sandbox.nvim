---@module 'sandbox.ui.log_stream_view'
--- A log that fills while the process behind it runs. With a lib.nvim that has the reading copy
--- (`lib.nvim.logview`) it opens there (`sandbox.ui.log_reader`): entries, levels, jumps, filters. With an older
--- one it is the plain buffer of lines (`sandbox.ui.log_stream_plain`). Either way `q` stops the process and
--- closes the buffer, and so does unloading or wiping it some other way.

local M = {}

---@return boolean
local function reads()
  return require("sandbox.ui.log_reader").available()
end

--- End the run that fills `bufnr`, for a view that is about to show something else in that buffer.
---@param bufnr integer
---@return nil
function M.release(bufnr)
  require("sandbox.ui.log_stream_plain").release(bufnr)
end

---@param name string # part of the buffer name behind `sandbox.nvim://logs/`
---@param opts Sandbox.LogStreamOpts # `header` is the first line of the plain buffer; the reading copy has its own
---@param start fun(append: fun(lines: string[]), finish: fun(last_line?: string)): Sandbox.StreamHandle
---@return integer bufnr
function M.open(name, opts, start)
  if reads() then
    return require("sandbox.ui.log_reader").open(name, {}, start)
  end
  return require("sandbox.ui.log_stream_plain").open(name, opts, start)
end

--- Show a log that was read in one piece.
---@param name string
---@param lines string[]
---@return nil
function M.snapshot(name, lines)
  if reads() then
    require("sandbox.ui.log_reader").snapshot(name, lines)
    return
  end
  require("sandbox.ui.log_view")(lines, name)
end

return M
