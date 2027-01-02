# Lysbord

<img src="Icon/Lysbord.iconset/icon_128x128@2x.png" width="128" alt="Lysbord icon">

Lysbord is a Mac app that helps you clean your photo library.
It finds photos that you possibly do not need.
You decide which photos to delete.

You can see the app and try some parts of it at [lysbord.com](https://lysbord.com).

![The overview of Lysbord with the number of photos that could go](docs/overview.jpg)

The app analyzes your photos on your Mac. It does not upload them.
It has English, German, Spanish, French, Ukrainian, Russian, Simplified Chinese, Hindi and Japanese texts.

## Install the app

You need a Mac with Apple silicon and macOS 26 or later.

1. Download the newest `.dmg` file from [Releases](https://github.com/Metzograf/lysbord/releases/latest).
2. Open the file and move Lysbord to "Applications".
3. Open Lysbord. macOS asks you to confirm the first start, because the app is from the internet.

The app has a Developer ID signature, and Apple notarized it.

Up to version 1.14, the name of the app was Lichtpult. Quit Lichtpult before you open Lysbord. Lysbord then takes over your data and settings. You can delete the old app.

## The first start

The app asks you for three things:

1. **Access to your photos.** Allow full access. You can also choose a folder instead of the photo library.
2. **An image model.** "SigLIP 2 Base" is sufficient for most searches. The download is approximately 356 MB. You can also continue without a model.
3. **The start of the scan.** You can use the app during the scan. The model loads in the background.

You can change the model later in the settings.

## What the app finds

| Label in the app | Content |
|---|---|
| "Blurred" | Blurred photos |
| "Black" | Black photos |
| "Too bright" | Photos with too much light |
| "Empty or covered" | Empty photos, or photos with a covered lens |
| "Smudged lens" | Photos from a dirty lens |
| "Scenes" | Many photos of the same scene |
| "Duplicates" | Photos that are almost the same |
| "Reminder photos" | Photos that had a short-term purpose, such as a parking space or a price tag |
| "Receipts and notes" | Receipts and notes |
| "Screenshots" | Screenshots |
| "Large videos" | Videos of 100 MB or more. You can change this limit. |

The app has two more pages:

- **"Search"** finds photos that agree with your description.
- **"For you"** learns from your decisions and suggests photos to delete.

"Search", "For you" and "Reminder photos" use the image model.

![Scenes: the app suggests the best photo of each scene](docs/scenes.jpg)

## Use the app

1. Select a group on the left side.
2. Click a photo to make it larger. This click does not mark the photo.
3. Press `K` to keep the photo. Press `X` to put it in the tray.
4. Open the tray and examine the photos.
5. Delete the photos and confirm.

### Keyboard shortcuts

| Key | Function |
|---|---|
| Arrow keys | Go to a different photo |
| `Space` | Open or close the large view |
| `K` | Keep the photo |
| `X` | Put the photo in the tray, or remove it from the tray |
| `⌘Z` | Undo the last mark |
| `⌘[` | Go back |
| `⌘1` | Overview |
| `⌘2` | "Scenes" |
| `⌘3` | Tray |
| `⌘4` | "Reminder photos" |
| `⌘5` | "For you" |
| `⌘F` | Search |
| `⌘R` | Find new photos |
| `⌘O` | Open a folder |

## How deletion works

> [!WARNING]
> If you use iCloud Photos, a deleted photo disappears from all your devices.

- The app deletes only the photos in the tray, and only after you confirm.
- For the photo library, macOS then asks you again.
- Deleted photos go to "Recently Deleted" in the Photos app. You can restore them there for up to 30 days.
- iCloud storage becomes free only after the photos leave "Recently Deleted".
- If you use a folder, the files go to the Trash.
- If a cloud service synchronizes the folder, the files also disappear from your other devices.

### Burst photos

A burst is a series of photos that the camera takes quickly.
One photo of each burst is the key photo.
In our test, the deletion of the key photo also deleted all other photos of the burst.
We did this test in the iOS 26.3 simulator. We did not do it on macOS.

For this reason, the app keeps the key photo if you keep other photos of the burst.
The first time that you delete only a part of a burst, the app uses only one burst.
The app then makes sure that the other photos are still there.

## Privacy

- The app has no user account and no telemetry.
- Feedback and crash reports are optional. The app prepares an email and shows you the technical details. You send the email yourself.
- A crash report contains the app version, the macOS version, the Mac model and the program steps before the crash. It does not contain photos, file names or folders.
- The app stores its data in `~/Library/Application Support/Lysbord`. It does not copy your photos.
- The app uses the network only for these tasks:
  - It downloads the image model from Hugging Face after you choose it.
  - It gets a larger version of a photo from iCloud when you open the large view.
  - It gets a video from iCloud when you play it.
  - It asks GitHub for a new version at each start and once a day. GitHub sees your IP address. You can switch this off in the settings.
  - It downloads an update from GitHub after you click "Update and restart".
  - It gets missing previews from iCloud during a scan. This option is off by default.
- A folder can be in iCloud Drive or in a different cloud service. The app obeys the same rules for photos that are not on your Mac.
- If you reset what the app learned, the app removes this data from its database. This applies only to the library or folder that is open. Backups can still contain the data.

## How the app works

- **Exposure and sharpness:** The app measures the pixels (`Quality.swift`). Image noise can make a blurred photo look sharp to this measurement. Thus, SigLIP 2 Base gives a second signal (`BlurHint.swift`). It also uses the Vision framework from Apple.
- **Scenes and duplicates:** The app compares image vectors from the Vision framework (`Grouping.swift`). A vector is a list of numbers that describes a photo.
- **Search:** SigLIP 2 makes vectors from photos and from text. It runs with Core ML (`SigLIP.swift`).
- **Photos with a short-term purpose:** The app compares each photo with 34 subjects (`Purpose.swift`).
- **Personal suggestions:** A small model learns from your decisions (`Taste.swift`). It needs a minimum of 25 photos to keep and 25 photos to delete. It makes suggestions only if it passes a test with your earlier decisions.
- **Data:** The app keeps its results in an SQLite database (`Store.swift`).
- **Languages:** All texts are in `Languages/Localizable.xcstrings`. You can edit this file with Xcode.

The app is written in Swift and SwiftUI. It does not use third-party Swift packages.

## Build the app

You need Xcode with Swift 6.2 or later.

```bash
swift test
scripts/build.sh
open build/Lysbord.app
```

The script signs the app with your "Apple Development" certificate.
If you do not have this certificate, the script makes an ad-hoc signature.
macOS can then ask for access to your photos again after each build.

[CONTRIBUTING.md](CONTRIBUTING.md) explains the structure of the code, and how to test the app without your own photos.
[SECURITY.md](SECURITY.md) explains how to report a security problem.

## Limits

- We did not test the app on Intel Macs. The disk image does not support them.
- We did not test the larger model, "SigLIP 2 So400m" (1.57 GB).

## License

[MIT](LICENSE). See [THIRD_PARTY.md](THIRD_PARTY.md) for the image models, the name and the icon.
