# UI

Everything that draws something on screen: the buffer-local list views, the
inspect view, the telescope picker extension, and the statusline component.

## List views

Each resource kind (container/image/volume/network) opens its own
read-only, buffer-local scratch buffer with buffer-local keymaps for acting
on the entry under the cursor instead of re-typing a command with its
id/name — see CONTAINERS.md/IMAGES.md/VOLUMES_NETWORKS.md for the
per-resource keymap tables. `opts.list_split` controls window placement
(`"above"|"below"|"left"|"right"`), `opts.list_size` its width/height.
- **Module:** `sandbox/ui/list_view.lua`,
  `sandbox/ui/{image,volume,network}_list_view.lua`,
  `sandbox/ui/list_actions.lua`
- **Config:** `opts.list_split` (default `"left"`), `opts.list_size`
  (default `nil`, uses Neovim's default)

## Engine switch and filter from a list view

Two buffer-local keys wired centrally in `list_actions.set_keymaps`, so every
list view gets them:

**`E`** cycles docker → podman → nerdctl for the session and re-renders.
Reaching `:Sandbox engine set podman` previously meant leaving the buffer,
typing the command and re-opening — three steps for something you decide
while looking at the very list that would change. Re-rendering matters: a
list belongs to the engine that produced it, so leaving stale rows on screen
after switching would be worse than not offering the key.

The cycle order is a declared list, not `pairs` over the valid-engines set —
cycling has to land in the same place every time. An engine whose CLI is not
on `PATH` is passed over; when there is no other one, `E` says so and leaves
engine and list as they are.

**`f`** filters the list. `/` is Vim's own buffer search: it finds a line and
leaves every other one on screen. `f` narrows to matching entries and matches
across every *field*, not just the rendered text — `f redis` finds the
container running that image even though the image is not in the line. An
empty query restores the full list; filtering always starts from the
unfiltered set, so a second filter widens rather than compounding.

`f` is offered only where the view supplies a `filter` callback, since
narrowing means re-rendering and only the view knows how.

A **bulk destructive confirmation names its items**
(capped at ten, with an "… and N more" tail). It used to read "Remove 5
containers?" and stop there — the one question a bulk confirmation must not
leave open, given a Visual selection is easy to get a line wrong.

- **Module:** `sandbox/ui/list_actions.lua` (`M.set_keymaps`,
  `M.bulk_confirm_then`), `sandbox/bindings/usrcmds/engine_commands.lua`
  (`M.cycle`, `M.ENGINES`)

## Inspect view

Renders a container/image/volume/network's engine metadata as a folded,
indented `vim.inspect`-style Lua table (`sandbox.nvim://inspect/<id>`)
instead of a flat dump — `foldmethod=indent`, starting at `foldlevel=1`;
`za`/`zo`/`zc` toggle sections, `q` closes.
- **Module:** `sandbox/ui/inspect_view.lua`

## Error view

A dedicated scratch buffer for surfacing engine CLI errors that are too
long or too structured for a single `vim.notify` line.
- **Module:** `sandbox/ui/error_view.lua`

## Progress indicator

Surfaced while a long-running operation (pull/push/build/compose/prune) is in
flight, styled per `opts.progress_style`. Backed by `lib.nvim` when present; a
no-op without it. `"statusline"` draws nothing itself and instead publishes the
text for your own statusline to read.
- **Config:** `opts.progress_style` (default `"auto"`; one of
  `"auto"|"notify"|"statusline"|"fidget"|"float"|"kit"`)

## Statusline component

A different thing from the indicator above, and unrelated to it:
`require("sandbox.statusline").status()` returns an ambient
`"engine (running/total)"` summary string — `"docker (2/5)"` — for a statusline
to show continuously.

It is called on every redraw, so it never blocks: it hands back the cached
text immediately and, once that text is older than `opts.status_cache_ttl_ms`,
kicks off a background refresh whose result lands in the cache for the next
redraw. A failure is never an error: a daemon that does not answer leaves the
bare engine name, and no engine at all gives `""`. A plain string with no hard dependency on any statusline plugin;
`lualine_component` is an alias of `status`, there so a lualine section can
name it directly.
- **Module:** `sandbox/statusline.lua` (`M.status`, `M.lualine_component`)
- **Config:** `opts.status_cache_ttl_ms` (default `3000`)

## Status highlighting

The container list's `[status]` prefix is colored by state — green
(`SandboxStatusRunning`), red (`SandboxStatusStopped`), yellow
(`SandboxStatusPaused`), comment-colored (`SandboxStatusOther`) — linked to
`Diagnostic{Ok,Error,Warn}`/`Comment` so it tracks the active colorscheme
without any config. Override any of the four groups directly (e.g. `:hi
SandboxStatusRunning ...`) to customize.
- **Module:** `sandbox/ui/highlights.lua`

## `docs generate`

Regenerates `docs/GENERATED_COMMANDS.md` from the live `lib.nvim.bindings.usercmd.
composer` route table, so the hand-maintained `docs/BINDINGS.md` can be
diffed against it to catch drift between what's documented and what
`:Sandbox <Tab>` actually offers.
- **Module:** `sandbox/bindings/usrcmds/init.lua`
- **Usercmds:** `:Sandbox docs generate`
