---@module 'sandbox.config.DEFAULTS'
--- Default values for sandbox.nvim's own configuration.
--- See config/init.lua for how these are merged with user-supplied options.

---@type Sandbox.Config.Options
return {
  engine = nil, -- no default here, to allow dynamic detection
  confirm_destructive = true, -- ask before remove/prune/kill/compose down; set false to skip the prompt
  default_shell = "sh", -- shell used by `container exec` when none is given
  -- Where `container exec` opens its session: "split" (a vertical split with a terminal job) or
  -- "terminal" (a terminal.nvim terminal named `sandbox:<container>`; needs terminal.nvim, falls
  -- back to the split with one warning).
  exec_target = "split",
  refresh_interval = nil, -- ms between list-view auto-refreshes; nil/0 disables
  list_split = "left", -- window placement for list views
  list_size = nil, -- width/height of list view splits; nil uses Neovim's default
  -- Indicator while pull/push/build/compose/prune run; needs lib.nvim, and is
  -- a silent no-op without it.
  progress_style = "auto",
  -- Register a position preview with hover.nvim, so `:Hover show` on an image
  -- reference in a Dockerfile or a compose file says whether it is pulled,
  -- how big it is, and what is running from it.
  --
  -- Never on the automatic trigger: an engine start costs 230-490 ms
  -- measured, so the contribution is registered as `on_request`. Without a
  -- hover.nvim that honours that flag, nothing is registered at all -- see
  -- docs/FEATURES/HOVER.md. A no-op without hover.nvim installed.
  hover = true,
  -- How much of an unrecognized adapter error survives into the
  -- notification. The full text always goes to sandbox.logger; this only
  -- caps the popup.
  max_error_length = 200,
  -- How long a statusline reading and a completion listing count as fresh,
  -- in ms; an older one is shown once more while it is asked for again. Both
  -- trade freshness against how often the engine is asked; raise them for a
  -- slow daemon, lower them if a stale reading annoys you.
  status_cache_ttl_ms = 3000,
  completion_cache_ttl_ms = 4000,
  -- List-view keymaps. `false` binds none; a table overrides individual
  -- actions per list kind (see Sandbox.Keymaps). Every key keeps its default
  -- unless named here.
  keymaps = nil,
  menu = {
    -- Right-click context menu on list-view buffers (ui.contextmenu from
    -- ui.nvim; entries provided by sandbox.integrations.menu). Drawn by
    -- ui.kit.menu -- this only gates
    -- whether the trigger and entries are offered at all.
    enable = true,
  },
}
