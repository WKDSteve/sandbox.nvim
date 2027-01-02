---@module 'sandbox.bindings.usrcmds'
---@brief Registers :Sandbox (and its short alias :Sbx) -- a single
--- lib.nvim.bindings.usercmd.composer verb with ten sub-namespaces (container,
--- image, volume, network, compose, engine, registry, docs, devcontainer, and
--- -- when wsl.exe is reachable -- wsl), e.g. `:Sandbox container list` /
--- `:Sbx image pull <name>`. Replaces the earlier three independent
--- verbs (:Container/:Image/:Wsl): those names were too generic and
--- collided conceptually with unrelated plugins (e.g. an image/png viewer
--- claiming :Image), so every subcommand now hangs off one shared,
--- unambiguous prefix instead.
---@description
--- Breaking change, no compat aliases for the old :Container/:Image/:Wsl
--- verb names. The former "*Buffer" terminal-output variants
--- (ContainerStartBuffer, ImagePullBuffer, ...) are folded into a
--- `--buffer`/`-b` flag on their base subcommand, e.g.
--- `:Sandbox container start <id> --buffer`.
---
--- <container-id>/<image-id>/<distro-name> args complete dynamically against
--- the live engine (docker/podman/wsl). Neovim wants the candidates as a
--- return value, and a list call is a daemon round-trip -- one that never ends
--- on a hung daemon -- so `<Tab>` answers from a cache and never waits: a
--- request for a listing older than `completion_cache_ttl_ms` starts one in the
--- background and offers what is cached until it answers (nothing, before the
--- first answer, or once the cached names are older than five minutes). A late
--- answer only fills the cache: no window, buffer or command line is touched.

local composer = require("lib.nvim.bindings.usercmd.composer")

local container_cmds = require("sandbox.bindings.usrcmds.container_commands")
local container_buffer_cmds = require("sandbox.bindings.usrcmds.container_commands_buffer")
local image_cmds = require("sandbox.bindings.usrcmds.image_commands")
local volume_cmds = require("sandbox.bindings.usrcmds.volume_commands")
local network_cmds = require("sandbox.bindings.usrcmds.network_commands")
local compose_cmds = require("sandbox.bindings.usrcmds.compose_commands")
local wsl_cmds = require("sandbox.bindings.usrcmds.wsl_commands")
local engine_cmds = require("sandbox.bindings.usrcmds.engine_commands")
local registry_cmds = require("sandbox.bindings.usrcmds.registry_commands")
local devcontainer_cmds = require("sandbox.bindings.usrcmds.devcontainer_commands")

local M = {}

-- ── Cached dynamic completion ────────────────────────────────────────────

---How long a completion listing stays cached, in ms.
---@return integer
local function cache_ttl_ms()
  local ok, config = pcall(require, "sandbox.config")
  if not ok then
    return 4000
  end
  local n = (config.options or {}).completion_cache_ttl_ms
  return (type(n) == "number" and n >= 0) and n or 4000
end
---@type table<string, { items: string[], at: integer }>
local list_cache = {}

--- How long a background listing may run before it is killed, in ms.
local LIST_TIMEOUT_MS = 10000

--- Names older than this are not offered any more, in ms: what they name may be long gone.
local STALE_MS = 5 * 60 * 1000

--- The listing running for a cache key, so one is running at a time.
---@type table<string, { at: integer }>
local listing = {}

---@internal
--- Run `fn` with `vim.notify` silenced, and swallow what it raises.
---
--- A misconfigured/unreachable engine makes get_engine()/list_*() call
--- vim.notify(ERROR) as a side effect -- fine on a real invocation, but
--- disruptive when it happens to fire while Neovim is computing <Tab>
--- candidates (getcompletion() surfaces it as a hard error to the caller);
--- completion failures should degrade to "no candidates", not a visible error.
---@param fn fun()
---@return boolean ok
local function quietly(fn)
  local saved_notify = vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(...) end
  local ok = pcall(fn)
  vim.notify = saved_notify
  return ok
end

---@alias Sandbox.ListFetch fun(on_done: fun(items: table[]|nil, err: string|nil), opts: Sandbox.ExecOpts)

---@internal
--- List again in the background, unless the entry of `key` is still fresh or a
--- listing for it is already running. Only the cache is written when it answers.
---@param key string
---@param fetch Sandbox.ListFetch
---@param to_name fun(item: table): string|nil
---@return nil
local function refresh(key, fetch, to_name)
  local now = vim.uv.now()
  local entry = list_cache[key]
  if entry and (now - entry.at) < math.min(cache_ttl_ms(), STALE_MS) then
    return
  end
  -- One that never answered (its parser raised, its pipes stayed open past the kill) is given up after its limit.
  local running = listing[key]
  if running and (now - running.at) <= LIST_TIMEOUT_MS + 1000 then
    return
  end

  local this = { at = now }
  listing[key] = this
  local ok = quietly(function()
    fetch(function(items)
      if listing[key] ~= this then
        return
      end
      listing[key] = nil
      if type(items) ~= "table" then
        return -- failed: the names of the last answer stay
      end
      local names = {}
      for _, item in ipairs(items) do
        local ok_name, name = pcall(to_name, item)
        if ok_name and type(name) == "string" and name ~= "" then
          names[#names + 1] = name
        end
      end
      list_cache[key] = { items = names, at = vim.uv.now() }
      -- `progress = false`: a <Tab> must not paint an indicator.
    end, { progress = false, timeout_ms = LIST_TIMEOUT_MS })
  end)
  if not ok and listing[key] == this then
    listing[key] = nil
  end
end

---@internal
---@param key string|nil
---@return string[]
local function cached(key)
  local entry = key and list_cache[key]
  if not entry or (vim.uv.now() - entry.at) > STALE_MS then
    return {}
  end
  return entry.items
end

---@internal
--- The names of an engine's objects for `<Tab>`, from the cache.
---
--- PERF-46: the cache key must contain every parameter that influences the
--- result -- here which engine answers (`vim.g.sandbox_engine`, the cwd's
--- `.sandboxrc`, the config, detection), so switching engines never offers the
--- other one's names. While detection still has to ask, the probe runs in the
--- background and the listing follows it: there is no engine to name yet.
---@param kind string
---@param usecase string module of the list use case
---@param to_name fun(item: table): string|nil
---@param rows? fun(items: table[]): table[]
---@return string[]
local function engine_names(kind, usecase, to_name, rows)
  local sandbox = require("sandbox")
  local function key()
    local name = sandbox.peek_engine_name()
    return name and (kind .. ":" .. name) or nil
  end

  ---@type Sandbox.ListFetch
  local function fetch(on_done, opts)
    local engine = require("sandbox").get_engine()
    if not engine then
      return on_done(nil)
    end
    require(usecase)(engine, function(items, err)
      if rows and type(items) == "table" then
        items = rows(items)
      end
      on_done(items, err)
    end, opts)
  end

  quietly(function()
    -- Runs at once when the engine is known. Otherwise it waits in line with the commands and the statusline
    -- for the same probe, so it must not raise into them.
    sandbox.when_engine_known(function()
      quietly(function()
        local k = key()
        if k then
          refresh(k, fetch, to_name)
        end
      end)
    end)
  end)
  return cached(key())
end

---@internal
local prefix = require("lib.nvim.bindings.usercmd.prefix")

-- `desc` of a custom type is the line lib.nvim's option float shows for every positional argument
-- of that type that carries no text of its own (one per type, not one per route).
composer.register_type("CONTAINER_ID", {
  desc = "Container name or id (Tab lists the existing ones)",
  validate = function(raw)
    return true, raw, nil
  end,
  complete = function(arg_lead)
    local names = engine_names("containers", "sandbox.core.usecases.containers.list_containers", function(c)
      return c.name
    end)
    return prefix(names, arg_lead)
  end,
})

composer.register_type("IMAGE_ID", {
  desc = "Local image as repository:tag or id (Tab lists them)",
  validate = function(raw)
    return true, raw, nil
  end,
  complete = function(arg_lead)
    local names = engine_names("images", "sandbox.core.usecases.images.list_images", function(img)
      return require("sandbox.util.image_ref")(img.repository, img.tag, img.id)
    end, function(items)
      return require("sandbox.util.image_rows")(items)
    end)
    return prefix(names, arg_lead)
  end,
})

composer.register_type("VOLUME_NAME", {
  desc = "Name of an existing volume (Tab lists them)",
  validate = function(raw)
    return true, raw, nil
  end,
  complete = function(arg_lead)
    local names = engine_names("volumes", "sandbox.core.usecases.volumes.list_volumes", function(v)
      return v.name
    end)
    return prefix(names, arg_lead)
  end,
})

composer.register_type("NETWORK_NAME", {
  desc = "Name of an existing network (Tab lists them)",
  validate = function(raw)
    return true, raw, nil
  end,
  complete = function(arg_lead)
    local names = engine_names("networks", "sandbox.core.usecases.networks.list_networks", function(n)
      return n.name
    end)
    return prefix(names, arg_lead)
  end,
})

composer.register_type("DISTRO_NAME", {
  desc = "Name of a registered WSL distro (Tab lists them)",
  validate = function(raw)
    return true, raw, nil
  end,
  complete = function(arg_lead)
    -- WSL is not a container engine: nothing to detect, one cache entry.
    refresh("distros", function(on_done, opts)
      require("sandbox.core.usecases.wsl.list_distros")(require("sandbox.adapters.wsl.engine"), on_done, opts)
    end, function(d)
      return d.name
    end)
    return prefix(cached("distros"), arg_lead)
  end,
})

local BUFFER_FLAG = {
  {
    name = "buffer",
    short = "b",
    bool = true,
    desc = "Stream the CLI output into a terminal buffer, not a notification",
  },
}

---@internal
---@param ctx table composer Ctx
---@return string[]|nil # nil when no command was given -- what the callers act on
local function command_tail(ctx)
  local out = {}
  if ctx.args.command then
    out[#out + 1] = ctx.args.command
  end
  for _, t in ipairs(ctx.rest) do
    out[#out + 1] = t
  end
  return #out > 0 and out or nil
end

---The working directory for an exec, from a `workdir=` kv.
---
--- `workdir=` rather than a positional: the command tail is free-form (every
--- token after the id is part of what runs inside the container), so a
--- positional could not be told apart from the command itself.
---@internal
---@param ctx table
---@return string|nil
local function exec_workdir(ctx)
  local w = ctx.kv and ctx.kv.workdir
  return (type(w) == "string" and w ~= "") and w or nil
end

---@internal
---@return table[]
local function container_routes()
  return {
    { path = { "container", "list" }, desc = "List all containers", run = container_cmds.list },

    {
      path = { "container", "logs" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      desc = "Show logs of a container",
      run = function(ctx)
        container_cmds.logs(ctx.args.id)
      end,
    },

    {
      path = { "container", "logs-follow" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      desc = "Stream a container's logs live (press q in the buffer to stop)",
      run = function(ctx)
        container_cmds.logs_follow(ctx.args.id)
      end,
    },

    {
      path = { "container", "exec" },
      args = {
        { name = "id", type = "CONTAINER_ID" },
        {
          name = "shell",
          type = "STRING",
          optional = true,
          values = { "sh", "bash", "zsh", "dash" },
          desc = "Shell to start in the container (default: the default_shell option)",
        },
      },
      kv = { { key = "workdir", type = "STRING", desc = "Working directory inside the container" } },
      desc = "Open a shell session inside a running container  [workdir=<path>]",
      run = function(ctx)
        container_cmds.exec(ctx.args.id, ctx.args.shell, exec_workdir(ctx))
      end,
    },

    {
      path = { "container", "exec-once" },
      args = {
        { name = "id", type = "CONTAINER_ID" },
        {
          name = "command",
          type = "STRING",
          optional = true,
          desc = "Command to run in the container, then its arguments (default: sh)",
        },
      },
      kv = { { key = "workdir", type = "STRING", desc = "Working directory inside the container" } },
      desc = "Run a one-off command inside a container (non-interactive)  [workdir=<path>]",
      run = function(ctx)
        container_cmds.exec_once(ctx.args.id, command_tail(ctx), exec_workdir(ctx))
      end,
    },

    {
      path = { "container", "start" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      flags = BUFFER_FLAG,
      desc = "Start a stopped container (--buffer: stream to a terminal buffer)",
      run = function(ctx)
        if ctx.flags.buffer then
          container_buffer_cmds.start(ctx.args.id)
        else
          container_cmds.start(ctx.args.id)
        end
      end,
    },

    {
      path = { "container", "stop" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      flags = BUFFER_FLAG,
      desc = "Stop a running container (--buffer: stream to a terminal buffer)",
      run = function(ctx)
        if ctx.flags.buffer then
          container_buffer_cmds.stop(ctx.args.id)
        else
          container_cmds.stop(ctx.args.id)
        end
      end,
    },

    {
      path = { "container", "kill" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      flags = BUFFER_FLAG,
      desc = "Force kill a container (--buffer: stream to a terminal buffer)",
      run = function(ctx)
        if ctx.flags.buffer then
          container_buffer_cmds.kill(ctx.args.id)
        else
          container_cmds.kill(ctx.args.id)
        end
      end,
    },

    {
      path = { "container", "restart" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      flags = BUFFER_FLAG,
      desc = "Restart a container (--buffer: stream to a terminal buffer)",
      run = function(ctx)
        if ctx.flags.buffer then
          container_buffer_cmds.restart(ctx.args.id)
        else
          container_cmds.restart(ctx.args.id)
        end
      end,
    },

    {
      path = { "container", "pause" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      desc = "Pause a running container's processes",
      run = function(ctx)
        container_cmds.pause(ctx.args.id)
      end,
    },

    {
      path = { "container", "unpause" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      desc = "Resume a paused container's processes",
      run = function(ctx)
        container_cmds.unpause(ctx.args.id)
      end,
    },

    {
      path = { "container", "rename" },
      args = {
        { name = "id", type = "CONTAINER_ID" },
        { name = "new_name", type = "STRING", desc = "New name for the container" },
      },
      desc = "Rename a container",
      run = function(ctx)
        container_cmds.rename(ctx.args.id, ctx.args.new_name)
      end,
    },

    {
      path = { "container", "stats" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      desc = "Show a one-shot resource usage snapshot of a container",
      run = function(ctx)
        container_cmds.stats(ctx.args.id)
      end,
    },

    {
      path = { "container", "top" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      desc = "List the processes running inside a container",
      run = function(ctx)
        container_cmds.top(ctx.args.id)
      end,
    },

    {
      path = { "container", "cp" },
      args = {
        {
          name = "src",
          type = "STRING",
          desc = "Source: host path, or <container>:<path> to copy out of one",
        },
        {
          name = "dest",
          type = "STRING",
          desc = "Destination: host path, or <container>:<path> to copy into one",
        },
      },
      desc = "Copy a file/directory between the host and a container (either side may be <id>:<path>; ! overwrites)",
      bang = true,
      run = function(ctx)
        if ctx.bang then
          container_cmds.cp(ctx.args.src, ctx.args.dest, { force = true })
        else
          container_cmds.cp(ctx.args.src, ctx.args.dest)
        end
      end,
    },

    {
      path = { "container", "run" },
      desc = "Interactively create and start a new container (prompts for image, name, ports, volumes, env)",
      run = function(_ctx)
        container_cmds.run()
      end,
    },

    {
      path = { "container", "remove" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      flags = BUFFER_FLAG,
      desc = "Remove a stopped container (--buffer: stream to a terminal buffer)",
      run = function(ctx)
        if ctx.flags.buffer then
          container_buffer_cmds.remove(ctx.args.id)
        else
          container_cmds.remove(ctx.args.id)
        end
      end,
    },

    {
      path = { "container", "prune" },
      flags = BUFFER_FLAG,
      desc = "Remove all stopped containers (--buffer: stream to a terminal buffer)",
      run = function(ctx)
        if ctx.flags.buffer then
          container_buffer_cmds.prune()
        else
          container_cmds.prune()
        end
      end,
    },

    {
      path = { "container", "inspect" },
      args = { { name = "id", type = "CONTAINER_ID" } },
      desc = "Inspect detailed information about a container",
      run = function(ctx)
        container_cmds.inspect(ctx.args.id)
      end,
    },
  }
end

---@internal
---@return table[]
local function image_routes()
  return {
    { path = { "image", "list" }, desc = "List all local images", run = image_cmds.list },

    {
      path = { "image", "pull" },
      args = { { name = "name", type = "STRING", desc = "Image reference to pull (repository[:tag])" } },
      flags = BUFFER_FLAG,
      desc = "Pull an image (--buffer: stream to a terminal buffer)",
      run = function(ctx)
        if ctx.flags.buffer then
          container_buffer_cmds.pull(ctx.args.name)
        else
          image_cmds.pull(ctx.args.name)
        end
      end,
    },

    {
      path = { "image", "push" },
      args = { { name = "name", type = "STRING", desc = "Local image reference to push (repository[:tag])" } },
      desc = "Push an image to a remote registry",
      run = function(ctx)
        image_cmds.push(ctx.args.name)
      end,
    },

    {
      path = { "image", "tag" },
      args = {
        { name = "source", type = "IMAGE_ID" },
        { name = "target", type = "STRING", desc = "New repository:tag to give the image" },
      },
      desc = "Tag a local image with a new repository:tag",
      run = function(ctx)
        image_cmds.tag(ctx.args.source, ctx.args.target)
      end,
    },

    {
      path = { "image", "build" },
      args = {
        { name = "tag", type = "STRING", desc = "Tag to give the built image (repository[:tag])" },
        {
          name = "path",
          type = "STRING",
          optional = true,
          greedy = true,
          desc = "Build context directory (default: cwd)",
        },
      },
      desc = "Build an image from a Dockerfile/Containerfile (streams to a terminal buffer)",
      run = function(ctx)
        container_buffer_cmds.build(ctx.args.tag, ctx.args.path)
      end,
    },

    {
      path = { "image", "save" },
      args = {
        { name = "image", type = "IMAGE_ID" },
        { name = "path", type = "STRING", greedy = true, desc = "Tarball file to write the image to" },
      },
      desc = "Save (export) an image to a tarball on disk (asks before overwriting; :Sandbox! does not)",
      bang = true,
      run = function(ctx)
        image_cmds.save(ctx.args.image, ctx.args.path, { force = ctx.bang })
      end,
    },

    {
      path = { "image", "load" },
      args = { { name = "path", type = "STRING", greedy = true, desc = "Tarball file to load the image from" } },
      desc = "Load (import) an image from a tarball on disk",
      run = function(ctx)
        image_cmds.load(ctx.args.path)
      end,
    },

    {
      path = { "image", "history" },
      args = { { name = "image", type = "IMAGE_ID" } },
      desc = "Show an image's layer history",
      run = function(ctx)
        image_cmds.history(ctx.args.image)
      end,
    },

    {
      path = { "image", "inspect" },
      args = { { name = "image", type = "IMAGE_ID" } },
      desc = "Inspect detailed information about an image",
      run = function(ctx)
        image_cmds.inspect(ctx.args.image)
      end,
    },

    {
      path = { "image", "remove" },
      args = { { name = "id", type = "IMAGE_ID" } },
      desc = "Remove a local image",
      run = function(ctx)
        image_cmds.remove(ctx.args.id)
      end,
    },

    {
      path = { "image", "prune" },
      flags = BUFFER_FLAG,
      desc = "Remove all dangling images (--buffer: stream to a terminal buffer)",
      run = function(ctx)
        if ctx.flags.buffer then
          container_buffer_cmds.image_prune()
        else
          image_cmds.prune()
        end
      end,
    },
  }
end

---@internal
---@return table[]
local function volume_routes()
  return {
    { path = { "volume", "list" }, desc = "List all local volumes", run = volume_cmds.list },

    {
      path = { "volume", "create" },
      args = { { name = "name", type = "STRING", desc = "Name for the new volume" } },
      desc = "Create a new named volume",
      run = function(ctx)
        volume_cmds.create(ctx.args.name)
      end,
    },

    {
      path = { "volume", "remove" },
      args = { { name = "name", type = "VOLUME_NAME" } },
      desc = "Remove a volume",
      run = function(ctx)
        volume_cmds.remove(ctx.args.name)
      end,
    },

    {
      path = { "volume", "inspect" },
      args = { { name = "name", type = "VOLUME_NAME" } },
      desc = "Inspect detailed information about a volume",
      run = function(ctx)
        volume_cmds.inspect(ctx.args.name)
      end,
    },

    {
      path = { "volume", "prune" },
      desc = "Remove all unused volumes",
      run = function(_ctx)
        volume_cmds.prune()
      end,
    },
  }
end

---@internal
---@return table[]
local function network_routes()
  return {
    { path = { "network", "list" }, desc = "List all local networks", run = network_cmds.list },

    {
      path = { "network", "create" },
      args = { { name = "name", type = "STRING", desc = "Name for the new network" } },
      desc = "Create a new named network",
      run = function(ctx)
        network_cmds.create(ctx.args.name)
      end,
    },

    {
      path = { "network", "remove" },
      args = { { name = "name", type = "NETWORK_NAME" } },
      desc = "Remove a network",
      run = function(ctx)
        network_cmds.remove(ctx.args.name)
      end,
    },

    {
      path = { "network", "inspect" },
      args = { { name = "name", type = "NETWORK_NAME" } },
      desc = "Inspect detailed information about a network",
      run = function(ctx)
        network_cmds.inspect(ctx.args.name)
      end,
    },

    {
      path = { "network", "connect" },
      args = {
        { name = "network", type = "NETWORK_NAME" },
        { name = "id", type = "CONTAINER_ID" },
      },
      desc = "Connect a container to a network",
      run = function(ctx)
        network_cmds.connect(ctx.args.network, ctx.args.id)
      end,
    },

    {
      path = { "network", "disconnect" },
      args = {
        { name = "network", type = "NETWORK_NAME" },
        { name = "id", type = "CONTAINER_ID" },
      },
      desc = "Disconnect a container from a network",
      run = function(ctx)
        network_cmds.disconnect(ctx.args.network, ctx.args.id)
      end,
    },

    {
      path = { "network", "prune" },
      desc = "Remove all unused networks",
      run = function(_ctx)
        network_cmds.prune()
      end,
    },
  }
end

---@internal
---@return table[]
local function compose_routes()
  return {
    {
      path = { "compose", "up" },
      desc = "Start the compose project detected in cwd (detached)",
      run = function(_ctx)
        compose_cmds.up()
      end,
    },

    {
      path = { "compose", "down" },
      desc = "Stop and remove the compose project detected in cwd (asks first; :Sandbox! does not)",
      bang = true,
      run = function(ctx)
        compose_cmds.down({ force = ctx.bang })
      end,
    },

    {
      path = { "compose", "restart" },
      desc = "Restart the compose project detected in cwd",
      run = function(_ctx)
        compose_cmds.restart()
      end,
    },

    {
      path = { "compose", "ps" },
      desc = "List services in the compose project detected in cwd",
      run = function(_ctx)
        compose_cmds.ps()
      end,
    },

    {
      path = { "compose", "services" },
      desc = "List services declared in the compose file (static, no engine call)",
      run = function(_ctx)
        compose_cmds.services()
      end,
    },

    {
      path = { "compose", "logs" },
      desc = "Show logs for the compose project detected in cwd",
      run = function(_ctx)
        compose_cmds.logs()
      end,
    },

    {
      path = { "compose", "logs-follow" },
      desc = "Stream the compose project's logs live (press q in the buffer to stop)",
      run = function(_ctx)
        compose_cmds.logs_follow()
      end,
    },
  }
end

---@internal
---@return table[]
local function wsl_routes()
  return {
    { path = { "wsl", "list" }, desc = "List all registered WSL distributions", run = wsl_cmds.list },

    {
      path = { "wsl", "start" },
      args = { { name = "name", type = "DISTRO_NAME" } },
      desc = "Start a WSL distro",
      run = function(ctx)
        wsl_cmds.start(ctx.args.name)
      end,
    },

    {
      path = { "wsl", "stop" },
      args = { { name = "name", type = "DISTRO_NAME" } },
      desc = "Stop (terminate) a WSL distro",
      run = function(ctx)
        wsl_cmds.stop(ctx.args.name)
      end,
    },

    {
      path = { "wsl", "exec" },
      args = {
        { name = "name", type = "DISTRO_NAME" },
        {
          name = "command",
          type = "STRING",
          optional = true,
          desc = "Command to run in the distro, then its arguments (default: its shell)",
        },
      },
      desc = "Open a shell or run a command inside a WSL distro",
      run = function(ctx)
        wsl_cmds.exec(ctx.args.name, command_tail(ctx))
      end,
    },

    {
      path = { "wsl", "set-default" },
      args = { { name = "name", type = "DISTRO_NAME" } },
      desc = "Set a distro as the WSL default",
      run = function(ctx)
        wsl_cmds.set_default(ctx.args.name)
      end,
    },

    {
      path = { "wsl", "set-version" },
      args = {
        { name = "name", type = "DISTRO_NAME" },
        {
          name = "version",
          type = "STRING",
          values = { "1", "2" },
          desc = "WSL version to convert the distro to",
          enum_desc = { ["1"] = "WSL 1 (translation layer)", ["2"] = "WSL 2 (lightweight VM)" },
        },
      },
      desc = "Toggle a distro between WSL1/WSL2",
      run = function(ctx)
        wsl_cmds.set_version(ctx.args.name, ctx.args.version)
      end,
    },

    {
      path = { "wsl", "export" },
      args = {
        { name = "name", type = "DISTRO_NAME" },
        { name = "path", type = "STRING", greedy = true, desc = "Destination .tar file to write" },
      },
      desc = "Export a distro to a tarball on disk (asks before overwriting; :Sandbox! does not)",
      bang = true,
      run = function(ctx)
        wsl_cmds.export(ctx.args.name, ctx.args.path, { force = ctx.bang })
      end,
    },

    {
      path = { "wsl", "import" },
      args = {
        { name = "name", type = "STRING", desc = "Name for the new distro" },
        { name = "install_path", type = "STRING", desc = "Directory to install the distro's virtual disk into" },
        { name = "tar_path", type = "STRING", desc = ".tar file to import the distro from" },
      },
      desc = "Import a distro from a tarball",
      run = function(ctx)
        wsl_cmds.import(ctx.args.name, ctx.args.install_path, ctx.args.tar_path)
      end,
    },

    {
      path = { "wsl", "shutdown-all" },
      desc = "Shut down the WSL2 VM and all running distros",
      run = function(_ctx)
        wsl_cmds.shutdown_all()
      end,
    },
  }
end

---@internal
---@return table[]
local function engine_routes()
  return {
    {
      path = { "engine", "set" },
      args = {
        {
          name = "name",
          type = "STRING",
          values = { "docker", "podman", "nerdctl" },
          desc = "Container engine to use for the rest of this session",
        },
      },
      desc = "Switch the active engine for this session",
      run = function(ctx)
        engine_cmds.set(ctx.args.name)
      end,
    },

    {
      path = { "engine", "get" },
      desc = "Show the currently active engine and why",
      run = function(_ctx)
        engine_cmds.get()
      end,
    },

    {
      path = { "engine", "reset" },
      desc = "Clear the session engine override, falling back to .sandboxrc/config",
      run = function(_ctx)
        engine_cmds.reset()
      end,
    },
  }
end

local GENERATED_DOCS_PATH = "docs/GENERATED_COMMANDS.md"

---@internal
---@return table[]
local function docs_routes()
  return {
    {
      path = { "docs", "generate" },
      desc = "Regenerate "
        .. GENERATED_DOCS_PATH
        .. " from the live route table, so "
        .. "docs/BINDINGS.md (hand-maintained) can be diffed against it to catch drift",
      run = function(_ctx)
        local notify = require("sandbox.notify")
        local ok, err = composer.document(GENERATED_DOCS_PATH)
        if not ok then
          notify.error("Failed to generate docs: " .. tostring(err))
          return
        end
        notify.info("Generated " .. GENERATED_DOCS_PATH)
      end,
    },
  }
end

---@internal
---@return table[]
local function devcontainer_routes()
  return {
    {
      path = { "devcontainer", "build" },
      desc = "Build/pull a .devcontainer/devcontainer.json's image and start a container from it",
      run = function(_ctx)
        devcontainer_cmds.build()
      end,
    },

    {
      path = { "devcontainer", "attach" },
      desc = "Open a shell in the running devcontainer for the project in cwd",
      run = function(_ctx)
        devcontainer_cmds.attach()
      end,
    },

    {
      path = { "devcontainer", "lazygit" },
      desc = "Open gitsuite.nvim's lazygit for the devcontainer's workspace (optional)",
      run = function(_ctx)
        devcontainer_cmds.lazygit()
      end,
    },
  }
end

---@internal
---@return table[]
local function registry_routes()
  return {
    {
      path = { "registry", "login" },
      args = {
        {
          name = "registry",
          type = "STRING",
          optional = true,
          desc = "Registry host to log in to, e.g. ghcr.io (omit: engine default)",
        },
      },
      desc = "Log in to a registry (prompts for username/password)",
      run = function(ctx)
        registry_cmds.login(ctx.args.registry)
      end,
    },

    {
      path = { "registry", "logout" },
      args = {
        {
          name = "registry",
          type = "STRING",
          optional = true,
          desc = "Registry host to log out of, e.g. ghcr.io (omit: engine default)",
        },
      },
      desc = "Log out of a registry",
      run = function(ctx)
        registry_cmds.logout(ctx.args.registry)
      end,
    },
  }
end

---Routes that never ask the engine: they run at once, not behind its detection.
local NO_ENGINE = { ["compose services"] = true }

---Routes whose words after the first argument are the command to run.
local FREE_TAIL = { ["container exec-once"] = true, ["wsl exec"] = true }

---@internal
--- Run each route of `routes` only once the engine is known.
---
--- Without a pinned engine (`:Sandbox engine set`, `.sandboxrc`, `engine =` in
--- the config) the first `get_engine()` of a session asks the installed
--- engines whether they answer (`podman version`): a process the editor
--- waited for, up to the 3 s probe timeout on a hung daemon -- and every
--- command was that first one in turn. `when_engine_known` asks in the
--- background instead; a command typed while the probe runs joins it rather
--- than starting a second one, and the handler's own `get_engine()` then reads
--- the kept answer. Once the answer is known (or with a pinned engine) the
--- callback runs synchronously, so the route runs exactly as before.
--- `<Tab>` completion is not a route: it answers from its cache (`engine_names`)
--- and asks in the background.
---@param routes table[]
---@return table[] routes changed in place
local function after_engine(routes)
  for _, route in ipairs(routes) do
    local run = route.run
    if type(run) == "function" and not NO_ENGINE[table.concat(route.path, " ")] then
      route.run = function(ctx)
        require("sandbox").when_engine_known(function()
          run(ctx)
        end)
      end
    end
  end
  return routes
end

---Register :Sandbox and its short alias :Sbx (same spec, two command names)
function M.setup()
  local routes = {}
  vim.list_extend(routes, after_engine(container_routes()))
  vim.list_extend(routes, after_engine(image_routes()))
  vim.list_extend(routes, after_engine(volume_routes()))
  vim.list_extend(routes, after_engine(network_routes()))
  vim.list_extend(routes, after_engine(compose_routes()))
  vim.list_extend(routes, engine_routes())
  vim.list_extend(routes, after_engine(registry_routes()))
  vim.list_extend(routes, docs_routes())
  vim.list_extend(routes, after_engine(devcontainer_routes()))

  -- WSL commands operate independently of the container engine and only
  -- make sense where wsl.exe is reachable -- matches the original guard in
  -- wsl_commands.lua, moved here since that file no longer self-registers.
  if wsl_cmds.available() then
    vim.list_extend(routes, wsl_routes())
  end

  -- A word no argument takes is refused instead of dropped: `compose down x` must not take
  -- anything down, and `cp` must not use the first word of a path with blanks.
  for _, route in ipairs(routes) do
    route.strict = not FREE_TAIL[table.concat(route.path, " ")]
  end

  local spec = {
    desc = "sandbox.nvim: container, image, volume, network, compose, and WSL distro operations (Docker/Podman)",
    routes = routes,
    -- `sh -c "echo a b"` and "/my path/x.tar" are one argument each, not cut at their blanks
    quotes = true,
  }

  composer.verb("Sandbox", spec)
  composer.verb("Sbx", spec)
end

return M
