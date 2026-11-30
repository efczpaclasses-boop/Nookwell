# Nookwell

A calm, colourful file browser for macOS 15 (Sequoia), written in SwiftUI and AppKit.

Nookwell is an early work in progress. This build opens on Home, where you can keep widgets for storage, Downloads and a pinned folder, and it lets you customise the sidebar. Those choices are saved in Nookwell's own settings and never rename or move your files. The Downloads tidy rules (plan, move, undo) are in the library; the plan sheet, Workspaces and quick search come next.

Promises the app keeps:

- It never deletes your files.
- It never uploads your files or their names. v1 makes no network calls.
- It does not scan your whole disk when it opens.

## Try it

See [INSTALL.md](INSTALL.md). Every build comes from GitHub Actions on an Intel macOS runner and holds both Intel (x86_64) and Apple silicon (arm64) code. Builds are ad-hoc signed, not notarised.

## Build from source

Needs macOS 15 and Xcode 16 or newer.

```sh
swift test
swift build -c release --arch arm64 --arch x86_64
```

`.github/workflows/build.yml` shows how the `.app` bundle is put together.

## Licence

MIT. See [LICENSE](LICENSE).
