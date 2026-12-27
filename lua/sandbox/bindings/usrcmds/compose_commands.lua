---@module 'sandbox.bindings.usrcmds.compose_commands'
---@brief Compose orchestration handlers (up/down/restart/ps/logs) scoped to
--- a docker-compose.yml/compose.yml/podman-compose.yml auto-detected in the
--- cwd or an ancestor directory (see util/compose_file.lua).
---@description
--- Unlike container/image/volume/network commands these take no id/name
--- argument -- there is exactly one compose project per detected file, and
--- the file is resolved fresh on every call so switching cwd/buffer picks up
--- a different project automatically.

local notify = require("sandbox.notify")
local friendly_error = require("sandbox.util.friendly_error")
local compose_file = require("sandbox.util.compose_file")
local compose_override = require("sandbox.util.compose_override")
local confirm = require("sandbox.util.confirm")
local M = {}

---@internal
---@return string|nil
local function require_file()
  local file, err = compose_file.find()
  if err then
    notify.warn(err)
    return nil
  end
  if not file then
    notify.warn("No docker-compose.yml/compose.yml/podman-compose.yml found in cwd or an ancestor directory")
    return nil
  end
  return file
end

--- Bring the detected compose project up, detached
function M.up()
  local file = require_file()
  if not file then
    return
  end
  local engine = require("sandbox").get_compose_engine()
  if not engine then
    return
  end

  local usecase = require("sandbox.core.usecases.compose.up")
  usecase(engine, compose_override.with(file), function(ok, err)
    if ok then
      notify.info("Compose project started: " .. file)
    else
      notify.error("Failed to bring compose project up: " .. friendly_error(err), { file = file, err = err })
    end
  end)
end

--- How many service names the question of `down` lists.
local MAX_SERVICES = 10

---@internal
--- The project name and the services of `file` together with its override, which wins.
---@param file string
---@return string|nil name
---@return string[]|nil services
---@return string|nil err
local function declared(file)
  local files = compose_override.with(file)
  if type(files) ~= "table" then
    local services, err = compose_file.services(file)
    return compose_file.project_name(file), services, err
  end
  local services, err
  for _, each in ipairs(files) do
    local names, why = compose_file.services(each)
    err = err or why
    for _, name in ipairs(names or {}) do
      services = services or {}
      if not vim.tbl_contains(services, name) then
        services[#services + 1] = name
      end
    end
  end
  if services then
    table.sort(services)
  end
  return compose_file.project_name(files[1], vim.list_slice(files, 2)), services, err
end

---@internal
--- What `down` is about to do to the project of `file`.
---@param file string
---@param files string|string[]  what is handed to `-f`
---@return string
local function down_question(file, files)
  local name, services = declared(file)
  local lines = { name and ("Take down compose project '%s'?"):format(name) or "Take down this compose project?" }
  vim.list_extend(lines, type(files) == "table" and files or { files })

  local containers = "its containers"
  if services and #services > 0 then
    local shown = table.concat(services, ", ", 1, math.min(#services, MAX_SERVICES))
    if #services > MAX_SERVICES then
      shown = ("%s, … and %d more"):format(shown, #services - MAX_SERVICES)
    end
    containers = "the containers of " .. shown
  end
  lines[#lines + 1] = "Stops and removes " .. containers .. ", and the project's networks. Named volumes stay."
  return table.concat(lines, "\n")
end

--- Stop and remove the detected compose project, after asking.
---@param opts? { force?: boolean } `force`: do not ask (`:Sandbox! compose down`)
function M.down(opts)
  local file = require_file()
  if not file then
    return
  end
  local engine = require("sandbox").get_compose_engine()
  if not engine then
    return
  end

  -- Once: the dialog answers later, and `COMPOSE_FILE` of another cwd must not replace what it named.
  local files = compose_override.with(file)
  confirm.destructive(down_question(file, files), function()
    local usecase = require("sandbox.core.usecases.compose.down")
    usecase(engine, files, function(ok, err)
      if ok then
        notify.info("Compose project stopped: " .. file)
      else
        notify.error("Failed to bring compose project down: " .. friendly_error(err), { file = file, err = err })
      end
    end)
  end, {
    force = opts and opts.force == true,
    no_ui = "Compose project not taken down: nobody to ask. `:Sandbox! compose down` does it without a question",
  })
end

--- Restart the detected compose project
function M.restart()
  local file = require_file()
  if not file then
    return
  end
  local engine = require("sandbox").get_compose_engine()
  if not engine then
    return
  end

  local usecase = require("sandbox.core.usecases.compose.restart")
  usecase(engine, compose_override.with(file), function(ok, err)
    if ok then
      notify.info("Compose project restarted: " .. file)
    else
      notify.error("Failed to restart compose project: " .. friendly_error(err), { file = file, err = err })
    end
  end)
end

--- List services in the detected compose project
function M.ps()
  local file = require_file()
  if not file then
    return
  end
  local engine = require("sandbox").get_compose_engine()
  if not engine then
    return
  end

  local usecase = require("sandbox.core.usecases.compose.ps")
  usecase(engine, compose_override.with(file), function(lines, err)
    if not lines then
      notify.error("Failed to list compose services: " .. friendly_error(err), { file = file, err = err })
      return
    end

    local view = require("sandbox.ui.log_view")
    view(lines, "compose-ps")
  end)
end

--- List the services *declared* in the detected compose file -- a static
--- read of the YAML itself, no engine call. Complements `ps`, which asks
--- the engine what is actually running right now; this works even when
--- the project has never been brought up, or the engine is not installed.
function M.services()
  local file = require_file()
  if not file then
    return
  end

  local _, names, err = declared(file)
  if not names then
    notify.error("Failed to read services from compose file: " .. tostring(err), { file = file, err = err })
    return
  end
  if #names == 0 then
    notify.warn("No services declared in " .. file)
    return
  end

  local view = require("sandbox.ui.log_view")
  view(names, "compose-services")
end

--- Show the logs of the detected compose project, line by line as they come
---@param follow? boolean # keep following new lines until the buffer is closed
function M.logs(follow)
  local file = require_file()
  if not file then
    return
  end
  local engine = require("sandbox").get_compose_engine()
  if not engine then
    return
  end

  require("sandbox.ui.compose_logs_view")(engine, compose_override.with(file), {
    follow = follow,
    on_error = function(err)
      notify.error("Failed to get compose logs: " .. friendly_error(err), { file = file, err = err })
    end,
  })
end

--- Follow the logs of the detected compose project live (`compose logs -f`)
function M.logs_follow()
  M.logs(true)
end

return M
