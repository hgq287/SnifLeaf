# Contributing to SnifLeaf

Thanks for helping improve SnifLeaf.

## Setup

1. Install Xcode 26 or newer on macOS 26.0 or newer.
2. Install XcodeGen if you plan to add, rename, or remove Swift files:
   ```bash
   brew install xcodegen
   ```
3. Clone the repo and open `SnifLeaf.xcodeproj`.

## Project structure

SnifLeaf follows Clean Architecture with five targets:

- `SnifLeafDomain`: entities, repository protocols, and use case protocols.
- `SnifLeafApplication`: use case implementations and policies (categorization, header redaction).
- `SnifLeafCore`: GRDB SQLite database manager, repositories, and networking helpers.
- `Shared`: `MitmProcessManager` and `LogProcessor`.
- `SnifLeaf-macOS`: SwiftUI views, interactors, and `AppState`.

Keep `project.yml` and `SnifLeaf.xcodeproj/project.pbxproj` in sync. After changing `project.yml` or adding/removing files, run `xcodegen generate` and commit both files.

## Running tests

Run all five test schemes before opening a pull request:

```bash
for SCHEME in SnifLeafDomainTests SnifLeafApplicationTests SnifLeafCoreTests SharedTests SnifLeaf-macOSTests; do
  xcodebuild test -project SnifLeaf.xcodeproj -scheme "$SCHEME" -configuration Debug -destination 'platform=macOS'
done
```

## Writing style

- Write comments, docs, UI labels, and commit messages in simple, natural English.
- Avoid dash lines (no em dashes, en dashes, or spaced hyphens as sentence separators) in prose and comments.

## Pull request checklist

- Keep changes focused on one problem or feature.
- Add unit tests for new logic and bug fixes.
- Verify that Debug builds and all five test schemes pass with zero failures.
- Do not commit local scratch files, certificates, or secrets.
