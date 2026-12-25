# Setup, settings and launch: agent plugins and tools

This file continues [Setup, settings and launch: setup](setup.md), which has the area's introduction and terms.

### AgentPlugins (implicit)

Owner: `AgentPlugins.swift` (class), `AppDelegate.swift` (callers). Tests: `AgentPluginTests`, `AgentPluginLaunchTests.swift`.

Installs, updates and removes the Vignette plugin in Claude Code, Codex and Antigravity, one run at a time on a serial `DispatchQueue("vignette.agent-plugin")`.

**States**: per root, the truth is on disk (Claude's `settings.json` `enabledPlugins`; Codex's `config.toml`; Antigravity's `plugins/<name>/plugin.json` and `config.json`), read by `AgentPlugin.isInstalled`. UI state: `SettingsView.agentWorking[root]` (disables the switch while a run is out, `SettingsWindow.swift`), `agentFailures`, `agentsJustInstalled`, and `AppDelegate.pluginFailures` (`AppDelegate.swift`).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| plugin not on, legacy skill folder present, agent folder not recorded | `launch` (`startAgentPlugin`, `AppDelegate.swift`, once setup is asked) | on | installs the plugin; the folder is recorded in `LegacySkillMigrations`, then removed |
| plugin not on, legacy skill is a link, folder not recorded | `launch` | on | installs the plugin and records the folder; the link stays ([setup-1](findings.md#setup-1), [issue 12](issues.md#issue-12)) |
| plugin not on, legacy skill present (folder or link), agent folder recorded | `launch` | — | — (the switch's off holds) |
| plugin on, legacy skill present | `launch`, or `install(into:)` succeeding | on | records the folder and removes an old skill folder; a link stays (`retireLegacySkill`) |
| plugin not on, no legacy skill | `launch` | — | — |
| plugin on, marketplace changed or version differs | `launch` | on | `PluginHost.update` |
| any | `install(into:)` (Settings switch, setup `record`, `install-skill`) | on | stage the marketplace, run the tool's install steps, remove the legacy folder |
| any | `remove(from:)` (Settings switch) | off | the tool's uninstall steps; "not found" counts as done |
| test launch, the person's own folder or home (`Launch.isOnPersonsHome`) | `install(into:)`, `remove(from:)`, or `launch` | — | no tool runs: `.failed` (`refusal`); `launch` only stages |

**Invariants**

- A launch never removes the plugin, and installs only where the skill from before the plugin is. Checked by: `testLaunchInstallsNothingWhereNothingWas`, `testLaunchMigratesTheOldSkillAndUpdatesOlderPlugins`. A link counts as that skill.
- A test launch never reads or changes the person's `.claude`, `.codex`, `.gemini` or `.agents`, and the `.agents` skill goes only with the Codex folder the environment names. Checked by: `testATestLaunch…` and `testAnInstall…`.
- A test launch stages its marketplace and lists inboxes only under its own data folder (`Launch.dataHome`), never the person's own app's Application Support, whatever its bundle id. Checked by: `IdentityTests.testATestLaunch…`.
- A launch installs for the old skill at most once per agent folder, so the switch's off holds. Checked by: `testALaunchLeavesThePluginOffAfterTheSwitchTurnedItOffWhereTheOldSkillIsALink`, `testALaunchThatFindsThePluginBesideALinkedSkillLeavesItOffOnceTheSwitchTurnsItOff` ([setup-1](findings.md#setup-1)).
- An install started by setup finishes before the app quits. Checked by: nothing; `applicationWillTerminate` (`AppDelegate+Quit.swift`) does not wait for this queue ([setup-4](plausible-findings-requests-to-live-ink.md#setup-4)).
- `ClaudeReadRule.set` does not lose a concurrent write to Claude's `settings.json`. Checked by: nothing; it reads and rewrites without a lock.

**Late and concurrent answers**

- A launch update against a switch: both go to the one queue, so they are ordered, and `launch` decides from disk at its own turn.
- Two installs queued: each is idempotent in effect and runs twice.
- The Settings window closed mid-run: its `@State` is discarded and the next open reads the disk again.
- Setup's install failing opens the Agents tab (`installAgentPluginFromSetup`).

### AgentTools (implicit)

Owner: `AgentTools.swift`. Tests: `AgentPluginTests.testAToolIsFoundUnderTheNewestNodeAndInTheShellsAnswer`.

Finds the `claude`, `codex` and `agy` programs. `start()` runs once per launch.

**States**: `started`, `fromShell`, `shellPath`, `shellDone` (a baton semaphore).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| not started | `start()` | started | the login shell runs off the main thread with an 8 s timeout |
| not started | `start()` in a test launch | not started | logs the named tools, no shell |
| started | `path(...)` on the main thread | — | answers at once from what is known |
| started | `path(...)` off the main thread, the tool in none of the folders it looks in | — | waits up to 8 s for `shellDone`, then re-signals it |
| shell finds a tool | answer | — | `found` posted on main |

A test launch stays in "not started", so `path(...)` never waits.

**Invariants**

- A tool the login shell finds late is not reported missing. Checked by: nothing; a timeout signals the baton with `fromShell` empty, so a waiter returns nothing and `PluginHost.steps` returns `.noTool` (`AgentPluginHost.swift`) ([setup-12](plausible-findings-requests-to-live-ink.md#setup-12)).

**Late and concurrent answers**

- A timeout signals the baton early, so later waiters return at once with nothing: `AgentTools.swift`.
