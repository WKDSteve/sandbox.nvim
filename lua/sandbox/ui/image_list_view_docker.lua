---@module 'sandbox.ui.image_list_view_docker'
--- View for listing all Docker images, with buffer-local keymaps to act on
--- the image under the cursor (see `?` inside the buffer).

local notify = require("sandbox.notify")
local list_actions = require("sandbox.ui.list_actions")
local image_ref = require("sandbox.util.image_ref")
local shown = require("sandbox.util.shown")
--- @param images table[]
return function(images)
  if type(images) ~= "table" then
    notify.error("Invalid image list: not a table")
    return
  end

  local lines = {}
  for _, image in ipairs(images) do
    table.insert(
      lines,
      string.format(
        "[%s:%s] %s (%s)",
        image.repository or "<none>",
        image.tag or "<none>",
        image.id and image.id:sub(1, 12) or "<no id>",
        image.size or "unknown size"
      )
    )
  end

  local list_opts = list_actions.window_opts()
  local bufnr = require("lib.nvim.window").open_named_scratch(
    "sandbox://images",
    lines,
    { filetype = "log", split = list_opts.split, size = list_opts.size, modifiable = false }
  )

  local image_cmds = require("sandbox.bindings.usrcmds.image_commands")
  ---@param img table
  ---@return string ref every row has an id to fall back on
  local function ref(img)
    return image_ref(img.repository, img.tag, img.id) --[[@as string]]
  end

  list_actions.set_keymaps(
    bufnr,
    {
      {
        lhs = "<CR>",
        desc = "inspect",
        fn = function(img)
          image_cmds.inspect(ref(img))
        end,
      },
      {
        lhs = "i",
        desc = "inspect",
        fn = function(img)
          image_cmds.inspect(ref(img))
        end,
      },
      {
        lhs = "h",
        desc = "history",
        fn = function(img)
          image_cmds.history(ref(img))
        end,
      },
      {
        lhs = "t",
        desc = "tag",
        fn = function(img)
          require("ui.kit").input({
            title = "Tag " .. ref(img) .. " as: ",
            on_submit = function(target)
              if target and target ~= "" then
                image_cmds.tag(ref(img), target)
              end
            end,
          })
        end,
      },
      {
        lhs = "D",
        desc = "remove",
        fn = function(img)
          image_cmds.remove(ref(img), shown.image(img.repository, img.tag))
        end,
      },
      {
        lhs = "R",
        desc = "refresh list",
        no_item = true,
        fn = function()
          image_cmds.list()
        end,
      },
    },
    images,
    0,
    {
      surface = "images",
      -- after an engine switch (E) the list has to be the new engine's
      refresh = function()
        image_cmds.list()
      end,
    }
  )

  list_actions.set_visual_bulk_actions(bufnr, {
    {
      lhs = "D",
      desc = "remove selection",
      fn = function(selected)
        list_actions.bulk_confirm_then("Remove", "image", selected, ref, image_cmds.remove, function(img)
          return shown.with_id(shown.image(img.repository, img.tag), ref(img))
        end)
      end,
    },
  }, images, 0, "images")

  list_actions.setup_autorefresh(bufnr, image_cmds.list)
end
