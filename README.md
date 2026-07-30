# Piwork Helper

Piwork Helper is the open-source macOS native bridge for
[Piwork](https://github.com/agentbridges-ai/pi-work). It is a headless,
user-level LaunchAgent. The Piwork PWA remains the only workbench UI.

The helper exposes a versioned, typed file-action protocol over a private Unix
socket. It does not expose a shell, AppleScript, Accessibility automation,
clipboard surveillance, or unrestricted filesystem access.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/agentbridges-ai/piwork-helper/main/install.sh | sh
```

Upgrade:

```sh
curl -fsSL https://raw.githubusercontent.com/agentbridges-ai/piwork-helper/main/install.sh | sh -s -- --upgrade
```

Uninstall:

```sh
curl -fsSL https://raw.githubusercontent.com/agentbridges-ai/piwork-helper/main/install.sh | sh -s -- --uninstall
```

## Capabilities

- Quick Look
- Open and Open With
- Print
- Save As and reveal exported files in Finder
- Native share sheet
- Managed native editing handoff

Only files staged below `~/.piwork/helper/staging/` are accepted.

The browser and Agent receive only operation ids and logical Piwork paths.
Absolute managed paths exist solely on the private Piwork server ↔ helper
socket. See [PROTOCOL.md](PROTOCOL.md) and [SECURITY.md](SECURITY.md).

## Roadmap

The same governed bridge can later add:

- Share Extension and Services inboxes for files, URLs, and selected text
- ScreenCaptureKit capture with local Vision OCR
- actionable system notifications
- App Intents for Shortcuts
- explicitly published Core Spotlight entries
- Quick Look system thumbnails
- capability-scoped Keychain access

These remain typed capabilities. Arbitrary shell execution, AppleScript,
Accessibility control, clipboard surveillance, and filesystem crawling are
out of scope.

## Development

Requirements:

- macOS 13 or later
- Swift 6
- Xcode Command Line Tools

```sh
swift test
./scripts/install-dev.sh
```

The release builder creates an ad-hoc signed universal app by default. Set
`PIWORK_HELPER_CODESIGN_IDENTITY` and `PIWORK_HELPER_NOTARY_PROFILE` for a
Developer ID and notarized release. Tagged CI releases set
`PIWORK_HELPER_REQUIRE_DISTRIBUTION=1` and fail closed unless both signing and
notarization identities are configured on the runner.
