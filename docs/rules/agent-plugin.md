# The agent plugin

- `AgentPlugin.stage` writes a marketplace into Application Support: the template, the skill copied
  into `plugins/vignette/skills/vignette` with this app's requests folder written into the reply
  helper's `requests_root=` line (`docs/rules/replies.md`), this app's path and URL scheme written
  into the push helper's `app=` and `scheme=` lines (`docs/rules/agent-push.md`), `scripts/inbox-root` naming this app's inboxes, and both
  marketplace lists named for the URL scheme, so a fork installs `vignette@<its scheme>`. In the
  skill's Markdown files, staging also writes this copy's app path, URL scheme, log file
  (`Identity.logURL`) and settings file (`Settings.fileURL`), each file from `~` when it is in the
  person's home folder. Each agent installs from it with its own
  command line tool (`PluginHost`). Antigravity's plugin is its own, `antigravity/<scheme>/` in the marketplace:
  Claude Code's manifest under the URL scheme's name, and the skill, nothing else. The shared
  plugin's root `plugin.json` carries an Agent Plugins `$schema`, which has Antigravity load its
  hooks, and those hooks are Claude Code's. The live
  check of an install is `install-skill?root=<dir>` (debug only, a folder named `.claude` or `.codex`, or a `config` in a `.gemini`).
  The Codex app's own codex needs nothing from `HOME`. A vite-plus shim does: it finds its package
  through `HOME`, so a test that runs one links
  the scratch home's `.vite-plus` to the real one, and unlinks it before anything lists Codex
  threads. A launch installs the plugin only where the skill from
  before the plugin is (`<root>/skills/vignette`, and `~/.agents/skills/vignette` for Codex), since
  that person chose the skill. It does this once per agent folder. The record of those folders (`agent-plugin-migrated.json`,
  `LegacySkillMigrations`) lives in Application Support rather than in settings.json because it is
  about this Mac's agent folders, and a settings.json synced by dotfiles reaches other Macs. A launch never removes the plugin, and never installs it anywhere else. Raise the version in both of the plugin's manifests with every change
  to the plugin or the skill, and the skill's own `metadata.version` with every change to the skill. The Agents
  tab's switches, setup's last page and `install-skill` are the only things that install the plugin
  somewhere new, and the switch is the only thing that removes it.
