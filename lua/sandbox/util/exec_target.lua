---@module 'sandbox.util.exec_target'
--- Where `container exec` / `exec-once` open their terminal session. By default a vertical split
--- with a plain terminal job (every adapter's own code). With `exec_target = "terminal"` the same
--- `<engine> exec -it ...` argv becomes the job of a terminal.nvim terminal named after the
--- container, so the session can be hidden and toggled back, survives a layout change and shows
--- up in terminal.nvim's list, status and sessions.
---
--- terminal.nvim is a soft dependency: asked only when the option is set, and a missing or older
--- one is reported once and the split is used instead.

local M = {}

local warned = false

--- `base`, or `base (2)`, `base (3)` while a buffer of that name is still open.
---@param base string
---@return string
function M.free_name(base)
  local name, n = base, 1
  while vim.fn.bufexists(name) == 1 do
    n = n + 1
    name = ("%s (%d)"):format(base, n)
  end
  return name
end

--- The name of a new exec session's split buffer: `sandbox://exec/<id>`, or `... (2)`, `... (3)` while a session
--- on the same container is still open. Every session had the same name, so a second `exec` on a container raised
--- E95 and reported a failed exec although its shell had started.
---@param container_id string
---@return string
function M.buffer_name(container_id)
  return M.free_name("sandbox://exec/" .. container_id)
end

--- `sandbox:<container>`, or `... (2)`, `... (3)` while a terminal of that name still runs: `terminal.run` puts a new
--- direct job in the place of the terminal of its name, which ended the session that was running there.
---@param terminal table
---@param container_id string
---@return string
local function terminal_name(terminal, container_id)
  local running = {}
  if type(terminal.list) == "function" then
    local ok, handles = pcall(terminal.list)
    for _, h in ipairs(ok and type(handles) == "table" and handles or {}) do
      if not h.exited then
        running[h.name] = true
      end
    end
  end
  local base = "sandbox:" .. container_id
  local name, n = base, 1
  while running[name] do
    n = n + 1
    name = ("%s (%d)"):format(base, n)
  end
  return name
end

--- Hand `args` to terminal.nvim when the option asks for it.
---@param args string[] The full argv, e.g. `{ "docker", "exec", "-it", id, "sh" }`
---@param container_id string
---@return boolean handled # false: the caller opens its split as before
function M.open(args, container_id)
  if require("sandbox.config").options.exec_target ~= "terminal" then
    return false
  end
  local loaded, terminal = pcall(require, "terminal")
  if not loaded or type(terminal.run) ~= "function" then
    if not warned then
      warned = true
      require("sandbox.notify").warn('exec_target = "terminal" needs terminal.nvim; using a split')
    end
    return false
  end
  local started, err = terminal.run(require("sandbox.util.start_argv")(args), {
    direct = true,
    name = terminal_name(terminal, container_id),
    close = "never",
  })
  if started == false then
    require("sandbox.notify").warn(
      ("terminal.nvim could not open the session: %s"):format(require("sandbox.util.start_text").text(err))
    )
    return false
  end
  return true
end

return M
