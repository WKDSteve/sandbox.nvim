# Compose

`:Sandbox compose <subcommand>` (alias `:Sbx compose ...`) operates on the
`docker-compose.yml`/`compose.yml`/`podman-compose.yml` auto-detected in
(each also as `.yaml`) auto-detected by walking up from the cwd, like `docker
compose`/`podman compose` do. There is no id/name argument since exactly one
project exists per detected file. With several of them in one directory the
one `docker compose` would take wins: `compose.yaml`, `compose.yml`,
`docker-compose.yml`, `docker-compose.yaml`. The `podman-compose` names count
only when none of these is anywhere up the tree.
An override file beside it (`compose.override.yml`/`.yaml`,
`docker-compose.override.yml`/`.yaml`) is passed along as compose would load it.
With `COMPOSE_FILE` set (the environment, else the `.env` of the cwd;
`COMPOSE_PATH_SEPARATOR` as in compose) exactly the files it names are passed,
relative to the cwd. A file it names that is not there, or a variable in the
`.env` line, stops the command: no other file is taken in its place.

## Up/down/restart/ps/logs

- **Module:** `sandbox/core/usecases/compose/{up,down,restart,ps,logs}.lua`
- **Usercmds:** `:Sandbox compose up` (start, detached), `:Sandbox compose
  down` (stop and remove), `:Sandbox compose restart`, `:Sandbox compose ps`
  (list services), `:Sandbox compose logs`, `:Sandbox compose logs-follow`

`up` starts the compose project detached; `down` stops and removes it;
`restart` restarts it; `ps` lists its services; `logs` shows its logs, line by
line while the command reads them, and ends with `-- end of logs --`.
`logs-follow` keeps running and shows new lines as they come (`logs -f`).
Both open in the log reading copy, like the logs of a container
([CONTAINERS.md](CONTAINERS.md#logs-including-live-following)).
`q`, `:bdelete` and `:bwipeout` stop the process. The cursor follows the last
line as long as it is there; scroll up and the view stays where you read.

`down` asks first, with "No" as the default. The question names the project
(`COMPOSE_PROJECT_NAME` from the environment or a `.env`, the file's `name:`,
else its directory, as compose does it), the files and the services whose
containers go. `:Sandbox! compose down`, `down({ force = true })` in Lua and
`opts.confirm_destructive = false` skip the question. Without a UI there is
nobody to ask, and `down` refuses unless one of the three is given.

The commands show the progress indicator styled per `opts.progress_style`.
- **Config:** `opts.confirm_destructive` (default `true`) gates `down`;
  `opts.progress_style` (default `"auto"`; one of
  `"auto"|"notify"|"statusline"|"fidget"|"float"|"kit"`)

## Services (declared, not running)

- **Module:** `sandbox/util/compose_file.lua` (`M.services`)
- **Usercmd:** `:Sandbox compose services`

`ps` asks the engine what is actually running right now — it needs the
project to be up (or at least the engine reachable) to answer at all.
`services` instead reads the compose file itself, via the same
deliberately minimal YAML decoder [`data.nvim`](https://github.com/WKDSteve/data.nvim)'s
`:YAML` commands use (`lib.lua.yaml`; no anchors, no flow style — see that
module's own doc comment). It answers "what would `up` bring up", with no
engine call, no compose CLI, and no running project required. A compose
file that leans on YAML anchors (`&defaults`/`<<: *defaults`) for shared
service config will not decode correctly here; that comes back as a clear
error rather than a silently incomplete list, so falling back to `docker
compose config --services` for that case is still an option.
