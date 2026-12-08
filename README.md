# ProfileSmith

[![CI](https://github.com/dommangetnicolas/profile-smith/actions/workflows/ci.yml/badge.svg)](https://github.com/dommangetnicolas/profile-smith/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/dommangetnicolas/profile-smith)](https://github.com/dommangetnicolas/profile-smith/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)
[![Website](https://img.shields.io/badge/website-profile--smith.nicolas--dmg.fr-0b7bd6)](https://profile-smith.nicolas-dmg.fr/)

Duplicate any Microsoft Edge profile on macOS, bookmarks, extensions and settings included.

**Website:** [profile-smith.nicolas-dmg.fr](https://profile-smith.nicolas-dmg.fr/)

## Features

- Lists every Edge profile (Stable, Beta, Dev, Canary or any folder) with its name, account and path.
- Clones into a **new profile** or an **existing** one, optionally skipping caches, open tabs and history.
- **Preview** and **dry run** before anything is written.
- Blocks cloning while Edge runs, with a **Quit Edge** button.

## Safety

- The source is only read.
- `Local State` and any replaced profile are backed up first. Nothing is deleted.
- A failed or cancelled clone is rolled back.

Some sites may ask you to sign in again in the clone. If both profiles sync the same Microsoft account, turn Sync off in one.

## Installation

Download `ProfileSmith.zip` from the [latest release](https://github.com/dommangetnicolas/profile-smith/releases/latest), unzip it and move it to `/Applications`. The app isn't notarized, so right-click › **Open** the first time, or run:

```bash
xattr -dr com.apple.quarantine "/Applications/ProfileSmith.app"
```

Requires macOS 14+.

### Build from source

Requires Xcode 15.3+ (or Swift 5.10+).

```bash
git clone https://github.com/dommangetnicolas/profile-smith.git
cd profile-smith
./scripts/build-app.sh --install
```

## Usage

Pick a source, choose a target, **Preview**, **Clone**. The copy appears in Edge's profile menu.

To undo, quit Edge and restore the `*.profilesmith-backup-*` files in Edge's data folder.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and the [changelog](CHANGELOG.md).

## License

[MIT](LICENSE)
