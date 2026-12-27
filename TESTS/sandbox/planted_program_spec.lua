-- A program this plugin starts is never a file of the current folder: every argv goes through
-- `sandbox.util.start_argv`, which hands it to `lib.nvim.cross.executable.argv` where lib.nvim has that. Fakes only,
-- no engine, shell or terminal is started.

---@param H table
return function(H)
  local LIB = "lib.nvim.cross.executable"
  local HELPER = "sandbox.util.start_argv"
  -- other specs stand a helper in that changes nothing: this one asks the real one
  local stood_in, stand_in = package.loaded[HELPER], package.preload[HELPER]
  package.loaded[HELPER], package.preload[HELPER] = nil, nil
  local real = require(LIB)
  local engine_utils = require("sandbox.engine_utils")
  local saved = {
    lib = package.loaded[LIB],
    system = vim.system,
    jobstart = vim.fn.jobstart,
    is_executable = engine_utils.is_executable,
    terminal = package.loaded.terminal,
  }
  local options = require("sandbox.config").options
  local exec_target = options.exec_target

  -- a lib.nvim with `argv`: every program gets a folder in front, which shows that the start went through it
  local with_argv = setmetatable({
    argv = function(argv)
      local out = vim.deepcopy(argv)
      out[1] = "X:/of-path/" .. out[1]
      return out
    end,
  }, { __index = real })
  -- a lib.nvim from before `argv`
  local without_argv = setmetatable({}, {
    __index = function(_, key)
      if key ~= "argv" then
        return real[key]
      end
    end,
  })

  ---The argv of the one start `fn` makes. The fakes answer as a job that stays running.
  local function started(fn)
    local seen = {}
    vim.system = function(argv)
      seen[#seen + 1] = argv
      return {
        pid = 1,
        kill = function() end,
        wait = function()
          return { code = 0, signal = 0, stdout = "", stderr = "" }
        end,
      }
    end
    vim.fn.jobstart = function(argv)
      seen[#seen + 1] = argv
      return 1
    end
    local ok, err = pcall(fn)
    vim.system, vim.fn.jobstart = saved.system, saved.jobstart
    if not ok then
      error(err, 0)
    end
    return seen[1], #seen
  end

  local ok, err = pcall(function()
    engine_utils.is_executable = function()
      return true
    end
    for _, case in ipairs({
      { lib = with_argv, prefix = "X:/of-path/" },
      { lib = without_argv, prefix = "" },
    }) do
      package.loaded[LIB] = case.lib
      local function first(name, what, fn)
        local argv = started(fn)
        H.eq(argv and argv[1], case.prefix .. name, what)
      end

      first("docker", "run_blocking_captured", function()
        require("sandbox.util.run_argv").run_blocking_captured({ "docker", "ps" })
      end)
      first("docker", "run_async_captured", function()
        require("sandbox.util.run_argv").run_async_captured({ "docker", "pull", "x" }, function() end, {
          progress = false,
        })
      end)
      first("podman", "stream_lines", function()
        require("sandbox.util.stream_lines")({ "podman", "logs", "-f", "x" }, function() end, function() end)
      end)
      first("nerdctl", "job_action", function()
        require("sandbox.util.job_action")({ "nerdctl", "stop", "x" })
      end)
      first("docker", "run_once", function()
        require("sandbox.util.run_once").system({ "docker", "rm", "-f", "x" }, {}, function() end)
      end)
      first("docker", "run_container", function()
        require("sandbox.adapters.cli.containers.run_container").new("docker").run_container({ image = "x" })
      end)
      first("docker", "exec (cli)", function()
        require("sandbox.adapters.cli.containers.exec_in_container").new("docker").exec_in_container("x")
        vim.cmd("bwipeout!")
      end)
      first("podman", "exec (podman)", function()
        require("sandbox.adapters.podman.containers.exec_in_container").exec_in_container("x")
        vim.cmd("bwipeout!")
      end)
      first("wsl", "exec (wsl)", function()
        require("sandbox.adapters.wsl.exec_in_distro").exec_in_distro("x")
        vim.cmd("bwipeout!")
      end)
      engine_utils.forget()
      first("docker", "responds", function()
        engine_utils.responds("docker")
      end)
      engine_utils.forget()
      first("docker", "probe", function()
        engine_utils.probe("docker", function() end)
      end)
      engine_utils.forget()

      -- the terminal.nvim session gets the same argv
      local handed
      package.loaded.terminal = {
        run = function(argv)
          handed = argv
          return true
        end,
      }
      options.exec_target = "terminal"
      require("sandbox.util.exec_target").open({ "docker", "exec", "-it", "x", "sh" }, "x")
      options.exec_target = exec_target
      package.loaded.terminal = saved.terminal
      H.eq(handed and handed[1], case.prefix .. "docker", "exec_target = terminal")
    end

    -- every place that starts a program takes its argv from the helper
    local helper = debug.getinfo(require("sandbox.util.start_argv"), "S").source:sub(2)
    local root = vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(helper)))
    local bare = {}
    for name, kind in vim.fs.dir(root, { depth = 8 }) do
      -- `start_text` starts the argv its caller got from the helper
      if kind == "file" and name:find("%.lua$") and name ~= "util/start_text.lua" then
        local lines = vim.fn.readfile(root .. "/" .. name)
        for i, line in ipairs(lines) do
          local code = line:gsub("%-%-.*$", "")
          -- `M.system` of util/run_once.lua is the seam that goes through the helper itself
          if name == "util/run_once.lua" then
            code = code:gsub("M%.system%(", "")
          end
          if
            code:find("%.system%(")
            or code:find("vim%.system,")
            or code:find("jobstart[%(,]")
            or code:find("termopen%(")
            or code:find("uv%.spawn%(")
          then
            local near = table.concat(lines, "\n", math.max(1, i - 6), math.min(#lines, i + 3))
            if not near:find("start_argv", 1, true) then
              bare[#bare + 1] = name .. ":" .. i
            end
          end
        end
      end
    end
    table.sort(bare)
    H.eq(table.concat(bare, ", "), "", "starts that do not go through sandbox.util.start_argv")
  end)

  package.loaded[LIB], vim.system, vim.fn.jobstart = saved.lib, saved.system, saved.jobstart
  engine_utils.is_executable = saved.is_executable
  package.loaded[HELPER], package.preload[HELPER] = stood_in, stand_in
  engine_utils.forget()
  package.loaded.terminal, options.exec_target = saved.terminal, exec_target
  if not ok then
    error(err, 0)
  end
end
