---@module 'sandbox.bindings.usrcmds.image_commands'
---@brief Image operation handlers (list, pull, remove, prune) using the
--- active container engine (Docker/Podman).
---@description
--- Exported as plain functions rather than registering commands directly, so
--- the "image" sub-namespace of the :Sandbox/:Sbx composer verb
--- (bindings/usrcmds/init.lua) can build typed routes + <Tab> completion
--- around them. Each function's own body is unchanged from before the
--- composer migration; only the registration site moved.

local notify = require("sandbox.notify")
local friendly_error = require("sandbox.util.friendly_error")
local confirm = require("sandbox.util.confirm")
local shown = require("sandbox.util.shown")
local host_path = require("sandbox.util.host_path")
local M = {}

--- List all available images
function M.list()
  local sandbox = require("sandbox")
  local engine = sandbox.get_engine()
  if not engine then
    return
  end

  -- Match the same engine get_engine() actually resolved to (session
  -- override/.sandboxrc/config), not just the static config value -- and
  -- resolve it now, with the engine that runs the list: the answer arrives
  -- later, and an `:Sandbox engine set` in between must not hand docker's
  -- images to the podman view.
  local resolved = sandbox.resolve_engine_name()

  local usecase = require("sandbox.core.usecases.images.list_images")
  -- Asynchronous: the list is a daemon round-trip the editor must not wait
  -- for. `<Tab>` completion calls the same usecase, into a cache.
  local on_answer = require("sandbox.ui.list_actions").on_answer
  usecase(
    engine,
    on_answer("images", function(images, err)
      if not images then
        notify.error("Failed to list images: " .. friendly_error(err), { err = err })
        return
      end

      if err then
        notify.warn("Some images could not be parsed: " .. friendly_error(err), { err = err })
      end

      local view
      if resolved == "docker" or resolved == "nerdctl" then
        -- nerdctl's list_images output is docker-compatible JSON, same view works for both.
        view = require("sandbox.ui.image_list_view_docker")
      elseif resolved == "podman" then
        view = require("sandbox.ui.image_list_view_podman")
      else
        notify.error("Unknown engine: " .. tostring(resolved))
        return
      end

      view(images)
    end)
  )
end

--- Pull a specific image by name. Runs asynchronously so it doesn't block
--- the UI thread; use --buffer (container_commands_buffer.pull) instead if
--- you want to watch the pull progress live.
---@param image string
function M.pull(image)
  if not image or image == "" then
    notify.warn("Usage: :Sandbox image pull <image>")
    return
  end

  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  notify.info("Pulling image " .. image .. "...")
  local usecase = require("sandbox.core.usecases.images.pull_image")
  usecase(engine, image, function(ok, err)
    if not ok then
      notify.error("Failed to pull image " .. image .. ": " .. friendly_error(err), { image = image, err = err })
      return
    end
    notify.info("Image pulled successfully: " .. image)
  end)
end

--- Push a specific image to a remote registry. Runs asynchronously so it
--- doesn't block the UI thread. Requires prior registry authentication
--- (`docker login`/`podman login` on the shell, or :Sandbox registry login).
---@param image string
function M.push(image)
  if not image or image == "" then
    notify.warn("Usage: :Sandbox image push <image>")
    return
  end

  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  notify.info("Pushing image " .. image .. "...")
  local usecase = require("sandbox.core.usecases.images.push_image")
  usecase(engine, image, function(ok, err)
    if not ok then
      notify.error("Failed to push image " .. image .. ": " .. friendly_error(err), { image = image, err = err })
      return
    end
    notify.info("Image pushed successfully: " .. image)
  end)
end

--- Remove a specific image by ID
---@param id string
---@param name? string  shown in the question next to the id; the image is always removed by `id`
function M.remove(id, name)
  if not id or id == "" then
    notify.warn("Usage: :Sandbox image remove <image-id>")
    return
  end

  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  confirm.destructive("Remove image " .. shown.with_id(name, id) .. "?", function()
    local usecase = require("sandbox.core.usecases.images.remove_image")
    usecase(engine, id, function(ok, err)
      if ok then
        notify.info("Image removed successfully: " .. id)
      else
        notify.error("Failed to remove image " .. id .. ": " .. friendly_error(err), { id = id, err = err })
      end
    end)
  end)
end

--- Tag a local image with a new repository:tag
---@param source string
---@param target string
function M.tag(source, target)
  if not source or source == "" or not target or target == "" then
    notify.warn("Usage: :Sandbox image tag <source> <target>")
    return
  end

  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  local usecase = require("sandbox.core.usecases.images.tag_image")
  usecase(engine, source, target, function(ok, err)
    if not ok then
      notify.error(
        "Failed to tag image " .. source .. ": " .. friendly_error(err),
        { source = source, target = target, err = err }
      )
      return
    end

    notify.info("Tagged: " .. source .. " -> " .. target)
  end)
end

--- Save (export) an image to a tarball on disk
---@param image string
---@param path string
---@param opts? { force?: boolean } `force`: overwrite a file that is there without asking
function M.save(image, path, opts)
  if not image or image == "" or not path or path == "" then
    notify.warn("Usage: :Sandbox image save <image> <path>")
    return
  end

  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  path = host_path(path)
  -- Asynchronous with a progress indicator (cancelling it ends the `save`): writing a large image
  -- takes as long as the disk needs, minutes for a multi-GB one.
  local usecase = require("sandbox.core.usecases.images.save_image")
  confirm.overwrite(path, function()
    usecase(engine, image, path, function(ok, err)
      if not ok then
        notify.error(
          "Failed to save image " .. image .. ": " .. friendly_error(err),
          { image = image, path = path, err = err }
        )
        return
      end

      notify.info("Image saved: " .. image .. " -> " .. path)
    end)
  end, opts)
end

--- Load (import) an image from a tarball on disk
---@param path string
function M.load(path)
  if not path or path == "" then
    notify.warn("Usage: :Sandbox image load <path>")
    return
  end

  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  path = host_path(path)
  -- Asynchronous with a progress indicator, like `save`: a load reads the whole tarball.
  local usecase = require("sandbox.core.usecases.images.load_image")
  usecase(engine, path, function(ok, err)
    if not ok then
      notify.error("Failed to load image from " .. path .. ": " .. friendly_error(err), { path = path, err = err })
      return
    end

    notify.info("Image loaded from: " .. path)
  end)
end

--- Show an image's layer history
---@param image string
function M.history(image)
  if not image or image == "" then
    notify.warn("Usage: :Sandbox image history <image>")
    return
  end

  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  local usecase = require("sandbox.core.usecases.images.history_image")
  usecase(engine, image, function(lines, err)
    if not lines then
      notify.error("Failed to get history for " .. image .. ": " .. friendly_error(err), { image = image, err = err })
      return
    end

    local view = require("sandbox.ui.log_view")
    view(lines, "image-history/" .. image)
  end)
end

--- Inspect detailed information about an image
---@param image string
function M.inspect(image)
  if not image or image == "" then
    notify.warn("Usage: :Sandbox image inspect <image>")
    return
  end

  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  local usecase = require("sandbox.core.usecases.images.inspect_image")
  local view = require("sandbox.ui.inspect_view")

  -- pcall guards the call: an engine without inspect_image throws synchronously (the port's stub).
  local ok, err = pcall(usecase, engine, image, function(result)
    view(result, "image-" .. image)
  end)
  if not ok then
    notify.error("Failed to inspect image " .. image .. ": " .. tostring(err), { image = image, err = err })
  end
end

--- Prune (remove) all dangling images
function M.prune()
  local engine = require("sandbox").get_engine()
  if not engine then
    return
  end

  confirm.destructive("Prune all dangling images?", function()
    local usecase = require("sandbox.core.usecases.images.prune_images")
    usecase(engine, function(ok, err)
      if ok then
        notify.info("All dangling images pruned successfully!")
      else
        notify.error("Failed to prune images: " .. friendly_error(err), { err = err })
      end
    end)
  end)
end

return M
