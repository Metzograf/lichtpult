# Contributing

Thank you for your help. For a larger change, open an issue first, so that we can discuss it before you write code.

## Set up

You need macOS 26 or later and Xcode with Swift 6.2 or later.

```bash
swift test          # unit tests
scripts/build.sh    # build/Lichtpult.app
```

## Structure

| Path | Content |
|---|---|
| `Sources/LichtpultKit` | Analysis, database, models and deletion. No user interface. |
| `Sources/Lichtpult` | The SwiftUI app |
| `Sources/lichtpult-bench` | Command line tool that makes test photos and measures the detection |
| `Tests` | Unit tests for `LichtpultKit` |
| `Languages` | All texts in nine languages |
| `Icon` | App icon |
| `scripts` | Build, disk image |

## Test the app without your own photos

These commands make a folder with test photos and a test version of the app. The test version has its own bundle identifier and its own data folder.

```bash
swift run lichtpult-bench create /tmp/photos
TESTBED=1 scripts/build.sh
LICHTPULT_DATA=/tmp/data LICHTPULT_FOLDER=/tmp/photos build/testbed/Lichtpult.app/Contents/MacOS/Lichtpult
```

> [!CAUTION]
> The test version can delete files in the test folder. Do not use a folder with your own photos.

Set `LICHTPULT_SHOTS` to a folder, and the test version saves a picture of each view and exits. `Snapshots.swift` shows all options.

## Rules

- The app deletes only photos that the user confirmed. A change to `moveToTrash` or `Burst.swift` needs a test.
- Nothing leaves the Mac. Do not add telemetry.
- Each new text needs all nine languages in `Languages/Localizable.xcstrings`. A test checks this.
- Keep the user interface short. Put an explanation behind an info symbol.
- Do not commit photos, databases or model files.

## Release a version

1. Add the version to `CHANGELOG.md`.
2. Make a tag on `main` and push it:

   ```bash
   git tag v1.14.0
   git push origin v1.14.0
   ```

GitHub Actions then runs the tests, builds the disk image and publishes the release. The version number of the app comes from the tag.

The release has an ad-hoc signature until the repository has the secrets for an Apple Developer account. `.github/workflows/release.yml` lists them. With these secrets, the workflow signs the app and Apple notarizes it.
