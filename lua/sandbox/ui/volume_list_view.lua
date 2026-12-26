---@module 'sandbox.ui.volume_list_view'
--- Display a list of volumes in a vertical split buffer, with buffer-local
--- keymaps to act on the volume under the cursor (see `?` inside the buffer).

local notify = require("sandbox.notify")
local list_actions = require("sandbox.ui.list_actions")
--- @param volumes table[]: List of standardized volume objects (name, driver, mountpoint)
return function(volumes)
  if type(volumes) ~= "table" then
    notify.error("Invalid volume list: not a table")
    return
  end

  local lines = { string.format("%-30s %-10s %s", "NAME", "DRIVER", "MOUNTPOINT") }
  lines[#lines + 1] = string.rep("-", 70)
  for _, volume in ipairs(volumes) do
    lines[#lines + 1] = string.format(
      "%-30s %-10s %s",
      volume.name or "<no name>",
      volume.driver or "<no driver>",
      volume.mountpoint or ""
    )
  end

  local list_opts = list_actions.window_opts()
  local bufnr = require("lib.nvim.window").open_named_scratch(
    "sandbox.nvim://volume-list",
    lines,
    { filetype = "log", split = list_opts.split, size = list_opts.size, modifiable = false }
  )

  local volume_cmds = require("sandbox.bindings.usrcmds.volume_commands")
  list_actions.set_keymaps(
    bufnr,
    {
      {
        lhs = "<CR>",
        desc = "inspect",
        fn = function(v)
          volume_cmds.inspect(v.name)
        end,
      },
      {
        lhs = "i",
        desc = "inspect",
        fn = function(v)
          volume_cmds.inspect(v.name)
        end,
      },
      {
        lhs = "D",
        desc = "remove",
        fn = function(v)
          volume_cmds.remove(v.name)
        end,
      },
      {
        lhs = "R",
        desc = "refresh list",
        no_item = true,
        fn = function()
          volume_cmds.list()
        end,
      },
    },
    volumes,
    2,
    {
      surface = "volumes",
      -- after an engine switch (E) the list has to be the new engine's
      refresh = function()
        volume_cmds.list()
      end,
    }
  )

  list_actions.set_visual_bulk_actions(bufnr, {
    {
      lhs = "D",
      desc = "remove selection",
      fn = function(selected)
        list_actions.bulk_confirm_then("Remove", "volume", selected, function(v)
          return v.name
        end, volume_cmds.remove)
      end,
    },
  }, volumes, 2, "volumes")

  list_actions.setup_autorefresh(bufnr, volume_cmds.list)
end
