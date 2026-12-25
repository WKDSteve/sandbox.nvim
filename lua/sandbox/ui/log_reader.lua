---@module 'sandbox.ui.log_reader'
--- Container logs in the reading copy of lib.nvim (`lib.nvim.logview`): one row per entry, levels, jumps to the
--- next error, filters, folded stack traces, and no terminal colour codes in the buffer.
---
--- The process that writes the log stays sandbox's: the reading copy starts and stops nothing. This module ties
--- the two together, so that every way out of the buffer (`q`, `:bdelete`, `:bwipeout`, a second run of the same
--- log) stops the process, as the plain view did.

local M = {}

--- The view, made once; false with a lib.nvim that has none.
---@type table|false|nil
local view

--- What stops the process behind a buffer.
---@type table<integer, fun()>
local stops = {}

--- Buffers whose unload is watched: a second run in the same buffer adds no second autocmd.
---@type table<integer, true>
local watched = {}

---@param buf integer
local function stop(buf)
  local fn = stops[buf]
  stops[buf] = nil
  if fn then
    fn()
  end
end

--- `q`: stop the process, close the windows that show the log, and let the buffer go.
---@param buf integer
local function quit(buf)
  stop(buf)
  require("sandbox.ui.list_actions").close_buffer(buf)
end

--- The settings of the reading copy, from sandbox's: where the window opens, and the key that closes it.
---@return table
local function settings()
  local opts = require("sandbox.config").options
  -- Every line has its row at first. Folded, a run of lines that differ in a number only is one row with the text
  -- of its first: a followed log would stand still at `10 %` while it says `90 %`. `gr` folds them.
  local out = { collapse = false }
  local split = opts.list_split
  if split == "left" or split == "right" or split == "above" or split == "below" then
    out.split = split
  end
  local keymaps = opts.keymaps
  if keymaps == false then
    out.keys = false
  elseif type(keymaps) == "table" then
    local logs = keymaps.logs
    if logs == false then
      out.keys = false
    elseif type(logs) == "table" and logs.close ~= nil then
      out.keys = { quit = logs.close }
    end
  end
  return out
end

---@return table|nil
local function get()
  if view == nil then
    view = false
    local ok, logview = pcall(require, "lib.nvim.logview")
    if ok and type(logview) == "table" and type(logview.create) == "function" then
      local made = logview.create({
        name = "sandbox",
        notify = "[sandbox]",
        scheme = "sandbox.nvim",
        config = settings,
        actions = {
          quit = { desc = "stop the log and close it", run = quit },
        },
      })
      if type(made) == "table" and type(made.follow) == "function" then
        view = made
      end
    end
  end
  return view or nil
end

--- Whether this lib.nvim has the reading copy with a stream to follow.
---@return boolean
function M.available()
  return get() ~= nil
end

---@class Sandbox.LogReaderOpts
---@field max_lines? integer # lines kept; the oldest fall out and a row says how many (default: the view's 5000)
---@field max_bytes? integer # bytes kept (default: the view's 2 MiB)

--- Open the reading copy `sandbox.nvim://logs/<name>` and fill it while the process runs.
---@param name string # part of the buffer name behind `sandbox.nvim://logs/`
---@param opts Sandbox.LogReaderOpts
---@param start fun(append: fun(lines: string[]), finish: fun(last_line?: string)): Sandbox.StreamHandle
---@return integer bufnr
function M.open(name, opts, start)
  local v = assert(get(), "sandbox.ui.log_reader: lib.nvim has no reading copy")
  local over = false

  local follower = v.follow({
    name = "logs/" .. name,
    max_lines = opts.max_lines,
    max_bytes = opts.max_bytes,
    -- the buffer is going, or a second run of the same log took it over
    on_close = function(closing)
      over = true
      stop(closing)
    end,
  })
  local buf = follower.buf

  ---@param lines string[]
  local function append(lines)
    if over or #lines == 0 then
      return
    end
    follower.append(table.concat(lines, "\n") .. "\n")
  end

  local handle = start(append, function(last_line)
    if over then
      return
    end
    if last_line then
      append({ last_line })
    end
    over = true
    follower.finish()
    if stops[buf] then
      stops[buf] = nil
    end
  end)

  if not over then
    stops[buf] = function()
      over = true
      handle.stop()
    end
  end
  if not over and not watched[buf] then
    watched[buf] = true
    -- `:bdelete` unloads without wiping: the view hears only of a wipeout
    local autocmd = require("lib.nvim.bindings.autocmd")
    autocmd.create("BufUnload", function()
      watched[buf] = nil
      stop(buf)
    end, {
      group = autocmd.group("sandbox_ui"),
      buffer = buf,
      once = true,
      desc = "[sandbox] Kill the log process when its buffer is unloaded or wiped",
    })
  end
  return buf
end

--- Show a log that was read in one piece.
---@param name string
---@param lines string[]
---@return integer bufnr
function M.snapshot(name, lines)
  return M.open(name, { max_lines = 200000, max_bytes = 64 * 1024 * 1024 }, function(append, finish)
    append(lines)
    finish()
    return { stop = function() end }
  end)
end

return M
