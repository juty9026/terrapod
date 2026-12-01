# Install Grok Build from its official downloads

The macOS **Optional AI Tool Stack** installs Grok Build TUI with the
vendor's unified installer. The development-apps **macOS App Group**
installs the Grok Build desktop app from the official macOS DMG.
The existing settings select the two interfaces independently.
[Grok's download page](https://grok.com/product/download) publishes both sources.

The Homebrew `grok-build` cask distributes the stock CLI. The vendor's unified
installer selects the version and update feed published on Grok's download page.
The Homebrew `cursor` cask still distributed an earlier Cursor release when
Terrapod added Grok Build. The official DMG endpoints deliver the current
Grok Build desktop app.

This decision extends ADR 0017's vendor CLI pattern and adds a second
desktop exception to ADR 0001, alongside ego lite in ADR 0025.
The two desktop hooks share the same DMG installation steps.

## Consequences

- Apply runs the TUI installer only when `$HOME/.local/bin/grok` is missing.
  The vendor installer also manages the Grok update channel and the
  `agent-host` and `agent` links. `grok update` handles intentional updates.
- The desktop hook checks the name `Grok Build.app` and the bundle ID
  `com.todesktop.230313mzl4w4u92` in `/Applications` and `~/Applications`.
  The former `Cursor.app` can have the same bundle ID and stays in place.
  The hook stages a fresh copy beside `/Applications/Grok Build.app`
  and publishes it without opening the app or requesting `sudo`.
  The app handles its own updates.
- The `optional-ai-cli-tools` warning reports a failed TUI installation.
  The desktop app uses its own `grok-build` warning. Apply retries a
  missing installation and clears its warning on success.
