# Release Checklist

## v0.3.0

Release type: stable GitHub Release for Apple Silicon, macOS 13+, build 7.

Tag:

```text
v0.3.0
```

Release asset:

```text
CodexPacekeeper.app.zip
```

## Local Checks

Run before creating the release:

```sh
swift build
swift test
scripts/package-release.sh
unzip -t dist/CodexPacekeeper.app.zip
```

If `swift test` reports `XCTest not available`, install/select full Xcode and rerun.
The release package can still be built with Command Line Tools, but tests require a
working XCTest toolchain.

Verify version 0.3.0, build 7 and arm64 in the extracted bundle. Record the ZIP SHA-256.

Optional smoke test:

```sh
open dist/CodexPacekeeper.app
```

## GitHub Release Steps

1. Confirm the working tree only contains intended release changes.
2. Commit the release changes and push main. Verify the remote commit.
3. Create and push tag `v0.3.0`.
4. Create a GitHub Release for `v0.3.0`.
5. Upload `dist/CodexPacekeeper.app.zip` as the release asset.
6. Confirm the release is Latest and the public download matches the local SHA-256.

```text
https://github.com/97Wobbler/codex-pacekeeper/releases/latest/download/CodexPacekeeper.app.zip
```

7. Run the installer on a clean local path:

```sh
CODEX_PACEKEEPER_INSTALL_DIR="$(mktemp -d)" bash install.sh
```

## Known Distribution Limits

- The app is unsigned, so macOS Gatekeeper warnings are expected.
- The installer replaces `~/Applications/CodexPacekeeper.app`.
- There is no automatic update channel yet.
- Release assets are managed manually in GitHub Releases.
