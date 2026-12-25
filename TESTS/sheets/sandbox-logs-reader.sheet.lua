-- Feature sandbox.logs with a lib.nvim that has the reading copy (`lib.nvim.logview`): `:Sandbox container logs`
-- and `logs-follow` show a recorded container log as entries. No container runs: the engine CLI is the fake of
-- TESTS/sheets/_helpers.lua, which answers `docker logs` with the text below (invented: time stamps as
-- `--timestamps` writes them, a colour code around the level, a stack trace of three lines).
--
-- What is checked: the colour codes are not in the buffer, the time stamp is read (the header names the docker
-- format), the stack trace is folded into its entry, `]e` finds the error, `q` closes the log, and a followed log
-- stops its process on `q`.
return {
  id = "sandbox.logs-reader",
  feature = "sandbox.logs",
  title = "sandbox.nvim: container logs open in the reading copy, with entries, levels and no colour codes",
  task = "sandbox.nvim/container-logs-in-der-log-lesekopie",
  sizes = { { rows = 30, cols = 140 } },
  requires = {
    {
      lua = [[(pcall(require, "lib.nvim.logview"))]],
      reason = "this lib.nvim has no lib.nvim.logview (the logs then open as plain lines)",
    },
  },
  steps = {
    { lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")]] },
    { keys = ":Sandbox engine set docker<CR>" },
    {
      lua = [[_G.log_text = table.concat({
        "2026-05-06T19:27:53.748123456Z \27[32mINFO\27[0m server starts on :8080",
        "2026-05-06T19:27:53.900000000Z \27[32mINFO\27[0m database pool of 4 connections",
        "2026-05-06T19:27:54.120000000Z \27[33mWARN\27[0m slow query: 812 ms",
        "2026-05-06T19:27:55.000000000Z \27[31mERROR\27[0m connection refused",
        "2026-05-06T19:27:55.000000001Z     at connect (db.js:12)",
        "2026-05-06T19:27:55.000000002Z     at retry (pool.js:40)",
        "2026-05-06T19:27:55.000000003Z     at main (server.js:7)",
        "2026-05-06T19:27:56.500000000Z \27[32mINFO\27[0m shutting down",
      }, "\n") .. "\n"; _G.fresh()]],
      note = "the recorded log the fake engine answers `docker logs` with",
    },
    { wait = [[vim.fn.mode() == "n"]] },

    -- read in one piece
    { keys = ":Sandbox container logs sbx-web<CR>", note = "the log of a container" },
    {
      wait = [[_G.only_call("docker logs sbx-web", "async") and _G.bufname() == "sandbox.nvim://logs/sbx-web"]],
      note = "one call of the engine, and the log is in the buffer of the container",
    },
    {
      wait = [[_G.text():find("connection refused", 1, true) and _G.text():find("shutting down", 1, true)]],
      note = "its lines are there",
    },
    { expect = [[_G.text():find("\27", 1, true) == nil]], note = "without the colour codes" },
    {
      expect = [[vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]:find("docker", 1, true) ~= nil]],
      note = "the header row names the docker format: the time stamps were read",
    },
    {
      expect = [[_G.text():find("at retry", 1, true) == nil]],
      note = "the stack trace is folded into the entry of the error",
    },
    {
      expect = [[vim.api.nvim_buf_line_count(0) == 6]],
      note = "a header row and five entries for eight lines",
    },
    { expect = [[not vim.bo.modifiable]], note = "the buffer cannot be changed" },
    { lua = [[vim.api.nvim_win_set_cursor(0, { 2, 0 })]] },
    { keys = "]e", note = "the next error" },
    {
      wait = [[vim.api.nvim_get_current_line():find("connection refused", 1, true) ~= nil]],
      note = "the cursor is on the error",
    },
    { keys = "<CR>", note = "unfold it" },
    {
      wait = [[_G.text():find("3 foreign frames", 1, true) ~= nil and _G.text():find("retry.pool", 1, true) ~= nil]],
      note = "the stack trace shows as a row of its three frames",
    },
    { keys = "q", note = "close the log" },
    { wait = [[_G.buf("sandbox.nvim://logs/sbx-web") == nil]], note = "the buffer is gone" },

    -- followed
    { lua = "_G.fresh(); _G.kills = 0" },
    { keys = ":Sandbox container logs-follow sbx-web<CR>", note = "the same log, followed" },
    { wait = [[_G.only_call("docker logs -f sbx-web", "system") and _G.bufname() == "sandbox.nvim://logs/sbx-web"]] },
    {
      wait = [[_G.text():find("connection refused", 1, true) ~= nil]],
      timeout = 10000,
      note = "the streamed lines arrive as entries",
    },
    { expect = [[_G.text():find("\27", 1, true) == nil]], note = "without the colour codes" },
    { expect = [[_G.kills == 0]], note = "the process still runs" },
    { keys = "q", note = "q stops following" },
    {
      wait = [[_G.kills > 0 and _G.buf("sandbox.nvim://logs/sbx-web") == nil]],
      note = "the process was stopped and the buffer is gone",
    },
    { expect = [[#_G.other_spawns == 0 or error(vim.inspect(_G.other_spawns))]], note = "no real process" },
  },
  judge = {
    "The error row stands out from the info rows (colour of the level), the warning too",
    "The time column is readable and the rows are not cut off at 140 columns",
  },
}
