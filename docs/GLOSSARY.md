# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in sandbox.nvim and where to read
more. How to use the commands is in [BINDINGS.md](BINDINGS.md).

- [Terms of this plugin](#terms-of-this-plugin)
- [Concepts and architecture](#concepts-and-architecture)
- [Family libraries](#family-libraries)

## Terms of this plugin

| Term | Meaning here | More |
| --- | --- | --- |
| **Engine** | The container CLI behind every command: Podman, Docker or nerdctl. One at a time is in use. | [ENGINES.md](FEATURES/ENGINES.md) |
| **Engine detection** (the engine *answers*) | Without a pinned engine the plugin takes the first of Podman, Docker, nerdctl that is on `PATH` and whose daemon answers. | [ENGINES.md](FEATURES/ENGINES.md#automatic-engine-detection) |
| **`.sandboxrc`** | A file in the current working directory with an `engine=` line that pins the engine there. `:Sandbox engine set` overrides it for the session. | [ENGINES.md](FEATURES/ENGINES.md#per-project-sandboxrc-override) |
| **List view** | A read-only scratch buffer of containers, images, volumes or networks. The keys act on the entry under the cursor, or on all selected lines. | [UI.md](FEATURES/UI.md#list-views) |
| **Filter** (`f`) | Narrows a list view to matching entries, searching all fields and not only the shown text. Unlike `/`; currently the container list has it. | [UI.md](FEATURES/UI.md#engine-switch-and-filter-from-a-list-view) |
| **Inspect view** | The engine's metadata of one object as a folded Lua table. | [UI.md](FEATURES/UI.md#inspect-view) |
| **Run wizard** | `:Sandbox container run`: asks for image, name, ports, volumes and environment, then starts the container. | [CONTAINERS.md](FEATURES/CONTAINERS.md#container-run-wizard) |
| **Exec** / **exec-once** | A shell session inside a running container / one command whose output is shown. | [CONTAINERS.md](FEATURES/CONTAINERS.md#exec) |
| **`--buffer`** (`-b`) | Streams the engine's raw output into a terminal buffer instead of one notification. | [CONTAINERS.md](FEATURES/CONTAINERS.md#startstopkillrestart-pauseunpause) |
| **Logs-follow** | Shows new log lines as they arrive; `q` in the buffer stops it. | [CONTAINERS.md](FEATURES/CONTAINERS.md#logs-including-live-following) |
| **Compose project** | What the compose file found in the current directory or above describes. The compose commands take no name. | [COMPOSE.md](FEATURES/COMPOSE.md) |
| **Devcontainer** | A container built from the project's `devcontainer.json`. Experimental: no features, lifecycle commands or `remoteUser`. | [DEVCONTAINER.md](FEATURES/DEVCONTAINER.md) |
| **WSL distro** | A Linux installation under Windows Subsystem for Linux. The `:Sandbox wsl` commands exist only where `wsl.exe` is found. | [WSL.md](FEATURES/WSL.md) |
| **Destructive action** | `remove`, `prune`, `kill`, `compose down` and the like. They ask first unless `confirm_destructive = false`. | [configuration.md](configuration.md#behaviour) |
| **Statusline summary** | `engine (running/total)`, such as `docker (2/5)`, for your statusline. It shows the last reading and refreshes in the background. | [statusline.md](statusline.md) |
| **Image hover** | With hover.nvim, `:Hover show` on an image reference says whether it is pulled and what runs from it. Only on request. | [HOVER.md](FEATURES/HOVER.md) |

## Concepts and architecture

| Term | Meaning here | More |
| --- | --- | --- |
| **Port** / **adapter** | A port is the interface the plugin's use cases call; an adapter implements it for one engine. | [ENGINES.md](FEATURES/ENGINES.md) |
| **Use case** | One operation, such as starting a container, independent of the engine. Adding one is the documented extension point. | [add_usecase.md](add_usecase.md) |

## Family libraries

| Term | Meaning here | More |
| --- | --- | --- |
| **lib.nvim** | Shared base of the plugins of this family: command layer, notifications, file writes, progress. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **ui.nvim** | Required here: it draws the input prompts, the run wizard form and the right-click menu of the list views. | [ui.nvim](https://github.com/WKDSteve/ui.nvim) |
| **testing.nvim** | Test runner of this family; runs the specs headless. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
