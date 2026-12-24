---@module 'sandbox.health'
--- Healthcheck for sandbox.nvim

local config = require("sandbox.config")
local health = vim.health
local engine_utils = require("sandbox.engine_utils")

local M = {}

---@internal
--- A seam of its own (rather than a bare `pcall(require, "lib.nvim")` inline
--- in `M.check`) so a spec can stub the "absent" case without touching the
--- real module cache: forcing an actual `require` failure through
--- `package.preload` here does not just fail once -- Neovim's Lua loader
--- keeps failing that same module name afterwards even once the trap is
--- removed, poisoning every later test in the same process.
---@return boolean
function M._lib_nvim_installed()
  return pcall(require, "lib.nvim")
end

--- Perform plugin health check
function M.check()
  health.start("sandbox.nvim healthcheck")

  -- docs/installation.md documents lib.nvim as **required** -- every module
  -- requires it directly (only newer, optional submodules are `pcall`ed, LUA-05).
  -- Without it, `require("sandbox")` below throws deep inside an adapter's
  -- own unguarded `require("lib.nvim...")` -- reported here plainly, before
  -- that happens, instead of as a raw "module not found" traceback that
  -- never names lib.nvim as the thing to install.
  if not M._lib_nvim_installed() then
    health.error("lib.nvim is not installed", {
      "Install https://github.com/WKDSteve/lib.nvim -- sandbox.nvim requires it",
    })
    return
  end

  -- The *resolved* engine, not the configured default: a session override or
  -- a project's `.sandboxrc` is what commands actually use, and a healthcheck
  -- reporting the other one answers a question nobody asked.
  local engine = require("sandbox").resolve_engine_name()

  -- Check if engine is set
  if not engine then
    health.error("No container engine configured (nil)", {
      'Set engine = "podman" | "docker" | "nerdctl" in setup()',
    })
    return
  end

  -- Validate engine value
  if engine ~= "podman" and engine ~= "docker" and engine ~= "nerdctl" then
    health.error("Invalid container engine configured: " .. tostring(engine), {
      'engine must be "podman", "docker" or "nerdctl"',
    })
    return
  else
    health.ok("Container engine in use: " .. engine)
  end

  -- Check if engine CLI exists
  if engine_utils.is_executable(engine) then
    health.ok(engine .. " CLI executable found")
  else
    health.error(engine .. " CLI executable not found in PATH", {
      "Install " .. engine .. ", or switch engine to one that is installed",
    })
  end

  -- Being on PATH is not being able to answer, and the difference is the
  -- whole reason this section exists. A stopped Podman VM leaves `podman` on
  -- PATH and every call failing after ~370 ms; from the outside that looks
  -- exactly like a plugin that does nothing.
  if engine_utils.responds(engine) then
    health.ok(engine .. " answers")
  else
    local alternatives = {}
    for _, name in ipairs(engine_utils.installed()) do
      if name ~= engine and engine_utils.responds(name) then
        alternatives[#alternatives + 1] = name
      end
    end
    if #alternatives > 0 then
      health.error(engine .. " does not answer -- every command will fail", {
        "These do answer: " .. table.concat(alternatives, ", ") .. ".",
        "`:Sandbox engine set "
          .. alternatives[1]
          .. "` for this session, or "
          .. '`engine = "'
          .. alternatives[1]
          .. '"` in setup to make it permanent.',
      })
    else
      health.error(engine .. " does not answer -- is its daemon running?", {
        "Start it, then `:Sandbox engine reset` so the answer is asked again.",
      })
    end
  end

  -- ERR-50: an unknown config key (a typo like `lits_size`, or a misspelled
  -- `menu.enalbe`) is dropped in `sandbox.config.sanitize` before the merge,
  -- rather than sitting in `M.options` as a dead field -- surfaced here
  -- since `setup()` runs long before `:checkhealth` does and nothing at the
  -- point of use could otherwise say a key was rejected at all.
  for _, issue in ipairs(config.issues) do
    health.warn("sandbox.setup(): " .. issue)
  end

  -- ERR-22: an invalid single config value must degrade to its default
  -- (setup_autorefresh treats a non-number the same as the nil default: no
  -- timer armed) rather than aborting the whole plugin -- and be surfaced
  -- here, since nothing at the point of use would otherwise say which key
  -- was responsible.
  local refresh_interval = config.options.refresh_interval
  if refresh_interval ~= nil and type(refresh_interval) ~= "number" then
    health.warn(
      "refresh_interval is not a number (" .. vim.inspect(refresh_interval) .. ") -- list-view auto-refresh disabled",
      { "Set refresh_interval to a number of milliseconds, or remove it to leave auto-refresh off" }
    )
  end

  -- ERR-22: same shape of bug, same fix, for list_size -- `list_actions
  -- .window_opts()` (the single point every list view reads it through)
  -- degrades anything that is not a positive integer to nil, i.e. Neovim's
  -- own split-size default, instead of reaching `nvim_win_set_width`/
  -- `nvim_win_set_height` with a value they raise on. Surfaced here for the
  -- same reason as refresh_interval above: the degrade site has no way to
  -- say which config key it silently ignored.
  --
  -- Mirrors `window_opts()`'s predicate exactly, including its `size >=
  -- 2^63` clause -- that bound catches `math.huge` (its own floor under
  -- IEEE-754, so `~= math.floor()` never sees it) but also any large-but-
  -- finite double (`1e20`, `2^63` itself, ...): those overflow the int64
  -- `nvim_win_set_width`/`_height` convert into and raise the same "Number
  -- is not integral" error, yet look like a genuine positive integer to
  -- this check otherwise.
  local list_size = config.options.list_size
  if
    list_size ~= nil
    and (type(list_size) ~= "number" or list_size ~= math.floor(list_size) or list_size <= 0 or list_size >= 2 ^ 63)
  then
    health.warn(
      "list_size is not a positive integer (" .. vim.inspect(list_size) .. ") -- using Neovim's default split size",
      { "Set list_size to a positive integer (width for left/right, height for above/below), or remove it" }
    )
  end

  -- WSL availability check (informational, not an error if absent)
  if engine_utils.is_executable("wsl") then
    health.ok("WSL executable found – the `:Sandbox wsl` subcommands are registered")
  else
    health.info("WSL not found in PATH – `:Sandbox wsl` not registered (expected on Linux/macOS)")
  end

  -- The hover integration can be absent for three unrelated reasons, and none
  -- of them says anything at the point of use: the float simply never opens.
  -- Naming which one is the whole value of reporting it here.
  if config.options.hover == false then
    health.info("Hover integration disabled (opts.hover = false)")
  elseif not pcall(require, "hover.registry") then
    health.info("hover.nvim not installed – image previews unavailable (optional)")
  elseif require("sandbox.hover").registered() then
    health.ok("hover.nvim image preview registered – ask for it with :Hover show")
  else
    health.warn(
      "hover.nvim is installed but does not support request-only contributions, "
        .. "so the image preview was not registered: an engine call costs "
        .. "300-750 ms and would stutter the automatic trigger",
      { "Update hover.nvim" }
    )
  end

  -- gitsuite.nvim: optional courtesy check before a devcontainer build.
  if pcall(require, "gitsuite.features.conflict") then
    health.ok("gitsuite.nvim found – devcontainer builds refuse a working tree with unresolved merge conflicts")
  else
    health.info("gitsuite.nvim not installed – devcontainer builds skip the merge-conflict preflight (optional)")
  end

  -- terminal.nvim: only `exec_target = "terminal"` uses it.
  local terminal_ok, terminal = pcall(require, "terminal")
  if terminal_ok and type(terminal) == "table" and type(terminal.run) == "function" then
    health.ok('terminal.nvim found – exec_target = "terminal" can open sessions in it')
  else
    health.info('terminal.nvim not installed – exec_target = "terminal" falls back to a split (optional)')
  end

  require("lib.nvim.bindings.usercmd.composer").checkhealth("Sandbox")
end

return M
