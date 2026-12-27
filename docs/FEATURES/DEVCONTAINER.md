# Devcontainer

VS Code-style Dev Containers support under `:Sandbox devcontainer
<subcommand>` (alias `:Sbx devcontainer ...`). **Experimental** — see
[Scope](#scope) below for what it does not cover yet.

## Devcontainer build/attach/lazygit

- **Module:** `sandbox/core/usecases/devcontainer/build.lua`,
  `sandbox/bindings/usrcmds/devcontainer_commands.lua`
- **Usercmds:** `:Sandbox devcontainer build`, `:Sandbox devcontainer
  attach`, `:Sandbox devcontainer lazygit`

Detects `.devcontainer/devcontainer.json` or `.devcontainer.json` in cwd or
an ancestor directory. JSONC is supported directly — `//` and `/* */`
comments and trailing commas are stripped before parsing, matching what VS
Code's own devcontainer files commonly contain.

`build` resolves the image one of two ways:
- a plain `image` field is pulled directly, or `build.dockerfile` is built
  locally;
- for a `dockerComposeFile` project it runs `compose up` on that file (on all
  of them, in their order, if it is a list) and the compose files decide the rest.

Otherwise the resulting container is started with the workspace bind-mounted at
`workspaceFolder`, `forwardPorts` (plain port numbers) mapped, `containerEnv` passed through, and
`sleep infinity` as the command so it stays up for `attach` afterward —
matching VS Code's own devcontainer CLI, which applies the same override
for images with no long-running default `CMD`. The container is given a
predictable name, `sandbox-devcontainer-<folder>-<hash>`, so `attach` can find
it again without tracking any extra state; the image built from a
`build.dockerfile` carries the same name in lower case. The hash is made of the
folder's path, so two projects whose folders are called alike have a container
each. The way the path is written does not matter: a link to the folder and,
on Windows and WSL, `C:\proj`, `c:/Proj` and `/mnt/c/proj` give the same name.

`build` uses the project's container when there is one: it starts it if it is
stopped, and pulls and builds nothing. Remove the container to build a new one.

Containers made before had no hash. `build` and `attach` keep using such a
container when its mount is this folder. One that belongs to
another folder is left alone, and so is one whose mount the engine does not
tell, with a message.

`${localWorkspaceFolder}`, `${containerWorkspaceFolder}`, their `...Basename`
forms and `${localEnv:NAME}` / `${localEnv:NAME:default}` are filled in; any
other variable is passed on as written.

`attach` opens a shell in the running devcontainer for the project detected
in the current cwd, in the folder the project is mounted at (`workspaceFolder`,
else `/workspaces/<basename>`). For a `dockerComposeFile` project it only warns
and names `compose ps` and `container exec`.

`lazygit` opens [gitsuite.nvim](https://github.com/WKDSteve/gitsuite.nvim)'s
lazygit float for the devcontainer's `workspace_dir` -- the HOST directory
mounted into the container, not a path inside it, since lazygit itself
always runs on the host. Optional soft dependency: without gitsuite.nvim
installed, this one command reports "not installed" and nothing else is
affected.

### Scope

Single-container (`image` or `build.dockerfile`) and `dockerComposeFile`
shapes only. No devcontainer "features", lifecycle commands
(`postCreateCommand`, ...), or `remoteUser` support yet.
