# Contributing

Thank you for your help. Everybody can open an [issue](https://github.com/Metzograf/lysbord/issues/new/choose) for a bug or an idea.

Only invited collaborators can open pull requests. If you want to write code, say so in the issue. Please read the [code of conduct](CODE_OF_CONDUCT.md).

## Set up

You need macOS 26 or later and Xcode with Swift 6.2 or later.

```bash
swift test          # unit tests
scripts/build.sh    # build/Lysbord.app
```

## Structure

| Path | Content |
|---|---|
| `Sources/LysbordKit` | Analysis, database, models and deletion. No user interface. |
| `Sources/Lysbord` | The SwiftUI app |
| `Sources/lysbord-bench` | Command line tool that makes test photos and measures the detection |
| `Tests` | Unit tests for `LysbordKit` |
| `Languages` | All texts in nine languages |
| `Icon` | App icon |
| `scripts` | Build, disk image |

## Test the app without your own photos

These commands make a folder with test photos and a test version of the app. The test version has its own bundle identifier and its own data folder.

```bash
swift run lysbord-bench create /tmp/photos
TESTBED=1 scripts/build.sh
LYSBORD_DATA=/tmp/data LYSBORD_FOLDER=/tmp/photos build/testbed/Lysbord.app/Contents/MacOS/Lysbord
```

> [!CAUTION]
> The test version can delete files in the test folder. Do not use a folder with your own photos.

Set `LYSBORD_SHOTS` to a folder, and the test version saves a picture of each view and exits. `Snapshots.swift` shows all options.

## Rules

- The app deletes only photos that the user confirmed. A change to `moveToTrash` or `Burst.swift` needs a test.
- The app sends no data about the user or the Mac. The only automatic request asks GitHub for new versions. Do not add telemetry.
- Each new text needs all nine languages in `Languages/Localizable.xcstrings`. A test checks this.
- Keep the user interface short. Put an explanation behind an info symbol.
- Do not commit photos, databases or model files.
- With a pull request, you agree that your change gets the license of this project.

## Release a version

1. Add the version to `CHANGELOG.md`. The app shows these points to the user before and after the update, and GitHub shows them with the release.
2. Make a tag on `main` and push it:

   ```bash
   git tag v1.14.0
   git push origin v1.14.0
   ```

GitHub Actions then runs the tests, builds the disk image and publishes the release. The version number of the app comes from the tag.

To test the packaging without a release, start the "Release" workflow manually on GitHub. It signs the app only on `main`.

### Sign and notarize the app

The workflow signs the app and Apple notarizes it. For this, the "release" environment of the repository has five secrets. Without them, the app gets an ad-hoc signature and macOS blocks its first start. You need a membership in the Apple Developer Program.

1. In the Xcode settings, open your account, then "Manage Certificates". Add a "Developer ID Application" certificate.
2. Export this certificate as a `.p12` file with a password.
3. In App Store Connect, open "Users and Access", "Integrations", "App Store Connect API". Make a team key with the "Developer" role and download the `.p8` file. You can download it only one time.
4. Set the secrets. Type the password and the two IDs when `gh` asks for them:

   ```bash
   base64 -i certificate.p12 | gh secret set DEVELOPER_ID_P12 --env release
   gh secret set DEVELOPER_ID_PASSWORD --env release
   base64 -i AuthKey_XXXXXXXXXX.p8 | gh secret set NOTARY_KEY --env release
   gh secret set NOTARY_KEY_ID --env release
   gh secret set NOTARY_ISSUER_ID --env release
   ```

Keep both files in a safe place. Do not add them to the repository.
