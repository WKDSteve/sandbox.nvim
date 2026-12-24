---@module 'sandbox.bindings.usrcmds.engine_commands'
---@brief Runtime engine switching -- flip the active engine for the rest of
--- this Neovim session (`:Sandbox engine set docker|podman|nerdctl`) instead of only
--- at `setup({})` time, useful on a machine with both installed. Takes
--- precedence over the per-project `.sandboxrc` override and the
--- configured/detected default (see `sandbox.resolve_engine_name`).

local notify = require("sandbox.notify")
local M = {}

local VALID_ENGINES = { docker = true, podman = true, nerdctl = true }

--- Switch the active engine for the rest of this session.
---@param name string
function M.set(name)
  if not VALID_ENGINES[name] then
    notify.warn("Usage: :Sandbox engine set docker|podman|nerdctl")
    return
  end
  vim.g.sandbox_engine = name
  notify.info("Active engine set to " .. name .. " for this session")
end

--- The engines this session may switch between, in a fixed order.
---
--- Declared rather than derived from `VALID_ENGINES`, whose `pairs` order is
--- nondeterministic -- cycling has to land in the same place every time.
---@type string[]
M.ENGINES = { "docker", "podman", "nerdctl" }

--- Advance to the next engine of the cycle that is installed.
---
--- An engine whose CLI is not on PATH is passed over: switching to it only led to a list that fails. With no other one
--- to go to, the active engine stays and a notice says why.
---
--- This is what the list views bind: reaching `:Sandbox engine set podman`
--- from a container list meant leaving the list, typing the command and
--- opening the list again, which is three steps for a thing you do while
--- looking at the very buffer that would change.
---@return string|nil name  the engine now active
---@return boolean changed  false when there was nothing to switch to
function M.cycle()
  local current = require("sandbox").resolve_engine_name()
  local idx = 1
  for i, name in ipairs(M.ENGINES) do
    if name == current then
      idx = i
      break
    end
  end
  local is_executable = require("sandbox.engine_utils").is_executable
  for step = 1, #M.ENGINES do
    local name = M.ENGINES[(idx + step - 1) % #M.ENGINES + 1]
    if name ~= current and is_executable(name) then
      M.set(name)
      return name, true
    end
  end

  if current and is_executable(current) then
    notify.info("No other engine to switch to: only " .. current .. " is installed")
  else
    notify.warn("No engine to switch to: none of " .. table.concat(M.ENGINES, ", ") .. " is installed")
  end
  return current, false
end

--- Clear the session-level override, falling back to .sandboxrc/config.
---
--- Also forgets the liveness probes. Starting a daemon and then clearing the
--- override is exactly the sequence someone runs after finding out their
--- engine was down, and answering that from a cache taken before they fixed
--- it would be the least helpful moment to be fast.
function M.reset()
  vim.g.sandbox_engine = nil
  require("sandbox.engine_utils").forget()
  -- The fresh probe runs in the background: it is the whole cost of this
  -- command, and the editor must not wait for a daemon connect to say so.
  require("sandbox").resolve_engine_name_async(function()
    -- Read back rather than trusting the callback's argument: an override
    -- set while the probe ran (`:Sandbox engine set`) wins, and the probe's
    -- answer is memoized by now, so this costs nothing.
    notify.info("Session engine override cleared; using " .. tostring(require("sandbox").resolve_engine_name()))
  end)
end

--- Show which engine is currently active and why.
---
--- Detection probes in the background; the report follows its answer.
function M.get()
  require("sandbox").resolve_engine_name_async(M.report)
end

--- Report the active engine and its source. Split from `M.get` so the report
--- reads the state at the moment it is shown -- after the probe, so an
--- override set in the meantime is what it names.
---@internal
function M.report()
  local name = require("sandbox").resolve_engine_name()
  -- An engine named in `setup` is the config's; otherwise it was detected (the first installed engine that answers).
  local source = require("sandbox.config").engine_named and "config" or "detected"
  local project_engine, project_invalid = require("sandbox.util.project_config").read_engine_override()
  if vim.g.sandbox_engine then
    source = "session override (:Sandbox engine set)"
  elseif project_engine then
    source = ".sandboxrc"
  elseif project_invalid then
    -- ERR-10: distinguish "the file has nothing to say" from "the file says
    -- something invalid, and it was ignored" -- the latter must not be
    -- reported as if it were the former.
    source = source .. " (ignoring invalid 'engine=' in .sandboxrc)"
  end
  notify.info("Active engine: " .. tostring(name) .. " (" .. source .. ")")
end

return M
