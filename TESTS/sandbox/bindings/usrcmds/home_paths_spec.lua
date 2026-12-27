-- A `~` at the start of a host path is the home directory, as in every other command line. The engine CLIs and wsl.exe
-- are started without a shell and took it as a folder of that name below the current one: `cp web:/f ~` wrote a file
-- called "~" and `wsl import x ~/wsl x.tar` installed the distro below the project, both reported as done.
-- Nothing is spawned: the engines and use cases are recorders.
---@diagnostic disable: need-check-nil

-- argv as the plugin names it, not the full path it starts: that is planted_program_spec.lua's business
package.loaded["sandbox.util.start_argv"] = nil
package.preload["sandbox.util.start_argv"] = function()
  return function(argv)
    return argv
  end
end

describe("host paths that start with ~", function()
  local calls, saved

  ---@param name string
  local function recorder(name)
    return function(_, ...)
      local args = { ... }
      args[#args] = nil -- the callback
      calls[#calls + 1] = { name, unpack(args) }
    end
  end

  before_each(function()
    calls, saved = {}, {}
    local fakes = {
      ["sandbox"] = {
        get_engine = function()
          return {}
        end,
        resolve_engine_name = function()
          return "docker"
        end,
      },
      ["sandbox.core.usecases.containers.cp_container"] = recorder("cp"),
      ["sandbox.core.usecases.images.save_image"] = recorder("save"),
      ["sandbox.core.usecases.images.load_image"] = recorder("load"),
      ["sandbox.core.usecases.wsl.export_distro"] = recorder("export"),
      ["sandbox.core.usecases.wsl.import_distro"] = recorder("import"),
      ["sandbox.adapters.wsl.engine"] = {},
      ["sandbox.notify"] = { info = function() end, warn = function() end, error = function() end },
    }
    for name, fake in pairs(fakes) do
      saved[name] = package.loaded[name] or false
      package.loaded[name] = fake
    end
    for _, name in ipairs({ "container_commands", "image_commands", "wsl_commands", "container_commands_buffer" }) do
      local module = "sandbox.bindings.usrcmds." .. name
      saved[module] = package.loaded[module] or false
      package.loaded[module] = nil
    end
  end)

  after_each(function()
    for name, value in pairs(saved) do
      package.loaded[name] = value or nil
    end
  end)

  local function home()
    return (vim.uv.os_homedir())
  end

  it("cp, save, load, wsl export and wsl import get the home directory", function()
    local containers = require("sandbox.bindings.usrcmds.container_commands")
    local images = require("sandbox.bindings.usrcmds.image_commands")
    local wsl = require("sandbox.bindings.usrcmds.wsl_commands")

    containers.cp("web:/data/app.db", "~")
    containers.cp("~/seed.sql", "web:/tmp/seed.sql")
    images.save("alpine", "~/alpine.tar")
    images.load("~/alpine.tar")
    wsl.export("Ubuntu", "~/ubuntu.tar")
    wsl.import("Copy", "~/wsl/copy", "~/ubuntu.tar")

    assert.are.same({
      { "cp", "web:/data/app.db", home() },
      { "cp", home() .. "/seed.sql", "web:/tmp/seed.sql" },
      { "save", "alpine", home() .. "/alpine.tar" },
      { "load", home() .. "/alpine.tar" },
      { "export", "Ubuntu", home() .. "/ubuntu.tar" },
      { "import", "Copy", home() .. "/wsl/copy", home() .. "/ubuntu.tar" },
    }, calls)
  end)

  it("leaves a ~ that is not the home directory: inside a container, in a name, ~user", function()
    local containers = require("sandbox.bindings.usrcmds.container_commands")

    containers.cp("web:~/x", "./~/x")
    containers.cp("web:/x", "~other/x")

    assert.are.same({ { "cp", "web:~/x", "./~/x" }, { "cp", "web:/x", "~other/x" } }, calls)
  end)

  it("image build takes its context from the home directory", function()
    local buffer = require("sandbox.bindings.usrcmds.container_commands_buffer")
    local argv
    local real = { cmd = vim.cmd, jobstart = vim.fn.jobstart, termopen = vim.fn.termopen }
    local real_name, real_keys = vim.api.nvim_buf_set_name, vim.api.nvim_feedkeys
    local real_current, real_bo = vim.api.nvim_set_current_buf, vim.bo
    ---@diagnostic disable: duplicate-set-field
    vim.cmd = function() end
    vim.fn.jobstart = function(cmd)
      argv = cmd
      return 1
    end
    vim.fn.termopen = vim.fn.jobstart
    vim.api.nvim_buf_set_name = function() end
    vim.api.nvim_feedkeys = function() end
    vim.api.nvim_set_current_buf = function() end
    vim.bo = setmetatable({}, {
      __index = function()
        return {}
      end,
    })
    local ok, err = pcall(buffer.build, "app:dev", "~/project")
    vim.cmd, vim.fn.jobstart, vim.fn.termopen = real.cmd, real.jobstart, real.termopen
    vim.api.nvim_buf_set_name, vim.api.nvim_feedkeys = real_name, real_keys
    vim.api.nvim_set_current_buf, vim.bo = real_current, real_bo
    ---@diagnostic enable: duplicate-set-field
    assert(ok, err)
    assert.are.same({ "docker", "build", "-t", "app:dev", home() .. "/project" }, argv)
  end)
end)
