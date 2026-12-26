---@module 'sandbox.adapters.cli.images.load_image'
--- CLI Adapter (docker, podman, nerdctl): Function to import an image from a tarball
---
--- One definition for every engine that speaks the docker CLI: `new(bin)` returns the functions for
--- the binary `bin`. The per-engine module of the same name calls it
--- (`sandbox.adapters.<engine>.<group>.<verb>`).

local Shared = {}

--- @param bin string the engine's binary (`docker`, `podman`, `nerdctl`)
--- @return table the functions of this module
function Shared.new(bin)
  local run_argv = require("sandbox.util.run_argv")

  local M = {}

  --- Load (import) an image from a tarball on disk
  --- @param path string: tarball path
  --- @param on_done? fun(ok: boolean, err: string|nil) Optional: when given, runs asynchronously (with a
  ---        progress indicator) and delivers exactly the values the synchronous form returns.
  --- @return boolean ok, string|nil err
  function M.load_image(path, on_done)
    return run_argv.captured(
      { bin, "load", "-i", path },
      run_argv.ok_or_err,
      on_done,
      { sync_timeout_ms = run_argv.TRANSFER_TIMEOUT_MS }
    )
  end

  return M
end

return Shared
