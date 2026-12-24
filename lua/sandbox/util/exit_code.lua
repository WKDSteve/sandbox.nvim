---@module 'sandbox.util.exit_code'
--- The exit code of a finished `vim.system` process. libuv reports a process that a signal ended (the OOM
--- killer, a crash) as code 0 plus the signal, which reads as success: that is 128 + signal here, as in a shell.

---@param res { code: integer, signal?: integer }
---@return integer
return function(res)
  local signal = res.signal or 0
  if res.code == 0 and signal ~= 0 then
    return 128 + signal
  end
  return res.code
end
