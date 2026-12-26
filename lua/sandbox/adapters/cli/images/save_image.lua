---@module 'sandbox.adapters.cli.images.save_image'
--- CLI Adapter (docker, podman, nerdctl): Function to export an image to a tarball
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

  --- Save (export) an image to a tarball on disk
  --- @param image string: image ID or repository:tag
  --- @param path string: destination tarball path
  --- @param on_done? fun(ok: boolean, err: string|nil) Optional: when given, runs asynchronously (with a
  ---        progress indicator) and delivers exactly the values the synchronous form returns.
  --- @return boolean ok, string|nil err
  function M.save_image(image, path, on_done)
    return run_argv.captured(
      { bin, "save", "-o", path, image },
      run_argv.ok_or_err,
      on_done,
      { sync_timeout_ms = run_argv.TRANSFER_TIMEOUT_MS }
    )
  end

  return M
end

return Shared
