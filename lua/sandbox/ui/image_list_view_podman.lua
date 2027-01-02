---@module 'sandbox.ui.image_list_view_podman'
--- Render a list of container images in a new buffer, with buffer-local
--- keymaps to act on the image under the cursor (see `?` inside the buffer).

local list_actions = require("sandbox.ui.list_actions")
local image_ref = require("sandbox.util.image_ref")
local shown = require("sandbox.util.shown")
--- @param images table[]
return function(images)
  images = require("sandbox.util.podman_image_rows")(images)

  local format_bytes = require("lib.lua.strings.format").format_bytes
  local lines = {}

  table.insert(lines, "REPOSITORY                 TAG         IMAGE ID        SIZE")
  table.insert(lines, string.rep("-", 65))

  ---@param img table
  ---@return string repo
  ---@return string tag
  local function repo_tag(img)
    -- `podman images --format json` marshals a nil Names slice as JSON
    -- `null`, which vim.fn.json_decode turns into vim.NIL (truthy userdata)
    -- -- an `or {}`/`or "<none>..."` default does not catch it, so it has to
    -- be checked explicitly before indexing/matching.
    local names = img.Names
    if names == vim.NIL or type(names) ~= "table" then
      names = {}
    end
    local name = names[1]
    if name == vim.NIL or type(name) ~= "string" then
      name = "<none>:<none>"
    end
    local repo, tag = name:match("^(.-):([^:]+)$")
    return repo or "<none>", tag or "<none>"
  end

  for _, img in ipairs(images) do
    local repo, tag = repo_tag(img)
    local raw_id = img.Id
    if raw_id == vim.NIL or type(raw_id) ~= "string" then
      raw_id = ""
    end
    local id = raw_id:sub(1, 12)
    local size = format_bytes(tonumber(img.Size) or 0)

    table.insert(lines, string.format("%-26s %-11s %-15s %s", repo, tag, id, size))
  end

  local list_opts = list_actions.window_opts()
  local bufnr = require("lib.nvim.window").open_named_scratch(
    "sandbox://images",
    lines,
    { filetype = "markdown", split = list_opts.split, size = list_opts.size, modifiable = false }
  )

  local image_cmds = require("sandbox.bindings.usrcmds.image_commands")
  ---@param img table
  ---@return string ref every row has an id to fall back on
  local function ref(img)
    local repo, tag = repo_tag(img)
    return image_ref(repo, tag, img.Id) --[[@as string]]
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
          image_cmds.remove(ref(img), shown.image(repo_tag(img)))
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
    2,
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
          return shown.with_id(shown.image(repo_tag(img)), ref(img))
        end)
      end,
    },
  }, images, 2, "images")

  list_actions.setup_autorefresh(bufnr, image_cmds.list)
end
