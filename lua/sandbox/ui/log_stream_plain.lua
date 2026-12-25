---@module 'sandbox.ui.log_stream_plain'
--- A log buffer that fills while the process behind it runs, as plain lines: what `sandbox.ui.log_stream_view`
--- falls back to with a lib.nvim that has no reading copy (`lib.nvim.logview`). `q` stops the process and closes
--- the buffer; unloading or wiping it some other way (`:bdelete`, `:bwipeout`) stops the process too.

local M = {}

--- The run that owns a buffer. A second run for the same name reuses the buffer (`open_named_scratch`):
--- it stops the first one, whose late lines are then dropped.
---@type table<integer, { stop: fun() }>
local running = {}

--- End the run that fills `bufnr`, for a view that is about to show something else in that buffer.
---@param bufnr integer
---@return nil
function M.release(bufnr)
  if running[bufnr] then
    running[bufnr].stop()
  end
end

---@class Sandbox.LogStreamOpts
---@field header string # first line of the buffer
---@field replace_header? boolean # the first real line takes the header's place

---@param name string # part of the buffer name behind `sandbox.nvim://logs/`
---@param opts Sandbox.LogStreamOpts
---@param start fun(append: fun(lines: string[]), finish: fun(last_line?: string)): Sandbox.StreamHandle
---@return integer bufnr
function M.open(name, opts, start)
  local list_actions = require("sandbox.ui.list_actions")
  local list_opts = list_actions.window_opts()
  local bufnr = require("lib.nvim.window").open_named_scratch(
    "sandbox.nvim://logs/" .. name,
    { opts.header },
    { filetype = "log", split = list_opts.split, size = list_opts.size }
  )
  vim.bo[bufnr].modifiable = false

  M.release(bufnr)

  local run = {} ---@type { stop: fun() }
  running[bufnr] = run
  local header_shown = opts.replace_header == true

  ---@param lines string[]
  local function append(lines)
    if #lines == 0 or running[bufnr] ~= run or not vim.api.nvim_buf_is_loaded(bufnr) then
      return
    end
    -- Follow the tail in every window whose cursor is on the last line; somebody who scrolled up to
    -- read stays where they are.
    local last = vim.api.nvim_buf_line_count(bufnr)
    local at_tail = {}
    for _, winid in ipairs(vim.fn.win_findbuf(bufnr)) do
      if vim.api.nvim_win_get_cursor(winid)[1] >= last then
        at_tail[#at_tail + 1] = winid
      end
    end

    vim.bo[bufnr].modifiable = true
    vim.api.nvim_buf_set_lines(bufnr, header_shown and 0 or -1, -1, false, lines)
    vim.bo[bufnr].modifiable = false
    header_shown = false

    last = vim.api.nvim_buf_line_count(bufnr)
    for _, winid in ipairs(at_tail) do
      vim.api.nvim_win_set_cursor(winid, { last, 0 })
    end
  end

  local handle = start(append, function(last_line)
    if last_line then
      append({ last_line })
    end
    if running[bufnr] == run then
      running[bufnr] = nil
    end
  end)

  run.stop = function()
    if running[bufnr] == run then
      running[bufnr] = nil
    end
    handle.stop()
  end

  list_actions.bind_close(bufnr, "logs", "stop following logs", run.stop)

  local autocmd = require("lib.nvim.bindings.autocmd")
  -- a wipeout unloads too
  autocmd.create("BufUnload", function()
    run.stop()
  end, {
    group = autocmd.group("sandbox_ui"),
    buffer = bufnr,
    once = true,
    desc = "[sandbox] Kill the log process when its buffer is unloaded or wiped",
  })

  return bufnr
end

return M
