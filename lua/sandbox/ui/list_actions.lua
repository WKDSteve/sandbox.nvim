---@module 'sandbox.ui.list_actions'
--- Shared buffer-local keymap wiring for read-only list-view scratch buffers,
--- so a key on the line under the cursor can act on that item directly
--- instead of re-typing `:Sandbox <kind> <action> <id>` by hand.
---
--- Also binds a `<RightMouse>` context menu (ui.contextmenu, via ui.nvim;
--- entries from sandbox.integrations.menu) mirroring these same keymaps —
--- every list view calls `M.set_keymaps` to bind its rows, so the menu
--- trigger comes along for free instead of needing separate wiring per
--- list type. Gated on `config.menu.enable` (default true);
--- ui.kit.menu draws it.
local autocmd = require("lib.nvim.bindings.autocmd")
local contextmenu = require("ui.contextmenu")

local M = {}

---@internal
--- Close (or, for a tabpage's last window, repoint) every window showing
--- `bufnr` before wiping it, instead of leaving Neovim to improvise its own
--- alternate-buffer fallback. These are single-purpose scratch splits (list
--- views, inspect/log-follow views) with nothing else worth showing in
--- them, so closing the window is preferred over redirecting it -- except
--- for a tabpage's last window, which cannot be closed at all.
---@param bufnr integer
local function close_buffer_safely(bufnr)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == bufnr then
      local tabpage = vim.api.nvim_win_get_tabpage(win)
      if #vim.api.nvim_tabpage_list_wins(tabpage) > 1 then
        vim.api.nvim_win_close(win, true)
      else
        local alt = vim.fn.bufnr("#")
        if alt ~= -1 and alt ~= bufnr and vim.api.nvim_buf_is_valid(alt) then
          vim.api.nvim_win_set_buf(win, alt)
        else
          vim.api.nvim_win_set_buf(win, vim.api.nvim_create_buf(true, false))
        end
      end
    end
  end
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

--- Close the windows that show `bufnr` (a tabpage's last one shows another buffer instead) and delete it.
M.close_buffer = close_buffer_safely

---@param items table[] items in the same order as the rendered lines
---@param header_offset integer|nil number of leading non-item lines
---@return table|nil
function M.item_under_cursor(items, header_offset)
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  local idx = lnum - (header_offset or 0)
  return items[idx]
end

---@internal
--- Put the cursor on the row under the mouse pointer. A mapped `<RightMouse>` replaces Neovim's own handling of the
--- click, so nothing else moves the cursor there -- and the menu would act on the row the cursor was left on.
---@return "row"|"below"|nil # "below": under the last row; nil: not in this window (a buffer-local mapping fires for
---        the current buffer wherever the pointer is)
local function cursor_to_click()
  local pos = vim.fn.getmousepos()
  if pos.winid ~= vim.api.nvim_get_current_win() or pos.line < 1 then
    return nil
  end
  local last = vim.api.nvim_buf_line_count(0)
  if pos.line >= last then
    -- `line` is the last one for a click anywhere below it as well; only the screen row tells the two apart.
    local top = vim.fn.screenpos(pos.winid, last, 1).row
    local height = vim.api.nvim_win_text_height(pos.winid, { start_row = last - 1, end_row = last - 1 }).all
    if top > 0 and pos.screenrow >= top + height then
      return "below"
    end
  end
  vim.api.nvim_win_set_cursor(pos.winid, { pos.line, math.max(0, pos.column - 1) })
  return "row"
end

--- What each list buffer shows (`M.set_keymaps`): the rows and the lines above them.
---@type table<integer, { items: table[], header: integer }>
local rows = {}

--- The engine whose answer is being rendered right now (`M.on_answer`); a list buffer remembers it.
---@type string|nil
local rendering = nil

--- The list buffer whose timed refresh is being rendered right now, or nil: a view asks for it to keep what the
--- user set on the list (its filter).
---@type integer|nil
M.refreshing = nil

---@internal
--- Whether the rows of `bufnr` belong to the active engine; says so when they do not.
---
--- A list outlives the switch to another engine (`E` or `:Sandbox engine set` while the new engine does not answer,
--- a `:cd` into a project that pins one). Its rows name volumes, networks and images by name, and the other engine
--- may well have a `data` of its own: `D` would remove that one.
---@param bufnr integer
---@return boolean
local function engine_unchanged(bufnr)
  local owner = vim.b[bufnr].sandbox_engine
  if not owner then
    return true
  end
  local active = require("sandbox").resolve_engine_name()
  if active == owner then
    return true
  end
  require("sandbox.notify").warn(
    ("This list is from %s, the active engine is %s: refresh the list first"):format(owner, tostring(active))
  )
  return false
end

---@class Sandbox.ListActions.Keymap
---@field lhs string|string[] the default key(s)
---@field desc string  # also the action's name, slugified ("logs (follow)" -> `logs_follow`)
---@field fn function called with the item under cursor, or with no args when `no_item` is set
---@field no_item? boolean set for buffer-wide actions that don't need a cursor item

---@internal
--- "logs (follow)" -> "logs_follow": the action name a user writes in
--- `keymaps.<kind>` to move or drop that key.
---@param desc string
---@return string
local function slug(desc)
  return (desc:lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", ""))
end

---@internal
--- The user's overrides for one list kind, or nil.
---@param surface string
---@return table|false|nil
local function user_overrides(surface)
  local cfg = require("sandbox.config").options.keymaps
  if cfg == false then
    return false
  end
  if type(cfg) ~= "table" then
    return nil
  end
  local v = cfg[surface]
  if type(v) == "table" or v == false then
    return v
  end
  return nil
end

---@internal
--- Turn a view's `keys` table into registry actions.
---
--- Entries sharing a `desc` become ONE action with several default keys --
--- every list binds `<CR>` and `i` to "inspect", which is one thing a user
--- would want to move, not two.
---@param keys Sandbox.ListActions.Keymap[]
---@param wrap fun(k: Sandbox.ListActions.Keymap): function
---@param mode string
---@return table<string, Lib.Keymap.Action> actions
---@return string[] order
---@return table<string, Sandbox.ListActions.Keymap> by_name
local function actions_from(keys, wrap, mode)
  local actions, order, by_name = {}, {}, {}
  for _, k in ipairs(keys) do
    local name = slug(k.desc)
    local existing = actions[name]
    if existing then
      -- Same action, another default key.
      -- Both bindings are locals before they are checked: a check on a field
      -- narrows only the expression it checks, and an `and`/`or` chain does
      -- not narrow at all.
      local list = existing.default
      if type(list) ~= "table" then
        list = { list }
      end
      local lhs = k.lhs
      if type(lhs) == "table" then
        for _, one in ipairs(lhs) do
          list[#list + 1] = one
        end
      else
        list[#list + 1] = lhs
      end
      existing.default = list
    else
      actions[name] = {
        default = k.lhs,
        desc = k.desc,
        mode = mode,
        rhs = wrap(k),
        opts = { nowait = true, silent = true },
      }
      order[#order + 1] = name
      by_name[name] = k
    end
  end
  return actions, order, by_name
end

---@internal
--- The `keys` table again, with the lhs the user actually ended up with and
--- without the actions they switched off.
---
--- The right-click menu and the `?` help both read this rather than the
--- declared defaults: an entry advertising a key that is no longer bound is
--- worse than no entry at all.
---@param bound Lib.Keymap.Registered[]
---@param by_name table<string, Sandbox.ListActions.Keymap>
---@return Sandbox.ListActions.Keymap[]
local function resolved_keys(bound, by_name)
  local out, seen = {}, {}
  for _, e in ipairs(bound) do
    if e.bound and e.lhs and not seen[e.name] and by_name[e.name] then
      seen[e.name] = true
      local k = by_name[e.name]
      out[#out + 1] = { lhs = e.lhs, desc = k.desc, fn = k.fn, no_item = k.no_item }
    end
  end
  return out
end

--- Bind one list view's row keymaps, plus the four every list shares.
---
--- Declared through `lib.nvim.bindings.keymap`'s registry, so each is a named
--- action a user can move or drop:
--- `keymaps = { containers = { remove = false } }`. The names come from the
--- descriptions -- "logs (follow)" is `logs_follow` -- and the shared
--- `q`/`E`/`f`/`?` live under `keymaps.list`, since they are the same four
--- keys in every list rather than four per kind.
---@param bufnr integer
---@param keys Sandbox.ListActions.Keymap[]
---@param items table[]
---@param header_offset integer|nil
---@param opts? { surface?: string, refresh?: function, filter?: fun(query: string) }
---@return nil
function M.set_keymaps(bufnr, keys, items, header_offset, opts)
  opts = type(opts) == "table" and opts or {}
  local surface = opts.surface or "list"
  local keymap = require("lib.nvim.bindings.keymap")
  if rendering then
    vim.b[bufnr].sandbox_engine = rendering
  end
  rows[bufnr] = { items = items, header = header_offset or 0 }

  -- The right-click menu calls `fn` itself, so the check belongs around it rather than into `row_action`.
  keys = vim.tbl_map(function(k)
    if k.no_item then
      return k
    end
    return vim.tbl_extend("force", k, {
      fn = function(item)
        if engine_unchanged(bufnr) then
          k.fn(item)
        end
      end,
    })
  end, keys)

  ---@param k Sandbox.ListActions.Keymap
  ---@return function
  local function row_action(k)
    return function()
      if k.no_item then
        k.fn()
        return
      end
      local item = M.item_under_cursor(items, header_offset)
      if not item then
        require("sandbox.notify").warn("No item on this line")
        return
      end
      k.fn(item)
    end
  end

  local actions, order, by_name = actions_from(keys, row_action, "n")
  local bound = keymap.register(
    "sandbox",
    { order = order, actions = actions },
    user_overrides(surface),
    { buffer = bufnr, surface = surface }
  )
  local live = resolved_keys(bound, by_name)

  ---@type Lib.Keymap.Registered[]
  local shared_bound

  ---@type table<string, Lib.Keymap.Action>
  local shared = {
    close = {
      default = "q",
      desc = "close list buffer",
      opts = { nowait = true, silent = true },
      rhs = function()
        close_buffer_safely(bufnr)
      end,
    },

    -- Engine switch from inside the list. Reaching `:Sandbox engine set podman`
    -- meant leaving the buffer, typing the command and reopening -- three steps
    -- for something you decide while looking at the very list that would change.
    engine = {
      default = "E",
      desc = "cycle container engine",
      opts = { nowait = true, silent = true },
      rhs = function()
        local _, changed = require("sandbox.bindings.usrcmds.engine_commands").cycle()
        if changed == false then
          return
        end
        -- Re-render if the view told us how; otherwise the switch is applied
        -- and the next open shows it.
        if type(opts.refresh) == "function" then
          opts.refresh()
        end
      end,
    },

    help = {
      default = "?",
      desc = "show keymaps",
      opts = { nowait = true, silent = true },
      rhs = function()
        local lines = { "sandbox.nvim keymaps:" }
        for _, k in ipairs(live) do
          lines[#lines + 1] = string.format("  %-6s %s", k.lhs, k.desc)
        end
        for _, e in ipairs(shared_bound or {}) do
          if e.bound and e.lhs then
            lines[#lines + 1] = string.format("  %-6s %s", e.lhs, e.desc or e.name)
          end
        end
        require("sandbox.notify").info(table.concat(lines, "\n"))
      end,
    },
  }

  -- Structured filter. `/` is Vim's own buffer search, which finds a line but
  -- leaves every other one on screen; this narrows the list to what matches,
  -- across every field of an item rather than just the rendered text. Only
  -- declared where the view knows how to filter itself.
  if type(opts.filter) == "function" then
    shared.filter = {
      default = "f",
      desc = "filter this list",
      opts = { nowait = true, silent = true },
      rhs = function()
        require("ui.kit").input({
          title = "filter: ",
          on_submit = function(query)
            opts.filter(vim.trim(query or ""))
          end,
        })
      end,
    }
  end

  shared_bound = keymap.register(
    "sandbox",
    { order = { "close", "engine", "filter", "help" }, actions = shared },
    user_overrides("list"),
    { buffer = bufnr, surface = surface .. "/shared" }
  )

  -- `keymaps = false` means no mapping at all, the mouse included.
  local options = require("sandbox.config").options
  if options.keymaps ~= false and (not options.menu or options.menu.enable ~= false) then
    contextmenu.bind_buffer(bufnr, function()
      local where = cursor_to_click()
      if not where then
        return {}
      end
      local item = where == "row" and M.item_under_cursor(items, header_offset) or nil
      return require("sandbox.integrations.menu").items(live, item)
    end, { desc = "sandbox: right-click context menu" })
  end
end

--- Items covered by the CURRENT visual selection. Must be called from
--- inside a Visual-mode keymap callback, while still in Visual mode: the
--- `'<`/`'>` marks are only updated once Visual mode is actually exited
--- (e.g. via `<Esc>`), so a Lua-function mapping bound in mode "x" -- which
--- runs its callback *before* that happens (`mode()` still reports
--- "v"/"V"/"" at that point) -- must instead read the live selection via
--- `getpos("v")` (where Visual mode started) and `getpos(".")` (the cursor).
---@param items table[]
---@param header_offset integer|nil
---@return table[]
function M.items_in_visual_selection(items, header_offset)
  local start_line = vim.fn.getpos("v")[2]
  local end_line = vim.fn.getpos(".")[2]
  if start_line > end_line then
    start_line, end_line = end_line, start_line
  end

  local selected = {}
  for lnum = start_line, end_line do
    local item = items[lnum - (header_offset or 0)]
    if item then
      selected[#selected + 1] = item
    end
  end
  return selected
end

--- The single `q`-closes key the non-list scratch views use.
---
--- A named action like everything else here, so it can be moved or dropped
--- via `keymaps.<surface>.close` -- `q` is a fine default for a read-only
--- buffer and a poor one for anybody who records macros.
---@param bufnr integer
---@param surface string  # "inspect" or "logs"
---@param desc string
---@param before? fun(): nil  # runs before the buffer goes (stopping a stream)
---@return nil
function M.bind_close(bufnr, surface, desc, before)
  require("lib.nvim.bindings.keymap").register("sandbox", {
    order = { "close" },
    actions = {
      close = {
        default = "q",
        desc = desc,
        opts = { nowait = true, silent = true },
        rhs = function()
          if before then
            before()
          end
          close_buffer_safely(bufnr)
        end,
      },
    },
  }, user_overrides(surface), { buffer = bufnr, surface = surface })
end

--- Bind bulk actions triggered from a Visual-mode selection (multi-select),
--- e.g. select several stopped containers with `V`/`j`/`j`/... then hit `D`
--- to remove them all instead of reaching for `prune`. `fn` receives every
--- item spanned by the selection.
---
--- Named actions like the row keymaps, under their own surface: overriding
--- `keymaps.containers.remove` moves the normal-mode key and
--- `keymaps.containers_visual.remove_selection` the visual one, because they
--- are two keys a user may well want in two different places.
---@param bufnr integer
---@param keys { lhs: string, desc: string, fn: fun(items: table[]) }[]
---@param items table[]
---@param header_offset integer|nil
---@param surface? string  # list kind; the visual set is stored as `<kind>_visual`
---@return nil
function M.set_visual_bulk_actions(bufnr, keys, items, header_offset, surface)
  surface = (surface or "list") .. "_visual"

  ---@param k table
  ---@return function
  local function bulk(k)
    return function()
      local selected = M.items_in_visual_selection(items, header_offset)
      -- Return to Normal mode; the mapping replaces the builtin visual
      -- action (delete/etc.) so nothing else exits Visual mode for us.
      vim.cmd("normal! \27")
      if #selected == 0 then
        require("sandbox.notify").warn("No items in selection")
        return
      end
      if engine_unchanged(bufnr) then
        k.fn(selected)
      end
    end
  end

  local actions, order = actions_from(keys, bulk, "x")
  require("lib.nvim.bindings.keymap").register(
    "sandbox",
    { order = order, actions = actions },
    user_overrides(surface),
    { buffer = bufnr, surface = surface }
  )
end

--- Confirm once for a whole batch (instead of once per item), then call
--- `fn(id)` for every item with `config.options.confirm_destructive`
--- temporarily suppressed -- so a per-item command function that already
--- confirms internally (container_cmds.remove, image_cmds.remove, ...)
--- doesn't re-prompt for each item in the selection.
---@param label string e.g. "Remove"
---@param noun string e.g. "container"
---@param items table[]
---@param ref fun(item: table): string
---@param fn fun(id: string)
---@param shown_as? fun(item: table): string  how an item reads in the question (default `ref`): the container
---       list acts by id, but a person checks a selection against the names its rows show
function M.bulk_confirm_then(label, noun, items, ref, fn, shown_as)
  local confirm = require("sandbox.util.confirm")

  -- Name what is about to go. The question used to read "Remove 5
  -- containers?" and stop there, which is the one question a confirmation
  -- for a *bulk* action must not leave open -- a Visual selection is easy to
  -- get one line wrong, and the answer is irreversible.
  --
  -- Capped, because a selection can be long and a prompt that scrolls is no
  -- better than no list at all.
  local MAX_SHOWN = 10
  local shown = {}
  for i = 1, math.min(#items, MAX_SHOWN) do
    shown[#shown + 1] = "  " .. tostring((shown_as or ref)(items[i]))
  end
  if #items > MAX_SHOWN then
    shown[#shown + 1] = ("  … and %d more"):format(#items - MAX_SHOWN)
  end

  local question =
    string.format("%s %d %s%s?\n%s", label, #items, noun, #items > 1 and "s" or "", table.concat(shown, "\n"))

  local list_buf = vim.api.nvim_get_current_buf()
  confirm.destructive(question, function()
    -- `fn` asks for the active engine itself, and that may have changed while the question was open.
    if vim.api.nvim_buf_is_valid(list_buf) and not engine_unchanged(list_buf) then
      return
    end
    local config = require("sandbox.config")
    local prev = config.options.confirm_destructive
    config.options.confirm_destructive = false
    -- the batch was confirmed once: the per-item question stays off for it and only for it, also when `fn`
    -- throws (a left-over `false` would switch the question off for every later destructive action)
    local ok, err = pcall(function()
      for _, item in ipairs(items) do
        fn(ref(item))
      end
    end)
    config.options.confirm_destructive = prev
    if not ok then
      error(err, 0)
    end
  end)
end

--- ERR-22: `open_named_scratch`'s `split`/`size` opts, read straight from
--- `config.options.list_split`/`list_size`.
---
--- `split` degrades safely on its own -- `open_named_scratch` looks it up in
--- a fixed table and falls back to `"belowright split"` on anything it
--- doesn't recognize, whatever the type -- so it is passed through as-is.
--- `size`, though, reaches `nvim_win_set_width`/`nvim_win_set_height`
--- directly whenever it is non-nil (`if opts.size then ...`), and those
--- throw on a non-number or a non-integral float ("wide", `3.7`) instead of
--- degrading -- confirmed via a headless repro before this guard existed.
--- Every list-view module shares this rather than re-deriving it seven
--- times over, the same reasoning as `setup_autorefresh` below being here
--- rather than duplicated per view.
---
--- `size >= 2^63` needs its own clause: any double at or beyond 2^63 --
--- `math.huge` included, but also plain large-but-finite literals like
--- `1e20`, `2^63` itself, or `9223372036854775808` -- overflows the int64
--- `nvim_win_set_width`/`_height` convert it to, and *every one of them*
--- still passes `size ~= math.floor(size)` (IEEE-754 doubles this large have
--- no fractional part left to round off, `math.huge` included: infinity is
--- its own floor) and `size <= 0` (they're positive) undetected -- confirmed
--- via a headless repro that `1e20`/`2^63`/`1e300` all raise the exact same
--- "Number is not integral" as `math.huge` did, while anything below 2^63
--- (however absurd, e.g. `9.22e18`) is accepted. `-math.huge` and other huge
--- negative values need no separate clause; `size <= 0` already catches them.
---@return { split: any, size: integer|nil }
function M.window_opts()
  local opts = require("sandbox.config").options
  local size = opts.list_size
  if type(size) ~= "number" or size ~= math.floor(size) or size <= 0 or size >= 2 ^ 63 then
    size = nil
  end
  return { split = opts.list_split, size = size }
end

---@type integer|nil the list buffer whose timer is running its refresh right now
local ambient_buf = nil

--- List buffers whose timed refresh has not been answered yet.
---@type table<integer, true>
local waiting = {}

local asked = 0

--- The newest question per list kind that has been answered.
---@type table<string, integer>
local answered = {}

---@internal
--- What makes a row the same one after a reload: the id, for an image together with the name of the row (one image
--- can fill several), or the name where the engine has no id (volumes).
---@param item table
---@return string
local function identity(item)
  local name = item.repository and (tostring(item.repository) .. ":" .. tostring(item.tag))
    or type(item.Names) == "table" and item.Names[1]
    or nil
  return ("%s %s"):format(tostring(item.id or item.Id or item.name), tostring(name))
end

---@internal
--- Run `fn`, which loads a list anew, and put the cursor of every window showing a list back on the row it was on.
--- The lines are replaced as a whole and the cursor keeps its number: with one container more above it, the next
--- `x` stopped the neighbour.
---@param fn fun()
local function keep_rows(fn)
  local before = {}
  for bufnr, shown in pairs(rows) do
    if vim.api.nvim_buf_is_valid(bufnr) then
      for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
        local item = shown.items[vim.api.nvim_win_get_cursor(win)[1] - shown.header]
        if item then
          before[#before + 1] = { bufnr = bufnr, win = win, identity = identity(item) }
        end
      end
    else
      rows[bufnr] = nil
    end
  end

  fn()

  for _, b in ipairs(before) do
    if vim.api.nvim_win_is_valid(b.win) and vim.api.nvim_win_get_buf(b.win) == b.bufnr then
      for i, item in ipairs(rows[b.bufnr].items) do
        if identity(item) == b.identity then
          local cursor = vim.api.nvim_win_get_cursor(b.win)
          pcall(vim.api.nvim_win_set_cursor, b.win, { i + rows[b.bufnr].header, cursor[2] })
          break
        end
      end
    end
  end
end

---@internal
--- The window to render a list from while a float has the focus: the one the user came from, else any ordinary one.
---@return integer|nil # nil: no float has the focus
local function window_behind_float()
  local function is_float(win)
    return vim.api.nvim_win_get_config(win).relative ~= ""
  end
  if not is_float(vim.api.nvim_get_current_win()) then
    return nil
  end
  local previous = vim.fn.win_getid(vim.fn.winnr("#"))
  if previous ~= 0 and not is_float(previous) then
    return previous
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if not is_float(win) then
      return win
    end
  end
end

--- Wrap the callback of a list command: `fn` renders the answer of the engine.
---
--- * An answer that a later question of the same list has overtaken is dropped (two quick `R`, or `E` on a slow
---   engine): the older rows would replace the newer ones.
--- * The answer to a timed refresh (`setup_autorefresh`) is rendered from inside the list's own window, so the
---   focus stays where the user works -- and not at all once that window is closed, which it would reopen.
--- * An answer that arrives while a float has the focus (a question, an input, a menu) is rendered from the window
---   behind it: a float is dismissed when it loses the focus, and the next key would land on the list.
---@param kind string  # list kind, "containers"
---@param fn fun(...)
---@return fun(...)
function M.on_answer(kind, fn)
  asked = asked + 1
  local mine, buf = asked, ambient_buf
  local engine = require("sandbox").resolve_engine_name()
  if buf then
    waiting[buf] = true
  end

  local function render(...)
    local args = vim.F.pack_len(...)
    rendering, M.refreshing = engine, buf
    local ok, err = pcall(keep_rows, function()
      fn(vim.F.unpack_len(args))
    end)
    rendering, M.refreshing = nil, nil
    if not ok then
      error(err, 0)
    end
  end

  return function(...)
    if buf then
      waiting[buf] = nil
    end
    if (answered[kind] or 0) > mine then
      return
    end
    answered[kind] = mine
    if not buf then
      local args = vim.F.pack_len(...)
      local behind = window_behind_float()
      if behind then
        vim.api.nvim_win_call(behind, function()
          render(vim.F.unpack_len(args))
        end)
      else
        render(vim.F.unpack_len(args))
      end
      return
    end
    if not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    if kind == "images" and (engine == "podman") ~= (vim.b[buf].sandbox_engine == "podman") then
      -- Podman's images have a buffer of their own: this answer is not for the list that asked.
      return
    end
    local win = vim.fn.win_findbuf(buf)[1]
    if vim.api.nvim_get_current_buf() == buf and vim.api.nvim_get_mode().mode:find("^[vV\22]") then
      -- Rows are being selected: the lines must not move under the selection. The next tick asks again.
      return
    end
    if win then
      local args = vim.F.pack_len(...)
      vim.api.nvim_win_call(win, function()
        render(vim.F.unpack_len(args))
      end)
    end
  end
end

--- Periodically re-run `refresh_fn` (e.g. `container_commands.list`) while
--- `bufnr` is visible in a window, governed by `config.options.refresh_interval`
--- (ms; nil/0 disables). Safe to call on every render since `open_named_scratch`
--- reuses the same bufnr — a buffer-local flag stops a second timer being armed.
---@param bufnr integer
---@param refresh_fn function
function M.setup_autorefresh(bufnr, refresh_fn)
  local interval = require("sandbox.config").options.refresh_interval
  if type(interval) ~= "number" or interval <= 0 then
    return
  end
  if vim.b[bufnr].sandbox_autorefresh_active then
    return
  end
  vim.b[bufnr].sandbox_autorefresh_active = true

  local timer = vim.uv.new_timer()
  if not timer then
    -- Out of libuv handles: the list stays usable, it just does not refresh
    -- itself. Raising here would take the whole view down with it.
    vim.b[bufnr].sandbox_autorefresh_active = nil
    return
  end

  --- @internal
  --- Stop and close the timer, and clear the idempotency flag. Without
  --- clearing the flag, closing the *window* (rather than wiping the
  --- buffer) left "a timer is running" set on a buffer that survives --
  --- `open_named_scratch` reuses it by name, so every later open of this
  --- list kind returned early above and never armed a timer again.
  local function stop()
    if not timer:is_closing() then
      timer:stop()
      timer:close()
    end
    waiting[bufnr] = nil
    if vim.api.nvim_buf_is_valid(bufnr) then
      vim.b[bufnr].sandbox_autorefresh_active = nil
    end
  end

  timer:start(
    interval,
    interval,
    vim.schedule_wrap(function()
      if not vim.api.nvim_buf_is_valid(bufnr) or vim.fn.bufwinid(bufnr) == -1 then
        stop()
        return
      end
      -- A slow engine: one question at a time, not one more process per tick.
      if waiting[bufnr] then
        return
      end
      ambient_buf = bufnr
      local ok, err = pcall(refresh_fn)
      ambient_buf = nil
      if not ok then
        error(err, 0)
      end
    end)
  )

  autocmd.create("BufWipeout", function()
    stop()
  end, {
    group = autocmd.group("sandbox_ui"),
    buffer = bufnr,
    once = true,
    desc = "[sandbox] Stop a list view's refresh timer when its buffer is wiped",
  })
end

return M
