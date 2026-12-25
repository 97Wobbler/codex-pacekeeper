# Codex Pacekeeper

Track Codex and Claude Code usage from the macOS menu bar.
See when your limits reset and whether your current pace will last.

| Notch Island | Floating |
| --- | --- |
| <img src="docs/images/notch.png" width="329" alt="Expanded notch showing a weekly Codex forecast and two Claude limits"> | <img src="docs/images/floating.png" width="280" alt="Floating panel showing both providers and time until reset"> |

## Quick start

You'll need an Apple Silicon Mac running macOS 13 or later.

1. Sign in to Codex with your ChatGPT account on this Mac.
2. [Download the latest release](https://github.com/97Wobbler/codex-pacekeeper/releases/latest).
   Unzip `CodexPacekeeper.app.zip`, move the app to `~/Applications`, and open it.
3. Hover over the notch to see your usage. On a Mac without a notch,
   choose **Settings… → HUD → Floating** from the menu bar.

Prefer Terminal? The [installer](install.sh) downloads the latest release,
replaces the app in `~/Applications`, and opens it.

```sh
curl -fsSL https://raw.githubusercontent.com/97Wobbler/codex-pacekeeper/main/install.sh | bash
```

Usage refreshes about once a minute. Choose **Refresh Now** to check sooner.
For Claude Code, [set up the statusline bridge](#connect-claude-code).

## How to read the HUD

The bar shows usage. The **target** marker shows how much of the period has
passed. Each provider’s recommendation reflects its most restrictive limit.

| If you see | What it means |
| --- | --- |
| Pick up pace | You have room to use more before reset. |
| Hold this pace | Your current pace looks sustainable. |
| Ease up soon | You may run out early if you keep going at this rate. |

**Projected usage at reset** is an experimental forecast that adapts to your
routine. A value of 110% means you’re on track to exceed your allowance by 10%.

Saved Codex resets appear in expiration order. Hover for the exact time.

## Customize the HUD

Open **Settings…** (⌘,) from the menu bar.

- **Providers** — Drag to reorder or toggle visibility. Hidden providers
  still refresh, record usage, and can send notifications.
- **Style** — Choose **Notch Island** or **Floating**, or drag the panel
  away from the notch to detach it and back to dock it.
- **Compact Provider** — Choose which provider appears in the collapsed
  notch.

<img src="docs/images/settings.png" width="400" alt="Settings with draggable providers, HUD controls and optional Claude direct access enabled">

## Connect Claude Code

In **Settings… → Claude**, the default **Statusline Only** mode reads
a local cache. With Claude Code 2.1.80+ and `jq`, pass your statusline’s
input JSON to the [bridge script](scripts/claude-statusline-bridge.sh).
If your script stores the input in `$input`, add this line with your local path.

```sh
printf '%s\n' "$input" | bash /path/to/scripts/claude-statusline-bridge.sh
```

To query Anthropic when the cache is missing or stale, select
**Statusline + Experimental Fallback** and click **Authorize…**.
Switch back to **Statusline Only** to stop direct polling.

## Privacy and local data

- **Codex** — Pacekeeper reads the access token in `~/.codex/auth.json`
  to request usage and available resets from ChatGPT.
- **Claude** — Direct access stores a copy of your Claude OAuth credentials
  in macOS Keychain. **Saved Credentials → Forget** removes only that copy.
- **History** — Forecasts run locally. Pacekeeper does not sync history
  between Macs or upload it to a separate analytics service. Its history
  files contain usage data, not prompts or conversation content.

<details>
<summary>Which files does Pacekeeper keep, and for how long?</summary>

Files under `~/Library/Application Support/Codex Pacekeeper/` include:

| File | Contents and retention |
| --- | --- |
| `*-samples.forecast-v1.json` | About a day of recent readings and up to 56 days of hourly totals per provider and limit. |
| `*-samples.predictions-v1.json` | Up to 90 days of forecasts, timestamps, recommendations, algorithm versions, and last fresh observations before resets. |
| `usage-samples.json`, `claude-usage-samples.json` | Legacy readings, kept until you delete them. |
| `claude-rate-limits.json` | The latest usage percentages, reset times, timestamp, and bridge metadata. |

Pacekeeper removes expired records when new readings arrive.

</details>

## FAQ and troubleshooting

### Why can't I see the menu bar icon or HUD?

If the menu bar is crowded, make room by hiding another item. Then check
**Show HUD** in the Pacekeeper menu and enable at least one provider in
**Settings…**.

### Why is usage missing or dimmed?

For Codex, check that you're signed in on this Mac and choose **Refresh Now**.
For Claude Code, check that your statusline runs the bridge and that `jq`
is available to the script. If a single limit is missing, update the
[bridge script](scripts/claude-statusline-bridge.sh). Dimmed readings may be out of date.

### Why isn't there a forecast yet?

Allow about 24 hours for a weekly limit or 75 minutes for a five-hour
limit. Resets and gaps in readings can delay forecasts.

### Why does macOS warn me when I open the app?

The downloadable app has no Developer ID signature or Apple notarization.
Verify that your copy came from [GitHub Releases](https://github.com/97Wobbler/codex-pacekeeper/releases) before opening it.

### How do I update or uninstall?

Quit Pacekeeper before replacing the app. To update, repeat the
[installation steps](#quick-start). To uninstall, move the app to the Trash.
If you authorized Claude direct access, use **Forget** in Settings before
uninstalling to remove the imported credential.

### How do I clear local history?

Quit Pacekeeper and remove the forecast, prediction, and older sample files
listed under [Privacy and local data](#privacy-and-local-data). To clear
Claude’s cache, disable the bridge and remove `claude-rate-limits.json`.

## Development

Building from source requires Swift 5.10 or later. Use an XCTest-capable
toolchain for tests.

```sh
swift build
swift test
swift run CodexPacekeeper
```

To display fixed demo scenarios without polling provider APIs, run:

```sh
swift run CodexPacekeeper --demo-huds
```

Run [scripts/package-release.sh](scripts/package-release.sh) to create
`dist/CodexPacekeeper.app.zip`. See the [distribution notes](docs/distribution-notes.md),
[release checklist](docs/release-checklist.md), and [original product brief](docs/codex-pacekeeper-prd.md).
