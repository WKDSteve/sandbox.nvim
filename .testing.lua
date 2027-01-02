-- .testing.lua -- configuration of testing.nvim for this project.
-- Written by `testing migrate`; edit freely (it is never overwritten). Every key is optional; the
-- keys are documented in testing.nvim's docs/CONFIG.md. Loading this file executes it (same trust
-- as running the specs).
return {
  -- Lua module root of the project.
  plugin = "sandbox",
  -- Where the specs live (relative to this directory).
  -- TESTS itself for TESTS/sheets_spec.lua, the test sheets of TESTS/sheets/.
  roots = { "TESTS/sandbox", "TESTS" },
  -- How the spec files are run: "auto" = sniffed per file, "h" = on the project's own TESTS/harness.lua,
  -- "script" = a self-running script in its own process.
  dialect = "auto",
  -- Dependencies (directory names) put on the runtimepath: $<NAME>_DIR, .deps/<name>, ../<name>,
  -- stdpath('data')/lazy/<name>.
  deps = { "lib.nvim", "ui.nvim" },
  -- "none" = all specs in one nvim, "file" = one nvim per spec file
  -- (nothing leaks from one file into the next).
  isolated = "file",
  -- Environment variables the specs read; a child editor inherits an allowlist only (never secrets).
  -- HOVER_NVIM_DIR: the way hover.nvim reaches the test sheets from the worktree of `ci commit`, where it is no
  -- sibling (TESTS/minimal_init.lua finds it, only the hover sheet puts it on its runtimepath).
  env_allow = { "HOVER_NVIM_DIR", "TELESCOPE_NVIM_DIR", "PLENARY_NVIM_DIR" },
  -- All test sheets run in one spec file, one child editor each: the defaults of 10 s per case and 60 s per file
  -- are reached under load (fileops, 2026-11-07).
  timeouts = { case_ms = 30000, file_ms = 300000 },
  -- "c" = child started from a -c command (v:vim_did_enter is 0, <cword> works),
  -- "l" = `nvim -l`.
  host = "c",
  -- Guards (safety nets, see testing.nvim docs/GUARDS.md). The suite is clean for fs, scheduled errors,
  -- prompts and deprecations, so those fail the run; process_net is switched on and only lets the
  -- allowlisted spawns below through.
  guards = {
    fs = "error",
    scheduled_error = "error",
    prompt = "error",
    deprecation = "error",
    process_net = "error",
    -- The suite leaves no state behind: the window/buffer specs put the editor back through
    -- TESTS/sandbox/helpers/ui_reset.lua after each case. The one exception is :LibLogger, which lib.nvim's
    -- logger registers once per process when sandbox sets it up (its own idempotence flag says so, deleting
    -- the command would leave that flag lying). Highlight groups and env vars only ever warn.
    state = { mode = "error", ignore_usercmds = { "LibLogger" } },
  },
  guard_allow = {
    -- run_argv_spec starts real trivial processes (cmd on Windows; echo, printf and sleep elsewhere) and a deliberately
    -- non-existent binary to test the failed-spawn path; both are the subject of the spec.
    spawn = {
      "cmd",
      "echo",
      "printf",
      "sleep",
      "sandbox-nvim-definitely-not-a-real-binary",
      -- sheets_spec.lua: every test sheet (TESTS/sheets/) runs in a child editor. The engine CLIs are faked inside
      -- it (TESTS/sheets/_helpers.lua), so docker, podman and wsl are not on this list.
      "nvim",
    },
  },
  -- The runner counts which commands, keymaps and autocommands the specs exercise (docs/SURFACE.md of testing.nvim);
  -- `scripts/test.sh surface` compares that with surface.baseline.json (a regression gate, not a percentage).
  surface = { track = true },
  -- Findings the minimal conformance editor cannot avoid (docs/CONFORMANCE.md of testing.nvim); reviewed 2026-10-14.
  conformance = {
    -- gated: a failed check makes `scripts/test.sh conformance` exit 1
    gate = true,
    -- podman may not answer in the child editor: that is its environment, a warning
    health_env = { "podman" },
    waivers = {
      {
        check = "K15",
        rule = "NEW-08",
        file = "lua/sandbox/bindings",
        level = "warn",
        reason = "no default global keymaps or autocmds exist; the bindings READMEs say so, a .lua file would be empty",
        expires = "2027-04-14",
      },
      {
        check = "K6",
        level = "error",
        text = "docker",
        reason = "the container engine (docker) is external; a CI runner may have no CLI or no running daemon",
        expires = "2027-04-14",
      },
      {
        check = "K2",
        text = "ui.kit.surface",
        reason = "a ui.kit surface (a notice window) opened by the second setup() "
          .. "when the container engine is missing; seen on macOS runners",
        expires = "2027-04-14",
      },
      {
        check = "K14",
        text = ":LibLogger",
        reason = ":LibLogger is registered by lib.nvim's logger when sandbox sets it up, not by sandbox itself",
        expires = "2027-04-14",
      },
    },
  },
  -- The pipeline is derived (`scripts/test.sh ci list`). The GitHub workflow is generated from `workflow`:
  -- `testing init --workflow=public --force` writes it (testing.nvim docs/WORKFLOW-CI.md), the step
  -- workflow-in-sync checks it.
  ci = {
    workflow = {
      name = "sandbox.nvim",
      layout = "hosted",
      -- the steps that depend on the platform: the windows and macOS legs run only these
      platform = { "suite", "conformance" },
      -- `testing ci land`: a check branch ci/** runs the hosted legs, main moves only once it is green there
      land = true,
      -- more checkouts below .deps/, not on the runtimepath of the specs
      checkouts = {
        {
          repo = "WKDSteve/hover.nvim",
          ref = "ci-verified",
          why = "TESTS/minimal_init.lua requires it; only the test sheet of the hover preview loads it.",
        },
      },
    },
    steps = {
      ["workflow-in-sync"] = { preset = "workflow-in-sync" },
    },
  },
}
