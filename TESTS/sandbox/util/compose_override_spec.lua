-- With `-f` `docker compose` loads no override file by itself: every `:Sandbox compose` call that names the found
-- file has to name its override too, or `up` recreates the containers without what the override adds (volumes,
-- ports) and `down`'s question leaves services out. Nothing is spawned: `run_argv` and `stream_lines` are faked.
---@diagnostic disable: need-check-nil

local compose_override = require("sandbox.util.compose_override")

--- Run `fn(dir)` with the cwd inside a fresh scratch directory holding `files` (name -> lines).
---@param files table<string, string[]>
---@param fn fun(dir: string)
local function project(files, fn)
  local dir = vim.fs.normalize(vim.fn.tempname())
  vim.fn.mkdir(dir, "p")
  for name, lines in pairs(files) do
    vim.fn.writefile(lines, dir .. "/" .. name)
  end
  local previous = vim.fn.getcwd()
  vim.cmd("cd " .. vim.fn.fnameescape(dir))
  local ok, err = pcall(fn, vim.fs.normalize(vim.fn.getcwd()))
  vim.cmd("cd " .. vim.fn.fnameescape(previous))
  vim.fn.delete(dir, "rf")
  assert(ok, err)
end

local BASE = { "services:", "  web:", "    image: alpine" }
local OVERRIDE = { "name: shop", "services:", "  db:", "    image: alpine" }

describe("compose override files", function()
  local saved = {}
  local argvs, question

  before_each(function()
    argvs, question = {}, nil
    local fakes = {
      ["sandbox.util.run_argv"] = {
        run_async_captured = function(cmd, on_done)
          argvs[#argvs + 1] = cmd
          on_done(true, "", 0)
        end,
        captured = function(cmd, finish, on_done)
          argvs[#argvs + 1] = cmd
          on_done(finish(true, ""))
        end,
      },
      ["sandbox.util.confirm"] = {
        destructive = function(prompt, on_confirm)
          question = prompt
          on_confirm()
        end,
      },
      ["sandbox.notify"] = { info = function() end, warn = function() end, error = function() end },
      ["sandbox.util.stream_lines"] = function(cmd)
        argvs[#argvs + 1] = cmd
        return { stop = function() end }
      end,
      ["sandbox.ui.log_view"] = function() end,
    }
    local reload = {
      "sandbox.adapters.cli.compose.up",
      "sandbox.adapters.cli.compose.down",
      "sandbox.adapters.cli.compose.restart",
      "sandbox.adapters.cli.compose.ps",
      "sandbox.adapters.cli.compose.logs",
      "sandbox.bindings.usrcmds.compose_commands",
    }
    for name, fake in pairs(fakes) do
      saved[name] = package.loaded[name] or false
      package.loaded[name] = fake
    end
    for _, name in ipairs(reload) do
      saved[name] = package.loaded[name] or false
      package.loaded[name] = nil
    end
    saved.sandbox = package.loaded["sandbox"] or false
    package.loaded["sandbox"] = {
      get_compose_engine = function()
        return {
          up = require("sandbox.adapters.cli.compose.up").new("docker").up,
          down = require("sandbox.adapters.cli.compose.down").new("docker").down,
          restart = require("sandbox.adapters.cli.compose.restart").new("docker").restart,
          ps = require("sandbox.adapters.cli.compose.ps").new("docker").ps,
          logs_stream = require("sandbox.adapters.cli.compose.logs").new("docker").logs_stream,
        }
      end,
    }
  end)

  after_each(function()
    for name, value in pairs(saved) do
      package.loaded[name] = value or nil
    end
    saved = {}
  end)

  it("every subcommand names the override beside the file", function()
    project({ ["compose.yaml"] = BASE, ["compose.override.yaml"] = OVERRIDE }, function(dir)
      local commands = require("sandbox.bindings.usrcmds.compose_commands")
      commands.up()
      commands.restart()
      commands.ps()
      commands.down()
      local files = { "docker", "compose", "-f", dir .. "/compose.yaml", "-f", dir .. "/compose.override.yaml" }
      local want = {}
      for _, tail in ipairs({ { "up", "-d" }, { "restart" }, { "ps" }, { "down" } }) do
        want[#want + 1] = vim.list_extend(vim.list_extend({}, files), tail)
      end
      assert.are.same(want, argvs)
      -- the question is about the project compose will take down
      assert.is_truthy(question:find("'shop'", 1, true), question)
      assert.is_truthy(question:find("db, web", 1, true), question)
    end)
  end)

  it("also for the logs, and for an override of another spelling", function()
    project({ ["docker-compose.yml"] = BASE, ["docker-compose.override.yml"] = OVERRIDE }, function(dir)
      local engine = package.loaded["sandbox"].get_compose_engine()
      local target = compose_override.with(dir .. "/docker-compose.yml")
      engine.logs_stream(target, { follow = true }, function() end, function() end)
      assert.are.same({
        "docker",
        "compose",
        "-f",
        dir .. "/docker-compose.yml",
        "-f",
        dir .. "/docker-compose.override.yml",
        "logs",
        "-f",
      }, argvs[1])
    end)
  end)

  it("leaves a file without an override alone, and podman-compose's own files", function()
    project({ ["compose.yaml"] = BASE }, function(dir)
      assert.are.equal(dir .. "/compose.yaml", compose_override.with(dir .. "/compose.yaml"))
    end)
    project({ ["podman-compose.yml"] = BASE, ["compose.override.yml"] = OVERRIDE }, function(dir)
      assert.are.equal(dir .. "/podman-compose.yml", compose_override.with(dir .. "/podman-compose.yml"))
    end)
  end)
end)
