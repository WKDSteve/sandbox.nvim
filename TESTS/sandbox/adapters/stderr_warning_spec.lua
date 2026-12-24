--- A container CLI may write a warning to stderr and still exit 0 (podman's `WARN[0000] ...`, a client/server
--- version note). Whoever parses stdout must not get to see it; the synchronous form never did, the asynchronous
--- one -- the one every command uses -- merged both streams.
---@diagnostic disable: need-check-nil

local WARNING = 'WARN[0000] "/" is not a shared mount, this could cause issues\n'

local real_system = vim.system

--- Every process writes the warning to stderr, then `out` to stdout, and exits 0.
--- @param out string
local function cli_says(out)
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.system = function(_, opts, on_exit)
    if on_exit then
      opts.stderr(nil, WARNING)
      opts.stdout(nil, out)
      on_exit({ code = 0, signal = 0 })
    end
    return { kill = function() end }
  end
end

--- @param engine string
--- @param method string
--- @param ... any arguments before the callback
--- @return any result, any err
local function ask(engine, method, ...)
  local got
  local args = { ... }
  args[#args + 1] = function(result, err)
    got = { result = result, err = err }
  end
  require("sandbox.adapters." .. engine .. ".engine")[method](unpack(args))
  vim.wait(5000, function()
    return got ~= nil
  end, 5)
  assert.is_not_nil(got, method .. " answered")
  return got.result, got.err
end

describe("a warning on stderr with exit 0", function()
  before_each(function()
    require("TESTS.sandbox.helpers.fake_run_argv").reset()
    require("TESTS.sandbox.helpers.fake_run_argv").reload_prefix("sandbox.adapters.")
    require("sandbox.config").options.progress_style = "statusline"
  end)

  after_each(function()
    vim.system = real_system
    package.loaded["sandbox.config"] = nil
    require("TESTS.sandbox.helpers.fake_run_argv").reload_prefix("sandbox.adapters.")
  end)

  it("does not break podman's container list", function()
    cli_says('[{"Id":"abc","Names":["web"],"State":"running","Image":"alpine"}]\n')
    local containers, err = ask("podman", "list_containers")
    assert.is_nil(err)
    assert.are.equal("web", containers[1].name)
  end)

  it("is not reported as a container that could not be parsed", function()
    cli_says('{"ID":"abc","Names":"web","State":"running","Image":"alpine"}\n')
    local containers, err = ask("docker", "list_containers")
    assert.is_nil(err)
    assert.are.equal(1, #containers)
  end)

  it("does not break inspect", function()
    cli_says('[{"Id":"abc"}]\n')
    assert.are.same({ Id = "abc" }, (ask("podman", "inspect_container", "abc")))
  end)

  it("is no line of the stats table", function()
    cli_says("CONTAINER ID   NAME\nabc            web\n")
    assert.are.same({ "CONTAINER ID   NAME", "abc            web", "" }, (ask("docker", "stats_container", "abc")))
  end)

  it("stays in the logs: a container's own stderr arrives there", function()
    cli_says("hello\n")
    assert.are.equal(3, #(ask("docker", "get_logs", "abc")))
  end)
end)
