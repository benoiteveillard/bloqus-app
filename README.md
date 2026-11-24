# Bloqus

[![CI](https://github.com/benoiteveillard/bloqus-app/actions/workflows/ci.yml/badge.svg)](https://github.com/benoiteveillard/bloqus-app/actions/workflows/ci.yml)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey.svg)

**English** · [Français](README.fr.md)

An app and website blocker for macOS, on a schedule. Everything stays on your Mac:
no account, no server, no data sent anywhere.

Bloqus lives in the menu bar. You set rules ("on weekdays, 10–12 and 2–6 pm, block Slack,
Discord and linkedin.com") and Bloqus closes those apps and redirects those sites during
those hours. Unlocking takes a deliberate effort: typing a phrase, waiting, or both.

## Features

- **Rules**: days of the week + one or more time slots (overnight too, 10 pm → 7 am).
- Reusable **groups** of apps and sites ("Social media"), to tick in several rules.
- **Apps**: a blocked app is closed as soon as it launches or comes to the front.
  An app with an unsaved document isn't killed: it stays hidden.
- **Sites**: tabs open on a blocked site (subdomains included) are redirected to a
  "Not now." page.
- **Unlocking**, your choice: type a phrase (pasting refused), wait (optionally
  progressive: 5 s, 10 s, 15 s… through the day), or both. Pause for 5, 15 or 30 min, or
  until the end of the time slot. From the menu bar or the main window.
- **Locking**: during a block, the rule, its groups and the unlock settings can't be edited
  or deleted. Quitting Bloqus requires the same challenge as unlocking.
- Local **statistics**: protected time, blocked attempts, unlocks, streak of days without
  unlocking, most attempted distractions.
- **Import** from Jomo, and export / import in Bloqus format (backup, another Mac).
- **Languages**: English or French (Settings › General › Language).

## Browsers

| Browser | Blocked sites |
|---|---|
| Google Chrome | ✅ tested |
| Vivaldi, Brave, Microsoft Edge, Chromium | ✅ same mechanism as Chrome, untested |
| Arc | ⚠️ untested |
| Safari, Firefox | ❌ can't be controlled: add them to a rule's blocked **apps** |

Each browser asks once for permission ("Bloqus wants to control …").
If you declined: System Settings › Privacy & Security › Automation.

## What Bloqus doesn't do (please read)

Bloqus is a **speed bump**, not a safe. It runs with your user rights, without
administrator privileges. That's on purpose: nothing installed as root, nothing that can
damage the system. The trade-off is that someone determined can get around it:

- **Force quitting** Bloqus (Activity Monitor › Force Quit, `kill`) lifts all blocks.
  "Quit" from the menu, however, requires the unlock challenge.
- **Editing `config.json` by hand** bypasses the interface's locking.
- **Changing the Mac's clock** shifts the time slots.
- **An unsupported browser** (Safari, Firefox…) isn't filtered, unless you block it as an app.
- **Refusing to paste** is a heuristic (more than 3 characters at once): pasting in small
  chunks gets through.
- **The unlock phrase** is stored in plain text in the config: it isn't a secret.
- **Categories** imported from Jomo are converted to approximate site lists.

## Installation (from source)

Requirements: macOS 14 or later, and Apple's command line tools
(`xcode-select --install`). Xcode isn't needed.

```bash
git clone https://github.com/benoiteveillard/bloqus-app.git
cd bloqus-app
```

Once, create a local signing certificate. Without it, macOS asks for browser permissions
again after every rebuild. macOS asks for your password:

```bash
./scripts/create-signing-cert.sh
```

Build, install into `~/Applications` and launch:

```bash
./scripts/build-app.sh --install
```

While signing, macOS may ask whether `codesign` can use the "Bloqus Local Signing" key:
choose **Always Allow**.

To open Bloqus at login: Settings › General › Startup.

## Data

Everything is in `~/Library/Application Support/Bloqus/`:

| File | Contents |
|---|---|
| `config.json` | rules, groups, pauses, unlock settings (editable by hand) |
| `stats.json` | statistics aggregated per day (400 days max) |
| `blocked.html` | page shown instead of blocked sites |

To uninstall: delete `~/Applications/Bloqus.app` and that folder.

## Development

```bash
./scripts/test.sh                 # tests (Swift Testing, works without Xcode)
./scripts/check-strings.sh        # checks that every text has its English translation
swift run bloqusctl status        # current state from the command line
swift run bloqusctl import-jomo   # preview a Jomo import (writes nothing)
```

The icon is drawn in code. To change it, edit `scripts/make-icon.swift`, then:

```bash
swift scripts/make-icon.swift && iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
```

- `Sources/BloqusCore`: pure, tested logic (schedules, domains, config, import, stats).
- `Sources/Bloqus`: SwiftUI app (menu bar, main window, app and browser blocking).
- `Sources/bloqusctl`: command line debugging tool.

`BLOQUS_CONFIG=/path/config.json` runs the app or `bloqusctl` on a test config without
touching yours.

How it works inside, and the technical choices, are described (in French) in
[ARCHITECTURE.md](ARCHITECTURE.md). The code and comments are in French too; interface
texts are written in French in the code and translated in `Resources/en.lproj`.

## Contributing

Feedback and contributions are welcome, especially testing Bloqus with Vivaldi, Brave,
Edge or Arc. See [CONTRIBUTING.md](CONTRIBUTING.md) (in French — issues and pull requests
in English are fine).

## License

Copyright © 2026 Benoît Eveillard.

Bloqus is free software released under the [GNU GPL v3.0](LICENSE): you can use, study,
modify and redistribute it, as long as redistributed versions stay under the same license.
