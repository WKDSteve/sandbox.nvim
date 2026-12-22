---@module 'sandbox.ui.log_follow_view'
--- Stream a container's logs live into a scratch buffer (`logs -f`) instead
--- of a one-shot snapshot. Press `q` to stop following and close the buffer;
--- the underlying process is also killed automatically if the buffer is
--- wiped some other way (see `sandbox.ui.log_stream_view`).

--- @param engine table active ContainerEngine implementation
--- @param container_id string
return function(engine, container_id)
  require("sandbox.ui.log_stream_view").open(
    container_id,
    { header = "-- following logs, press q to stop --" },
    function(append, finish)
      return engine.follow_logs(container_id, function(line)
        append({ line })
      end, function(code)
        finish(code and code ~= 0 and ("-- process exited (" .. code .. ") --") or nil)
      end)
    end
  )
end
