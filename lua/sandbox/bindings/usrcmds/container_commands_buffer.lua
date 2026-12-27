---@module 'sandbox.bindings.usrcmds.container_commands_buffer'
---@brief Terminal-buffer variants of container/image operations.
---@description
--- These open a new terminal buffer and stream the CLI output directly into
--- it, instead of swallowing stdout/stderr into vim.notify. Useful for
--- commands with verbose output (start, stop, prune) or for workflows where
--- the user wants a persistent, scrollable output pane.
---
--- Exported as plain functions (M.start/M.stop/M.kill/M.remove/M.prune/
--- M.pull/M.image_prune), called from the :Sandbox/:Sbx "container"/"image"
--- routes when the route's `--buffer`/`-b` flag is set, instead of
--- registering separate `*Buffer` commands (ContainerStartBuffer, etc.
--- pre-migration). Each function's own body is unchanged; only how it gets
--- invoked moved.

local notify = require("sandbox.notify")
local confirm = require("sandbox.util.confirm")
local host_path = require("sandbox.util.host_path")
local M = {}

---@internal
local function open_term_buffer(name, cmd)
  -- Reuse an existing buffer with the same name if still valid. Neovim before 0.12 makes a path of a name like
  -- `sandbox.nvim://x` on Windows, so a buffer counts as well when its name is that path.
  local full = vim.fn.fnamemodify(name, ":p")
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local existing = vim.api.nvim_buf_get_name(buf)
    if vim.api.nvim_buf_is_valid(buf) and (existing == name or existing == full) then
      vim.api.nvim_buf_delete(buf, { force = true })
      break
    end
  end

  vim.cmd("vnew")
  local buf = vim.api.nvim_get_current_buf()
  -- `jobstart({ term = true })` replaces the deprecated `termopen`, but only
  -- exists from 0.11; older supported versions fall back to the old call.
  if vim.fn.has("nvim-0.11") == 1 then
    vim.fn.jobstart(require("sandbox.util.start_argv")(cmd), { term = true })
  else
    ---@diagnostic disable-next-line: deprecated
    vim.fn.termopen(require("sandbox.util.start_argv")(cmd))
  end
  -- After the start: a terminal job names its buffer term://..., a name set before it is lost.
  vim.api.nvim_buf_set_name(buf, name)
  vim.bo[buf].bufhidden = "wipe"
  vim.api.nvim_set_current_buf(buf)
  -- Enter terminal insert mode so output is visible immediately
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("i", true, false, true), "n", true)
end

---@internal
---@return string|nil engine_name, string|nil err
local function require_engine()
  -- `resolve_engine_name`, not `config.options.engine`: the latter is the
  -- configured/detected default only, so reading it here silently ignored
  -- both `:Sandbox engine set` and a project's `.sandboxrc` -- every other
  -- command in this plugin honours them, and these did not.
  local engine_name = require("sandbox").resolve_engine_name()
  if not engine_name then
    notify.error("No engine configured")
    return nil
  end
  return engine_name
end

--- Start a container, streaming output into a terminal buffer
---@param id string
function M.start(id)
  local engine_name = require_engine()
  if not engine_name then
    return
  end
  if not id or id == "" then
    notify.warn("Usage: :Sandbox container start <container-id> --buffer")
    return
  end
  open_term_buffer("sandbox.nvim://term/start/" .. id, { engine_name, "start", id })
end

--- Stop a container, streaming output into a terminal buffer
---@param id string
function M.stop(id)
  local engine_name = require_engine()
  if not engine_name then
    return
  end
  if not id or id == "" then
    notify.warn("Usage: :Sandbox container stop <container-id> --buffer")
    return
  end
  open_term_buffer("sandbox.nvim://term/stop/" .. id, { engine_name, "stop", id })
end

--- Kill a container, streaming output into a terminal buffer
---@param id string
function M.kill(id)
  local engine_name = require_engine()
  if not engine_name then
    return
  end
  if not id or id == "" then
    notify.warn("Usage: :Sandbox container kill <container-id> --buffer")
    return
  end
  confirm.destructive("Kill container " .. id .. "?", function()
    open_term_buffer("sandbox.nvim://term/kill/" .. id, { engine_name, "kill", id })
  end)
end

--- Restart a container, streaming output into a terminal buffer
---@param id string
function M.restart(id)
  local engine_name = require_engine()
  if not engine_name then
    return
  end
  if not id or id == "" then
    notify.warn("Usage: :Sandbox container restart <container-id> --buffer")
    return
  end
  open_term_buffer("sandbox.nvim://term/restart/" .. id, { engine_name, "restart", id })
end

--- Remove a container, streaming output into a terminal buffer
---@param id string
function M.remove(id)
  local engine_name = require_engine()
  if not engine_name then
    return
  end
  if not id or id == "" then
    notify.warn("Usage: :Sandbox container remove <container-id> --buffer")
    return
  end
  confirm.destructive("Remove container " .. id .. "?", function()
    open_term_buffer("sandbox.nvim://term/remove/" .. id, { engine_name, "rm", id })
  end)
end

--- Prune all stopped containers, streaming output into a terminal buffer
function M.prune()
  local engine_name = require_engine()
  if not engine_name then
    return
  end
  confirm.destructive("Prune all stopped containers?", function()
    open_term_buffer("sandbox.nvim://term/prune", { engine_name, "container", "prune", "-f" })
  end)
end

--- Pull an image, streaming output into a terminal buffer
---@param name string
function M.pull(name)
  local engine_name = require_engine()
  if not engine_name then
    return
  end
  if not name or name == "" then
    notify.warn("Usage: :Sandbox image pull <image-name> --buffer")
    return
  end
  open_term_buffer("sandbox.nvim://term/pull/" .. name, { engine_name, "pull", name })
end

--- Build an image from a Dockerfile/Containerfile, streaming output into a terminal buffer
---@param tag string
---@param path? string build context, defaults to "." (cwd)
function M.build(tag, path)
  local engine_name = require_engine()
  if not engine_name then
    return
  end
  if not tag or tag == "" then
    notify.warn("Usage: :Sandbox image build <tag> [path]")
    return
  end
  path = (path and path ~= "") and host_path(path) or "."
  open_term_buffer("sandbox.nvim://term/build/" .. tag, { engine_name, "build", "-t", tag, path })
end

--- Prune dangling images, streaming output into a terminal buffer
function M.image_prune()
  local engine_name = require_engine()
  if not engine_name then
    return
  end
  confirm.destructive("Prune all dangling images?", function()
    open_term_buffer("sandbox.nvim://term/image-prune", { engine_name, "image", "prune", "-f" })
  end)
end

return M
