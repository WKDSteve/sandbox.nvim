---@module 'sandbox.util.confirm'
--- Confirmation gate for destructive actions (remove/prune/kill/compose down), skippable
--- via config.confirm_destructive = false.

local M = {}

--- Ask for confirmation before running a destructive action.
--- @param prompt string
--- @param on_confirm fun()
--- @param opts? { force?: boolean, no_ui?: string } `force`: do not ask. `no_ui`: with nobody there to answer (no UI
---   attached), do nothing and warn with this text.
function M.destructive(prompt, on_confirm, opts)
  opts = opts or {}
  local config = require("sandbox.config")
  if opts.force or config.options.confirm_destructive == false then
    on_confirm()
    return
  end
  if opts.no_ui and #vim.api.nvim_list_uis() == 0 then
    require("sandbox.notify").warn(opts.no_ui)
    return
  end

  -- The shared dialog: "No" is the first, focused button; a native question when no float can open.
  require("lib.nvim.ui.dialog").yesno(prompt, "go ahead", function(yes)
    if yes then
      on_confirm()
    end
  end, { kind = "danger" })
end

--- Run `write` at once when nothing is at `path`, else ask first: the engine CLIs write over a file without a word.
--- With nobody to answer nothing is written.
--- @param path string
--- @param write fun()
--- @param opts? Sandbox.OverwriteOpts
function M.overwrite(path, write, opts)
  if not vim.uv.fs_stat(path) then
    write()
    return
  end
  M.destructive("Overwrite the existing file?\n" .. path, write, {
    force = opts and opts.force,
    no_ui = "Not overwritten: " .. path .. " exists and nobody is there to answer (:Sandbox! overwrites)",
  })
end

return M
