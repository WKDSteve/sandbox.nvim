---@module 'sandbox.adapters.podman.containers.stop_container'
--- Podman Adapter: shared with the other docker-CLI engines, see `sandbox.adapters.cli.containers.stop_container`

return require("sandbox.adapters.cli.containers.stop_container").new("podman")
