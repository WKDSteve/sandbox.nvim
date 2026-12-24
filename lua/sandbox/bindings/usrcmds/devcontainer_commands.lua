---@module 'sandbox.bindings.usrcmds.devcontainer_commands'
---@brief Build/attach helpers for a `.devcontainer/devcontainer.json` (or
--- `.devcontainer.json`) detected in cwd or an ancestor directory, similar
--- to VS Code's Dev Containers extension.
---@description
--- Scope: supports `image`, `build.dockerfile`, and `dockerComposeFile` +
--- `service`. No devcontainer "features", lifecycle commands
--- (postCreateCommand, ...), or remoteUser support yet. Single-container devcontainers get a predictable
--- container name (`util/devcontainer_name`: the folder's name and a hash of its path) so
--- `attach` can find what `build` created without extra bookkeeping.

local notify = require("sandbox.notify")
local friendly_error = require("sandbox.util.friendly_error")
local M = {}

---@internal
---@return table|nil config, string|nil path
local function load_devcontainer_config()
  local devcontainer_file = require("sandbox.util.devcontainer_file")
  local path = devcontainer_file.find()
  if not path then
    notify.warn("No .devcontainer/devcontainer.json or .devcontainer.json found in cwd or an ancestor directory")
    return nil, nil
  end

  local config, err = devcontainer_file.parse(path)
  if not config then
    notify.error("Failed to parse " .. path .. ": " .. tostring(err), { path = path, err = err })
    return nil, nil
  end

  return config, path
end

---@internal
---@param name string
---@return string
local function whose_is(name)
  return ("The mount of container %s cannot be read, so it may belong to another project: it is left alone"):format(
    name
  )
end

---@internal
---Preflight check (gitsuite.nvim, optional): refuse to bake a mid-merge
---working tree into an image unnoticed. Fails open -- proceeds with
---`run_build()` when gitsuite.nvim is not installed, since this is a
---courtesy check, not a security boundary.
---@param run_build fun()
---@return nil
local function preflight_conflicts(run_build)
  local ok, conflict = pcall(require, "gitsuite.features.conflict")
  if not ok then
    run_build()
    return
  end
  conflict.list(function(count)
    if count > 0 then
      notify.error(
        ("Devcontainer build aborted: %d file%s with unresolved merge conflicts would be baked into the image"):format(
          count,
          count == 1 and "" or "s"
        )
      )
      return
    end
    run_build()
  end)
end

--- Build (or pull) the devcontainer's image and start a container from it.
function M.build()
  local config, path = load_devcontainer_config()
  if not config or not path then
    return
  end

  local sandbox = require("sandbox")
  local engine = sandbox.get_engine()
  local compose_engine = sandbox.get_compose_engine()
  if not engine or not compose_engine then
    return
  end

  -- Read together with the engine: the conflict check below answers later, and the image must not be built with an
  -- engine chosen in the meantime while the container starts on this one.
  local engine_name = sandbox.resolve_engine_name() or "docker"

  local devcontainer_file = require("sandbox.util.devcontainer_file")
  local workspace_dir = devcontainer_file.workspace_dir(path)

  ---@param name string
  local function build(name)
    preflight_conflicts(function()
      notify.info("Building devcontainer...")
      local usecase = require("sandbox.core.usecases.devcontainer.build")
      usecase(engine, compose_engine, engine_name, config, workspace_dir, name, function(ok, result)
        if not ok then
          notify.error("Devcontainer build failed: " .. friendly_error(result), { err = result })
          return
        end
        notify.info("Devcontainer ready. Run :Sandbox devcontainer attach to open a shell.")
      end, vim.fs.dirname(path))
    end)
  end

  local names = require("sandbox.util.devcontainer_name")
  if config.dockerComposeFile then
    build(names.of(workspace_dir)) -- compose names its containers itself
    return
  end

  names.resolve(engine, workspace_dir, function(found)
    if not found.exists then
      if found.unreadable then
        notify.warn(whose_is(found.unreadable))
      end
      build(found.name)
      return
    end
    local function ready()
      notify.info(
        ("Devcontainer ready: this folder already has the container %s. Remove it to build a new one."):format(
          found.name
        )
      )
    end
    if found.running then
      ready()
      return
    end
    require("sandbox.core.usecases.containers.start_container")(engine, found.name, function(ok, err)
      if not ok then
        notify.error(("Failed to start container %s: %s"):format(found.name, friendly_error(err)), { err = err })
        return
      end
      ready()
    end)
  end)
end

--- Exec a shell into the running devcontainer for the project in cwd, in the folder the project is mounted at: the
--- image's own working directory is another one (`/` for most base images).
function M.attach()
  local config, path = load_devcontainer_config()
  if not config or not path then
    return
  end

  if config.dockerComposeFile then
    notify.warn(
      "Compose-based devcontainer: use :Sandbox compose ps to find the service container, "
        .. "then :Sandbox container exec <container-id>"
    )
    return
  end

  local devcontainer_file = require("sandbox.util.devcontainer_file")
  local workspace_dir = devcontainer_file.workspace_dir(path)
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  local _, workspace_folder = require("sandbox.util.devcontainer_vars").of(config, workspace_dir)

  require("sandbox.util.devcontainer_name").resolve(engine, workspace_dir, function(found)
    if found.unreadable then
      notify.error(whose_is(found.unreadable) .. ". Run :Sandbox devcontainer build to make one for this folder.")
      return
    end
    require("sandbox.bindings.usrcmds.container_commands").exec(found.name, nil, workspace_folder)
  end)
end

--- Open gitsuite.nvim's lazygit float for the devcontainer's workspace (GS-27)
--- -- the HOST directory mounted into the container, not a path inside it,
--- since lazygit itself always runs on the host. Optional soft dependency:
--- gitsuite.nvim is never required by sandbox.nvim as a whole.
function M.lazygit()
  local config, path = load_devcontainer_config()
  if not config or not path then
    return
  end

  local devcontainer_file = require("sandbox.util.devcontainer_file")
  local workspace_dir = devcontainer_file.workspace_dir(path)

  local ok, ui = pcall(require, "gitsuite.features.ui")
  if not ok then
    notify.error(
      'gitsuite.nvim is not installed -- install "WKDSteve/gitsuite.nvim" to use :Sandbox devcontainer lazygit'
    )
    return
  end

  ui.lazygit(workspace_dir)
end

return M
