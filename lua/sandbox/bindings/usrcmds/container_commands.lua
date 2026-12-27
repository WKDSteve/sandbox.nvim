---@module 'sandbox.bindings.usrcmds.container_commands'
---@brief Container operation handlers (list, logs, exec, start, stop, kill,
--- remove, prune, inspect) using the active container engine (Docker/Podman).
---@description
--- Exported as plain functions rather than registering commands directly, so
--- the "container" sub-namespace of the :Sandbox/:Sbx composer verb
--- (bindings/usrcmds/init.lua) can build typed routes + <Tab> completion
--- around them. Each function's own body is unchanged from before the
--- composer migration; only the registration site moved.

local notify = require("sandbox.notify")
local friendly_error = require("sandbox.util.friendly_error")
local confirm = require("sandbox.util.confirm")
local shown = require("sandbox.util.shown")
local host_path = require("sandbox.util.host_path")
local M = {}

--- List all containers (running and stopped)
function M.list()
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  local usecase = require("sandbox.core.usecases.containers.list_containers")

  -- Asynchronous: the daemon round-trip for this command is long enough to
  -- be felt, so the result arrives through the adapter's optional on_done
  -- rather than blocking the UI thread.
  local on_answer = require("sandbox.ui.list_actions").on_answer
  usecase(
    engine,
    on_answer("containers", function(containers, err)
      if not containers then
        local error_view = require("sandbox.ui.error_view")
        error_view({ "Failed to list containers:", err or "unknown error" })
        return
      end

      if err then
        notify.warn("Some containers could not be parsed: " .. friendly_error(err), { err = err })
      end

      local view = require("sandbox.ui.list_view")
      view(containers)
    end)
  )
end

--- Show logs of a specific container
---@param id string
function M.logs(id)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container logs <container-id>")
    return
  end

  local usecase = require("sandbox.core.usecases.containers.get_container_logs")

  -- Asynchronous: the daemon round-trip for this command is long enough to
  -- be felt, so the result arrives through the adapter's optional on_done
  -- rather than blocking the UI thread.
  usecase(engine, id, function(logs, err)
    if not logs then
      notify.error("Failed to get logs for " .. id .. ": " .. friendly_error(err), { id = id, err = err })
      return
    end

    require("sandbox.ui.log_stream_view").snapshot(id, logs)
  end)
end

--- Stream a container's logs live (`logs -f`) instead of a one-shot
--- snapshot; press `q` in the buffer to stop following.
---@param id string
function M.logs_follow(id)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container logs-follow <container-id>")
    return
  end

  local view = require("sandbox.ui.log_follow_view")
  view(engine, id)
end

--- Open a shell session inside a running container
---@param id string
---@param shell? string
---@param workdir? string  # working directory inside the container (`-w`)
function M.exec(id, shell, workdir)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end
  local usecase = require("sandbox.core.usecases.containers.exec_in_container")

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container exec <container-id> [<shell>] [workdir=<path>]")
    return
  end

  shell = shell or require("sandbox.config").options.default_shell or "sh"

  local ok, err = pcall(usecase, engine, id, { shell }, workdir)
  if not ok then
    notify.error("Failed to exec in container " .. id .. ": " .. tostring(err), { id = id, err = err })
  end
end

--- Execute a one-off command inside a container and show the output.
--- Unlike M.exec, this does not open an interactive shell session.
---@param id string
---@param command string[]|nil
---@param workdir string|nil  # working directory inside the container (`-w`)
function M.exec_once(id, command, workdir)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end
  local usecase = require("sandbox.core.usecases.containers.exec_in_container")

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container exec-once <container-id> [workdir=<path>] [<command>...]")
    return
  end

  if command and vim.tbl_isempty(command) then
    command = nil
  end

  -- Non-interactive, as documented: no `-it`, the command runs and its output stays in the split.
  local ok, err = pcall(usecase, engine, id, command, workdir, { interactive = false })
  if not ok then
    notify.error("Failed to exec in container " .. id .. ": " .. tostring(err), { id = id, err = err })
  end
end

--- Start a stopped container
---@param id string
function M.start(id)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container start <container-id>")
    return
  end

  local usecase = require("sandbox.core.usecases.containers.start_container")
  -- Asynchronous: `start` returns once the container runs, which takes
  -- seconds on a real daemon -- the editor must not wait for it.
  usecase(engine, id, function(ok, err)
    if not ok then
      notify.error("Failed to start container " .. id .. ": " .. friendly_error(err), { id = id, err = err })
      return
    end

    notify.info("Container started successfully: " .. id)
  end)
end

--- Stop a running container
---@param id string
function M.stop(id)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container stop <container-id>")
    return
  end

  local usecase = require("sandbox.core.usecases.containers.stop_container")
  usecase(engine, id, function(ok, err)
    if ok then
      notify.info("Container stopped successfully: " .. id)
    else
      notify.error("Failed to stop container " .. id .. ": " .. friendly_error(err), { id = id, err = err })
    end
  end)
end

--- Force kill a container
---@param id string
---@param name? string  shown in the question next to the id; the container is always killed by `id`
function M.kill(id, name)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container kill <container-id>")
    return
  end

  confirm.destructive("Kill container " .. shown.with_id(name, id) .. "?", function()
    local usecase = require("sandbox.core.usecases.containers.kill_container")
    usecase(engine, id, function(ok, err)
      if ok then
        notify.info("Container killed successfully: " .. id)
      else
        notify.error("Failed to kill container " .. id .. ": " .. friendly_error(err), { id = id, err = err })
      end
    end)
  end)
end

--- Restart a container
---@param id string
function M.restart(id)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container restart <container-id>")
    return
  end

  local usecase = require("sandbox.core.usecases.containers.restart_container")
  usecase(engine, id, function(ok, err)
    if ok then
      notify.info("Container restarted successfully: " .. id)
    else
      notify.error("Failed to restart container " .. id .. ": " .. friendly_error(err), { id = id, err = err })
    end
  end)
end

--- Pause a running container's processes
---@param id string
function M.pause(id)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container pause <container-id>")
    return
  end

  local usecase = require("sandbox.core.usecases.containers.pause_container")
  usecase(engine, id, function(ok, err)
    if ok then
      notify.info("Container paused: " .. id)
    else
      notify.error("Failed to pause container " .. id .. ": " .. friendly_error(err), { id = id, err = err })
    end
  end)
end

--- Resume a paused container's processes
---@param id string
function M.unpause(id)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container unpause <container-id>")
    return
  end

  local usecase = require("sandbox.core.usecases.containers.unpause_container")
  usecase(engine, id, function(ok, err)
    if ok then
      notify.info("Container unpaused: " .. id)
    else
      notify.error("Failed to unpause container " .. id .. ": " .. friendly_error(err), { id = id, err = err })
    end
  end)
end

--- Rename a container
---@param id string
---@param new_name string
function M.rename(id, new_name)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" or not new_name or new_name == "" then
    notify.warn("Usage: :Sandbox container rename <container-id> <new-name>")
    return
  end

  local usecase = require("sandbox.core.usecases.containers.rename_container")
  -- Asynchronous: even a rename is a full daemon round-trip.
  usecase(engine, id, new_name, function(ok, err)
    if not ok then
      notify.error("Failed to rename container " .. id .. ": " .. friendly_error(err), { id = id, err = err })
      return
    end

    notify.info("Container renamed: " .. id .. " -> " .. new_name)
  end)
end

--- Show a one-shot CPU/memory/network/block-IO snapshot of a container
---@param id string
function M.stats(id)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container stats <container-id>")
    return
  end

  local usecase = require("sandbox.core.usecases.containers.stats_container")

  -- Asynchronous: the daemon round-trip for this command is long enough to
  -- be felt, so the result arrives through the adapter's optional on_done
  -- rather than blocking the UI thread.
  usecase(engine, id, function(lines, err)
    if not lines then
      notify.error("Failed to get stats for " .. id .. ": " .. friendly_error(err), { id = id, err = err })
      return
    end

    local view = require("sandbox.ui.log_view")
    view(lines, "stats/" .. id)
  end)
end

--- List the processes running inside a container
---@param id string
function M.top(id)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container top <container-id>")
    return
  end

  local usecase = require("sandbox.core.usecases.containers.top_container")

  -- Asynchronous: the daemon round-trip for this command is long enough to
  -- be felt, so the result arrives through the adapter's optional on_done
  -- rather than blocking the UI thread.
  usecase(engine, id, function(lines, err)
    if not lines then
      notify.error("Failed to get processes for " .. id .. ": " .. friendly_error(err), { id = id, err = err })
      return
    end

    local view = require("sandbox.ui.log_view")
    view(lines, "top/" .. id)
  end)
end

--- Whether `docker cp` reads `path` as one on this machine: absolute, starting with a dot, or without a `:`
--- (which would end the name of a container). `-` is a tar stream.
---@param path string
---@return boolean
local function on_host(path)
  if path == "-" then
    return false
  end
  return path:find(":", 1, true) == nil or path:match("^%a:[/\\]") ~= nil or path:match("^[./\\]") ~= nil
end

--- What a copy out of a container would write over, or nil. A directory as `dest` takes the file under the name
--- it has in the container; `<name>:<dir>/.` pours the content into `dest` itself.
---@param src string
---@param dest string
---@return string|nil
local function replaced_by_cp(src, dest)
  if on_host(src) or not on_host(dest) then
    return nil
  end
  local stat = vim.uv.fs_stat(dest)
  if not stat then
    return nil
  end
  if stat.type ~= "directory" then
    return dest
  end
  local name = src:gsub("^[^:]*:", ""):gsub("[/\\]+$", ""):match("[^/\\]*$")
  if name == "" or name == "." then
    local handle = vim.uv.fs_scandir(dest)
    return (handle and vim.uv.fs_scandir_next(handle)) and dest or nil
  end
  local inside = (dest:gsub("[/\\]+$", "")) .. "/" .. name
  return vim.uv.fs_stat(inside) and inside or nil
end

--- Copy a file or directory between the host and a container. `docker cp` writes over files on this machine
--- without a word, so that is asked first.
---@param src string either a host path or "<container-id>:<path>"
---@param dest string either a host path or "<container-id>:<path>"
---@param opts? { force?: boolean } `force`: overwrite without asking
function M.cp(src, dest, opts)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not src or src == "" or not dest or dest == "" then
    notify.warn("Usage: :Sandbox container cp <src> <dest> (one side may be <container-id>:<path>)")
    return
  end

  src, dest = host_path(src), host_path(dest)
  local usecase = require("sandbox.core.usecases.containers.cp_container")
  local function copy()
    -- Asynchronous: a copy lasts as long as the tree is large.
    usecase(engine, src, dest, function(ok, err)
      if not ok then
        notify.error(
          "Failed to copy " .. src .. " -> " .. dest .. ": " .. friendly_error(err),
          { src = src, dest = dest, err = err }
        )
        return
      end

      notify.info("Copied: " .. src .. " -> " .. dest)
    end)
  end

  local replaced = replaced_by_cp(src, dest)
  if not replaced then
    copy()
    return
  end
  -- Absolute before asking: the answer comes later, maybe after a `:cd`.
  dest = vim.fn.fnamemodify(dest, ":p")
  require("sandbox.util.confirm").overwrite(vim.fn.fnamemodify(replaced, ":p"), copy, opts)
end

--- Interactively create and start a new container: prompts for image, name,
--- port mappings, volume mounts and env vars, then runs it detached.
function M.run()
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  ---@param s string
  ---@return string[]|nil
  local function split_csv(s)
    if not s or s == "" then
      return nil
    end
    -- "8080:80, 443:443": the blank after the comma belongs to neither entry. One at the end is left alone, it can
    -- be part of an env value.
    local entries = {}
    for _, entry in ipairs(vim.split(s, ",", { plain = true })) do
      entry = entry:gsub("^%s+", "")
      if entry ~= "" then
        entries[#entries + 1] = entry
      end
    end
    return entries
  end

  -- kit.form chains one kit.input per field into a single keyed result
  -- table. Image is the only `required` field: <Esc> there aborts the whole
  -- form (on_cancel fires below); <Esc> on the other four just leaves them
  -- blank and moves on, matching vim.ui.input's old callback(nil) behavior.
  -- Image submitted-but-empty (bare <CR>) isn't a form-level concept kit.form
  -- validates mid-flow, so that check happens here in on_submit instead --
  -- the only observable difference from the old chained-kit.input version is
  -- that an empty Image now gets caught after all five fields are asked
  -- rather than immediately.
  local kit = require("ui.kit")

  kit.form({
    fields = {
      { name = "image", label = "Image (e.g. alpine:latest): ", required = true },
      { name = "name", label = "Container name (optional): " },
      { name = "ports", label = "Port mappings, comma-separated host:container (optional): " },
      { name = "volumes", label = "Volume mounts, comma-separated host:container (optional): " },
      { name = "env", label = "Env vars, comma-separated KEY=VALUE (optional): " },
    },
    on_submit = function(values)
      if not values.image or values.image == "" then
        notify.warn("Aborted: no image given")
        return
      end

      ---@type Sandbox.RunOpts
      local opts = {
        image = values.image,
        name = values.name ~= "" and values.name or nil,
        ports = split_csv(values.ports),
        volumes = split_csv(values.volumes),
        env = split_csv(values.env),
      }

      local usecase = require("sandbox.core.usecases.containers.run_container")
      usecase(engine, opts, function(ok, result)
        if ok then
          notify.info("Container started: " .. (result or opts.name or opts.image))
        else
          notify.error("Failed to run container: " .. friendly_error(result), { opts = opts, err = result })
        end
      end)
    end,
    -- Without a reason: the form does not say which field it was cancelled on.
    on_cancel = function()
      notify.warn("Aborted")
    end,
  })
end

--- Remove a container (must be stopped first)
---@param id string
---@param name? string  shown in the question next to the id; the container is always removed by `id`
function M.remove(id, name)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container remove <container-id>")
    return
  end

  confirm.destructive("Remove container " .. shown.with_id(name, id) .. "?", function()
    local usecase = require("sandbox.core.usecases.containers.remove_container")
    usecase(engine, id, function(ok, err)
      if ok then
        notify.info("Container removed successfully: " .. id)
      else
        notify.error(
          "Failed to remove container " .. id .. ": " .. friendly_error(err) .. "\nIs it stopped?",
          { id = id, err = err }
        )
      end
    end)
  end)
end

--- Remove all stopped containers
function M.prune()
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  confirm.destructive("Prune all stopped containers?", function()
    local usecase = require("sandbox.core.usecases.containers.prune_containers")
    usecase(engine, function(ok, err)
      if ok then
        notify.info("All stopped containers pruned successfully!")
      else
        notify.error("Failed to prune containers: " .. friendly_error(err), { err = err })
      end
    end)
  end)
end

--- Inspect detailed information about a container
---@param id string
function M.inspect(id)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end
  local usecase = require("sandbox.core.usecases.containers.inspect_container")
  local view = require("sandbox.ui.inspect_view")

  if not id or id == "" then
    notify.warn("Usage: :Sandbox container inspect <container-id>")
    return
  end

  -- Asynchronous: the daemon round-trip for this command is long enough to
  -- be felt, so the result arrives through the adapter's optional on_done
  -- rather than blocking the UI thread.
  --
  -- The pcall stays: it guarded against the engine table not implementing the
  -- method at all (the port's `error(...)` stubs), which is a synchronous
  -- throw at call time and still is.
  local ok, spawn_err = pcall(usecase, engine, id, function(result)
    view(result, id)
  end)
  if not ok then
    notify.error("Failed to inspect container " .. id .. ": " .. tostring(spawn_err), { id = id, err = spawn_err })
    return
  end
end

return M
