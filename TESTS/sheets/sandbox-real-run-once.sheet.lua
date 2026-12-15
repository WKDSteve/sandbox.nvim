-- Real processes (run_once, the headless API): a caller such as `testing ci --on=linux` runs a container once,
-- attached; cancel() stops the container, not only the CLI: `kill`, then `rm -f`, and `rm -f` again when the CLI
-- has ended (the cancelled CLI is killed before its stand-in writes its log). The CLI is the recording stand-in of
-- `fakes` (TESTS/sheets/_real.lua); the caller is a `lua` step, as the API has no command.
-- `kill` and the `rm -f` of the ended CLI overlap; since testing.nvim 195c0d2 two stand-ins appending to one log at
-- once keep all their records on Windows too, so the log of the cancel is read on every system.
return {
  id = "sandbox.real-run-once",
  feature = "sandbox.run-once",
  title = "sandbox.nvim: run_once starts docker run --rm, cancel kills and removes the container",
  task = "sandbox.nvim/manual-checklist-run",
  sizes = { { rows = 24, cols = 100 } },
  fakes = { "docker" },
  steps = {
    { lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_real.lua")]] },
    {
      lua = [[_G.result = nil
        local run_once = require("sandbox.core.usecases.containers.run_once")
        run_once(require("sandbox.adapters.docker.engine"), { image = "alpine", name = "sbx-once2" }, nil, function(r)
          _G.result = r
        end)]],
      note = "a run that ends by itself",
    },
    {
      wait = [[_G.result ~= nil and _G.result.code == 0 and not _G.result.cancelled]],
      -- the stand-in process of `docker run` has to start, append to the log and exit; with other CI runs loading
      -- the machine the default 2000 ms ran out once on Windows (2026-12-09, landing 3ba0162; median 741 ms)
      timeout = 10000,
    },
    { expect = [[_G.must("docker", "run --rm --name sbx-once2")]], note = "attached, removed afterwards" },
    {
      lua = [[_G.result = nil
        local run_once = require("sandbox.core.usecases.containers.run_once")
        local engine = require("sandbox.adapters.docker.engine")
        local h = run_once(engine, { image = "alpine", name = "sbx-once", command = { "true" } }, nil, function(r)
          _G.result = r
        end)
        h.cancel()]],
      note = "start a run and cancel it at once",
    },
    { wait = [[_G.result ~= nil and _G.result.cancelled == true]], note = "the exit is reported once, cancelled" },
    {
      wait = [[_G.ran("docker", "kill sbx-once") and _G.ran("docker", "rm -f sbx-once")]],
      -- two stand-in processes have to start and append to the log; on a loaded hosted macOS runner the default
      -- 2000 ms ran out once (2026-11-21, run 44893594424), the next attempt was green
      timeout = 10000,
      note = "cancel kills and removes the container",
    },
  },
  manual = { "against a real engine: the output arrives line by line and no sandbox-once container is left" },
}
