---@module 'sandbox.adapters.podman.images.list_images'
--- Podman Adapter: List images

local run_argv = require("sandbox.util.run_argv")
local decode = require("sandbox.util.json")

local M = {}

--- List all local podman images
--- @param on_done? fun(images: table[]|nil, err: string|nil) Optional: when given, runs asynchronously (with a
---        progress indicator) and delivers exactly the values the synchronous form returns.
--- @param opts? Sandbox.ExecOpts Only meaningful with `on_done`.
--- @return table[]|nil images, string|nil err
function M.list_images(on_done, opts)
  local function finish(ok, output)
    if not ok then
      return nil, output
    end

    local decode_ok, result = decode(output)
    if not decode_ok or type(result) ~= "table" then
      return nil, "invalid image JSON output"
    end

    return result, nil
  end

  return run_argv.captured(
    { "podman", "images", "--format", "json" },
    finish,
    on_done,
    vim.tbl_extend("force", opts or {}, { stdout_only = true })
  )
end

return M
