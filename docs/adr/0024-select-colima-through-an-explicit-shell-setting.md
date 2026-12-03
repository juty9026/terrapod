# Select Colima through an explicit shell setting

Issue [#288](https://github.com/juty9026/terrapod/issues/288) introduces
`enableColimaDockerHost` as a macOS-only **Managed Setting** for **Colima
Docker Host Selection**. It is a shell environment preference, independent of
**macOS App Groups** and the **Optional Development Workspace**, and every
**Preset** leaves it disabled. Keeping the choice explicit prevents a stopped
Colima VM or a shell started before the VM from changing the intended endpoint.

The managed `.zshenv` exports the default profile endpoint only when
`DOCKER_HOST` is unset. Empty values are explicit choices too. Resolve the root
using an existing `COLIMA_HOME` directory, an existing `~/.colima`, then the
managed `XDG_CONFIG_HOME`, following [Colima's location rules](https://github.com/abiosoft/colima/blob/main/docs/FAQ.md#specifying-the-config-location).
Machine-local overrides continue to run last. Shell startup does not invoke a
runtime or inspect socket availability.

The original setting selected the socket and left installation to the user.
Apply now installs Colima through Homebrew when the setting is enabled and
adds the Docker CLI if it is missing. Start Colima with `colima start`.
Setup recommends keeping the setting disabled when `development-apps`
supplies OrbStack. An explicit `true` selects Colima regardless of App Groups.

Status and doctor report the configured selection. Install warnings report
package failures. Zsh sessions that load the managed startup files export the
socket to their child processes. Existing parent processes and independently
launched GUI processes keep their own environments.

The schema uses a `shell-environment` kind so the preference shares existing
writing, backup, boolean validation, and completeness rules. It remains
independent of the Workspace's optional stacks. Existing configs missing the
key require explicit setup or configure. The VPS Shell Profile always writes
it disabled.
