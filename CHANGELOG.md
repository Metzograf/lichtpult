# Changelog

This project uses [Semantic Versioning](https://semver.org). Each version has a git tag such as `v1.14.0`.

## 1.17.0

### Added

- Videos play in the large view. Press the play button or the space bar. A video that is only in iCloud loads when you play it.

## 1.16.0

### Added

- Lysbord finds new versions on its own and installs them with one click. You can switch off the automatic check in Settings.
- The changelog is now in Settings.

## 1.15.0

### Changed

- Lichtpult is now called Lysbord. At the first start, the app takes over your database, model and settings. macOS asks for access to your photos again.

## 1.14.0

### Added

- A first start in three steps: allow access to your photos, choose an image model, start the scan. The model loads in the background.
- The sidebar shows the progress of the model download.
- Disk image with a signed app that Apple notarized.
- Feedback by email. After a crash, the app asks one time if you want to send a report. You see the full text and send it yourself.

### Security

- A decision never applies to a different photo that was saved at the same path. The app compares the date and the size of the file.
- The deletion does not follow links out of the open folder.
- The app cleans deleted data out of the database files on the disk.
- The database of each folder has a name without collisions. The app takes over existing databases.
- The scan does not download files that are only in the cloud.
- Downloads stop at the expected size.

## 1.13.0

The first version in this changelog.
