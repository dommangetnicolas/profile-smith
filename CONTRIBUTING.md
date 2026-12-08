# Contributing

Thanks for your interest in ProfileSmith! Bug reports, ideas and pull requests are welcome.

## Getting started

You need macOS 14+ and Xcode 15.3+ (or a Swift 5.10+ toolchain).

```bash
git clone https://github.com/dommangetnicolas/profile-smith.git
cd profile-smith
swift run          # runs the app from source
swift test         # runs the test suite
```

`swift test` never touches your real Edge data: the tests build throwaway User Data folders.

To try the app without risking your own profiles, build a fake User Data folder and point the app at it:

```bash
APP=build/ProfileSmith.app ./scripts/screenshot-demo.sh setup
```

`./scripts/screenshot-demo.sh clean` points it back at Edge and deletes the demo folder.

## Project layout

| Path | What it is |
| --- | --- |
| `Sources/ProfileSmith/LocalState.swift` | Reads and edits `Local State` and a profile's `Preferences` |
| `Sources/ProfileSmith/Edge.swift` | Finds the User Data folder, detects and quits a running Edge |
| `Sources/ProfileSmith/ProfileCloner.swift` | Exclusions, the plan (preview) and the copy, with backups and rollback |
| `Sources/ProfileSmith/AppStore.swift` | App state: profiles, selections, running the plan and the clone |
| `Sources/ProfileSmith/ContentView.swift` | The SwiftUI window |
| `scripts/build-app.sh` | Builds the `.app` bundle |
| `scripts/changelog.sh` | Bumps the version and updates `CHANGELOG.md` for releases |
| `scripts/screenshot-demo.sh` | Fake Edge folder for screenshots and manual testing |

## Pull requests

- Keep changes focused; one topic per pull request.
- Add or update tests in `Tests/ProfileSmithTests` when you change how profiles are read or copied.
- Make sure `swift build` and `swift test` pass.
- Add a line under **Unreleased** in [CHANGELOG.md](CHANGELOG.md) for user-visible changes.

## Releasing (maintainers)

See [docs/release.md](docs/release.md).
