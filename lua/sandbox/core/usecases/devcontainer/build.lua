---@module 'sandbox.core.usecases.devcontainer.build'
--- Build (or pull) a devcontainer's image and start a container from it,
--- mounting the workspace and keeping it alive with `sleep infinity` --
--- matching VS Code's own devcontainer CLI, which overrides the command the
--- same way for images with no long-running default CMD.
---@description
--- Scope: supports `image`, `build.dockerfile`, and `dockerComposeFile` +
--- `service` (delegated to the ComposeEngine's `up`). No devcontainer
--- "features", lifecycle commands (postCreateCommand, ...), or remoteUser
--- support yet.

local run_argv = require("sandbox.util.run_argv")

---@internal
--- devcontainer.json is external input (a checked-out repository's file,
--- not just the user's own typo), and JSONC `null` decodes to `vim.NIL`
--- (truthy userdata) rather than Lua `nil` -- an `or` default does not catch
--- it. Reject anything that is not a genuine string before it is
--- concatenated into a path or shell argument.
--- @param v any
--- @return string|nil
local function safe_string(v)
  if v == vim.NIL or type(v) ~= "string" then
    return nil
  end
  return v
end

---@internal
--- Fill in the variables a devcontainer.json may use: `${localWorkspaceFolder}`, `${containerWorkspaceFolder}`, their
--- `...Basename` forms and `${localEnv:NAME}` / `${localEnv:NAME:default}`. Any other one is left as written.
--- @param text string
--- @param vars table<string, string>
--- @return string
local function substitute(text, vars)
  return (
    text:gsub("%${([^}]*)}", function(var)
      local env, default = var:match("^localEnv:([^:]+):?(.*)$")
      if env then
        return vim.env[env] or default
      end
      return vars[var] -- nil keeps the text
    end)
  )
end

---@internal
--- A path of the devcontainer.json, relative to the directory of that file. `${localWorkspaceFolder}/docker` is
--- absolute once it is filled in, and stays as it is.
--- @param dir string
--- @param path string
--- @return string
local function resolve(dir, path)
  if path:find("^/") or path:find("^%a:[/\\]") then
    return path
  end
  return dir .. "/" .. path
end

---@internal
--- The tag for the image of the container `name`. The name comes from a directory, and an image name is stricter than a
--- container's: lower case only, no separator at its end and no mixed run of them (`x-My_App_` gives `x-my_app`).
--- @param name string
--- @return string
local function image_tag_for(name)
  return (name:lower():gsub("[_.-][_.-]+", "-"):gsub("[_.-]+$", ""))
end

--- @param engine table active ContainerEngine
--- @param compose_engine table active ComposeEngine
--- @param engine_name string "docker"|"podman"|"nerdctl" (raw CLI binary name)
--- @param config table parsed devcontainer.json (see util/devcontainer_file.lua)
--- @param workspace_dir string absolute path to the project root
--- @param container_name string name to give the created container
--- @param on_done fun(ok: boolean, result: string|nil)
--- @param config_dir string|nil directory of the devcontainer.json, which its paths are relative to;
---        `<workspace_dir>/.devcontainer` when omitted
return function(engine, compose_engine, engine_name, config, workspace_dir, container_name, on_done, config_dir)
  if type(config) ~= "table" then
    on_done(false, "invalid devcontainer config: not a table")
    return
  end

  config_dir = config_dir or (workspace_dir .. "/.devcontainer")

  local vars = {
    localWorkspaceFolder = workspace_dir,
    localWorkspaceFolderBasename = vim.fs.basename(workspace_dir),
  }
  --- @param v any
  --- @return string|nil
  local function text_of(v)
    local text = safe_string(v)
    return text and substitute(text, vars)
  end

  if config.dockerComposeFile then
    local file = config.dockerComposeFile
    if type(file) == "table" then
      file = file[1]
    end
    file = text_of(file)
    if not file then
      on_done(false, "devcontainer.json: dockerComposeFile must be a string (or array of strings)")
      return
    end
    compose_engine.up(resolve(config_dir, file), on_done)
    return
  end

  local workspace_folder = text_of(config.workspaceFolder) or ("/workspaces/" .. vim.fs.basename(workspace_dir))
  vars.containerWorkspaceFolder = workspace_folder
  vars.containerWorkspaceFolderBasename = vim.fs.basename(workspace_folder)

  local function run(image)
    local ports = {}
    for _, p in ipairs(type(config.forwardPorts) == "table" and config.forwardPorts or {}) do
      -- "db:5432" is a port of another container: nothing this one could publish.
      if tostring(p):find("^%d+$") then
        ports[#ports + 1] = tostring(p) .. ":" .. tostring(p)
      end
    end

    local env = {}
    for k, v in pairs(type(config.containerEnv) == "table" and config.containerEnv or {}) do
      if v ~= vim.NIL then
        env[#env + 1] = k .. "=" .. substitute(tostring(v), vars)
      end
    end

    engine.run_container({
      image = image,
      name = container_name,
      ports = ports,
      volumes = { workspace_dir .. ":" .. workspace_folder },
      env = env,
      command = { "sleep", "infinity" },
    }, on_done)
  end

  local build = type(config.build) == "table" and config.build or nil
  local dockerfile_name = build and text_of(build.dockerfile) or nil

  if build and build.dockerfile and not dockerfile_name then
    on_done(false, "devcontainer.json: build.dockerfile must be a string")
  elseif dockerfile_name then
    local build_context = text_of(build.context) or "."
    -- Both are relative to the devcontainer.json, the Dockerfile not to the
    -- context: `"context": ".."` with the Dockerfile beside the json is common.
    local context = resolve(config_dir, build_context)
    local dockerfile = resolve(config_dir, dockerfile_name)
    local tag = image_tag_for(container_name)
    run_argv.run_async_captured({ engine_name, "build", "-f", dockerfile, "-t", tag, context }, function(ok, output)
      if not ok then
        on_done(false, output)
        return
      end
      run(tag)
    end)
  elseif config.image then
    local image = text_of(config.image)
    if not image then
      on_done(false, "devcontainer.json: image must be a string")
      return
    end
    engine.pull_image(image, function(ok, err)
      if not ok then
        on_done(false, err)
        return
      end
      run(image)
    end)
  else
    on_done(false, "devcontainer.json has none of image, build.dockerfile, or dockerComposeFile")
  end
end
