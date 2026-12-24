-- `run_async_captured` hands over stdout and stderr together. A chunk can end in the middle of a line, so
-- joining the chunks as they arrive made one line out of the halves of two ("out-one err-one end").

describe("util.run_argv: a command that writes to both streams", function()
  local run_argv = require("sandbox.util.run_argv")
  local real_system = vim.system

  after_each(function()
    vim.system = real_system
  end)

  ---@param chunks { [1]: "stdout"|"stderr", [2]: string }[] in the order they arrive
  ---@param code? integer
  ---@param opts? table
  ---@return string output
  local function captured(chunks, code, opts)
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.system = function(_, spawn_opts, on_exit)
      for _, chunk in ipairs(chunks) do
        spawn_opts[chunk[1]](nil, chunk[2])
      end
      on_exit({ code = code or 0, signal = 0 })
      return { kill = function() end }
    end
    local output
    run_argv.run_async_captured({ "docker", "logs", "x" }, function(_, out)
      output = out
    end, vim.tbl_extend("force", { progress = false }, opts or {}))
    vim.wait(1000, function()
      return output ~= nil
    end, 5)
    return output
  end

  it("completes a line only with more of its own stream", function()
    assert.are.equal("bar\nfoo end\n", captured({ { "stdout", "foo " }, { "stderr", "bar\n" }, { "stdout", "end\n" } }))
  end)

  it("takes a CR LF torn between two chunks as one line end", function()
    assert.are.equal("bar\nfoo\n", captured({ { "stdout", "foo\r" }, { "stderr", "bar\r\n" }, { "stdout", "\n" } }))
  end)

  it("keeps a character torn between two chunks whole", function()
    assert.are.equal("bar\nä\n", captured({ { "stdout", "\195" }, { "stderr", "bar\n" }, { "stdout", "\164\n" } }))
  end)

  it("keeps an unterminated last line of each stream apart", function()
    assert.are.equal("foo\nbar", captured({ { "stderr", "bar" }, { "stdout", "foo" } }))
    assert.are.equal("bar\nfoo", captured({ { "stdout", "foo" }, { "stderr", "bar\n" } }))
  end)

  it("keeps empty lines", function()
    assert.are.equal("a\n\nb\n\n", captured({ { "stdout", "a\n\n" }, { "stderr", "b\n\n" } }))
  end)

  it("does so for the message of a failed stdout_only command as well", function()
    local chunks = { { "stdout", "half" }, { "stderr", "Error: no such service\n" } }
    assert.are.equal("Error: no such service\nhalf", captured(chunks, 1, { stdout_only = true }))
  end)

  it("leaves UTF-16 (wsl.exe) in the order it came", function()
    local chunks = { { "stdout", "a\0\n\0" }, { "stderr", "b\0\n\0" } }
    assert.are.equal("a\0\n\0b\0\n\0", captured(chunks, 1))
  end)
end)

describe("container logs of a process that writes half lines to both streams @spawn", function()
  if vim.fn.has("win32") == 1 then
    return
  end

  local dir, saved_path

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    saved_path = vim.env.PATH
    vim.env.PATH = dir .. ":" .. saved_path
  end)

  after_each(function()
    vim.env.PATH = saved_path
    vim.fn.delete(dir, "rf")
  end)

  for _, engine in ipairs({ "docker", "podman", "nerdctl" }) do
    it(engine .. ": no line is made of both", function()
      local bin = dir .. "/" .. engine
      vim.fn.writefile({
        "#!/bin/sh",
        "printf 'out-one '",
        "sleep 0.2",
        "printf 'err-one ' >&2",
        "sleep 0.2",
        "printf 'end\\n'",
        "sleep 0.2",
        "printf 'end\\n' >&2",
      }, bin)
      vim.fn.setfperm(bin, "rwxr-xr-x")

      local lines
      require("sandbox.adapters." .. engine .. ".containers.get_logs").get_logs("x", function(got)
        lines = got
      end)
      vim.wait(5000, function()
        return lines ~= nil
      end, 10)
      assert.are.same({ "out-one end", "err-one end", "" }, lines)
    end)
  end
end)
