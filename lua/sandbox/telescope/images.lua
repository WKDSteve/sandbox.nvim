---@module 'sandbox.telescope.images'
--- Fuzzy-pick an image and act on it. Docker/nerdctl's list_images output is
--- normalized ({id, repository, tag, size}); Podman's is the raw
--- `podman images --format json` shape ({Id, Names, Size}) -- same split
--- image_commands.list() already handles when picking a list view.

local image_ref = require("sandbox.util.image_ref")
local shown = require("sandbox.util.shown")

return function()
  local notify = require("sandbox.notify")
  local sandbox = require("sandbox")
  local engine = sandbox.get_engine()
  if not engine then
    return
  end

  local usecase = require("sandbox.core.usecases.images.list_images")
  -- Match the same engine get_engine() actually resolved to (session
  -- override/.sandboxrc/config), not just the static config value -- and the
  -- one that is asked, not one switched to before the answer arrives.
  local is_podman = sandbox.resolve_engine_name() == "podman"
  -- Asynchronous, like the container picker: the editor must not wait for the daemon.
  usecase(engine, function(images, err)
    if not images then
      notify.error("Failed to list images: " .. tostring(err), { err = err })
      return
    end

    local image_cmds = require("sandbox.bindings.usrcmds.image_commands")
    if is_podman then
      images = require("sandbox.util.podman_image_rows")(images)
    end

    ---@param img table
    ---@return string display, string ref every row has an id to fall back on, string|nil name
    local function describe(img)
      if is_podman then
        -- Same vim.NIL exposure as image_list_view_podman.lua: a null Names
        -- slice or Id string decodes to userdata, which an `or` default does
        -- not catch.
        local names = img.Names
        if names == vim.NIL or type(names) ~= "table" then
          names = {}
        end
        local name = names[1]
        if name == vim.NIL or type(name) ~= "string" then
          name = "<none>:<none>"
        end
        local repo, tag = name:match("^(.-):([^:]+)$")
        repo, tag = repo or "<none>", tag or "<none>"
        local raw_id = img.Id
        if raw_id == vim.NIL or type(raw_id) ~= "string" then
          raw_id = ""
        end
        local id = raw_id:sub(1, 12)
        local ref = image_ref(repo, tag, raw_id) --[[@as string]]
        return string.format("[%s:%s] %s", repo, tag, id), ref, shown.image(repo, tag)
      end

      local ref = image_ref(img.repository, img.tag, img.id) --[[@as string]]
      return string.format(
        "[%s:%s] %s (%s)",
        img.repository or "<none>",
        img.tag or "<none>",
        img.id and img.id:sub(1, 12) or "<no id>",
        img.size or "?"
      ),
        ref,
        shown.image(img.repository, img.tag)
    end

    require("sandbox.telescope.picker").build({
      title = "Sandbox Images",
      items = images,
      entry = function(img)
        local text = describe(img)
        return { display = text, ordinal = text }
      end,
      keys = {
        {
          lhs = "<CR>",
          desc = "inspect",
          fn = function(img)
            local _, ref = describe(img)
            image_cmds.inspect(ref)
          end,
        },
        {
          lhs = "<C-h>",
          desc = "history",
          fn = function(img)
            local _, ref = describe(img)
            image_cmds.history(ref)
          end,
        },
        {
          lhs = "<C-d>",
          desc = "remove",
          fn = function(img)
            local _, ref, name = describe(img)
            image_cmds.remove(ref, name)
          end,
        },
      },
    })
  end)
end
