# SnifLeaf Release Checklist

Follow these steps to cut the first `v0.1.0` release or any later `v*` release.

## 1. Add GitHub Actions secrets (for signed and notarized builds)

In GitHub, open **Settings > Secrets and variables > Actions** and add these repository secrets. If you leave them unset, the release workflow still runs and publishes an unsigned DMG and ZIP.

| Secret | Description |
| --- | --- |
| `DEVELOPER_ID_CERT_P12` | Base64 encoded Developer ID Application `.p12` certificate (`base64 -i cert.p12 \| pbcopy`) |
| `DEVELOPER_ID_CERT_PASSWORD` | Password for the `.p12` certificate |
| `MACOS_CODE_SIGN_IDENTITY` | Full signing identity name, for example `Developer ID Application: Your Name (TEAMID)` |
| `APPLE_ID` | Apple ID email used for notarization |
| `APPLE_TEAM_ID` | 10 character Apple Developer Team ID |
| `APPLE_APP_PASSWORD` | App specific password generated at appleid.apple.com |

## 2. Bump the version and update the changelog

1. Set `MARKETING_VERSION` and increment `CURRENT_PROJECT_VERSION` in `configs/Base-macOS.xcconfig`.
2. Regenerate the Xcode project if `project.yml` changed: `xcodegen generate`.
3. In `CHANGELOG.md`, move the items under `## [Unreleased]` into a dated version heading such as `## [0.1.0] (2027-01-01)` and keep an empty `## [Unreleased]` section above it.
4. Commit the version and changelog changes on `main` and push.

## 3. Run local verification on macOS

Run these commands from the repository root:

```bash
(cd snifleaf-core && cargo test --locked)
./scripts/build-rust-core.sh --release --universal
lipo -archs snifleaf-core/build/macos/Release/libsnifleaf_core.a
make build-release
make test
```

Confirm that `lipo -archs` prints both `x86_64` and `arm64` and that every test scheme passes.

## 4. Tag and push to trigger the release workflow

```bash
git tag -a v0.1.0 -m "Release v0.1.0"
git push origin v0.1.0
```

GitHub Actions will run `.github/workflows/release.yml`, build the universal Release archive, sign and notarize the app and DMG when secrets are configured, and publish the GitHub Release with the `.dmg` and `.zip` assets.

## 5. Verify the published release

1. Download the published `.dmg` on a clean Mac or another user account.
2. Open the DMG, drag `SnifLeaf-macOS.app` to `/Applications`, and launch it.
3. If signed and notarized, verify Gatekeeper with `spctl --assess --type execute --verbose=4 /Applications/SnifLeaf-macOS.app`.
