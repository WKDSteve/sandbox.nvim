---@module 'sandbox.ui.compose_logs_view'
--- The logs of a compose project, shown line by line while `compose logs` runs.

local stream_view = require("sandbox.ui.log_stream_view")

--- @param engine table active ComposeEngine implementation
--- @param file string|string[] path to the compose file, or several
--- @param opts { follow?: boolean, on_error: fun(err: string) } `on_error` gets what the CLI wrote to
---        stderr when it failed or could not start (nothing when the user closed the buffer)
--- @return integer bufnr
return function(engine, file, opts)
  local header = opts.follow and "-- following compose logs, press q to stop --"
    or "-- reading compose logs, press q to stop --"

  return stream_view.open(
    "compose-logs",
    { header = header, replace_header = not opts.follow },
    function(append, finish)
      local stopped = false
      local handle = engine.logs_stream(file, { follow = opts.follow }, append, function(code, err)
        if code == 0 then
          finish("-- end of logs --")
          return
        end
        finish(code and ("-- process exited (" .. code .. ") --") or "-- the log command did not start --")
        if not stopped then
          opts.on_error(err or "")
        end
      end)
      return {
        stop = function()
          stopped = true
          handle.stop()
        end,
      }
    end
  )
end
