# Lichtpult

<img src="Symbol/Lichtpult.iconset/icon_128x128@2x.png" width="128" alt="Lichtpult icon">

Lichtpult is a Mac app that helps you clean your photo library.
It finds photos that you possibly do not need.
You decide which photos to delete.

The app analyzes your photos on your Mac. It does not upload them.
The user interface uses the language of your Mac.
The languages are English, German, Spanish, French, Ukrainian, Russian, Simplified Chinese, Hindi and Japanese.
For all other languages, the app uses English.
This README shows the English labels in quotation marks.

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

"Search", "For you" and "Reminder photos" use an AI model. See [Install the AI model](#install-the-ai-model).

## Requirements

- macOS 26 or later
- A Mac with Apple silicon. We did not test the app on Intel Macs.
- Xcode with Swift 6.2 or later, to build the app

## Build the app

1. Clone this repository.
2. Open Terminal in the folder of the repository.
3. Run this command:

   ```bash
   scripts/bauen.sh
   ```

4. Open the app:

   ```bash
   open build/Lichtpult.app
   ```

The script signs the app with your "Apple Development" certificate.
If you do not have this certificate, the script makes an ad-hoc signature.
macOS can then ask for access to your photos again after each build.

## Use the app

1. Click "Open Photos library" to use your photo library. To use a folder, click "Choose folder …".
2. If macOS asks for access to your photos, allow full access.
3. Wait until the scan is complete. You can stop the scan and continue it later.
4. Select a group on the left side.
5. Click a photo to make it larger. This click does not mark the photo.
6. Press `K` to keep the photo. Press `X` to put it in the tray.
7. Open the tray and examine the photos.
8. Delete the photos and confirm.

### Install the AI model

The app does not download the AI model automatically.

1. Open the settings with `⌘,`.
2. Find "SigLIP 2 Base" and click "Download". The download is approximately 356 MB.

The settings also show a larger model, "SigLIP 2 So400m" (1.57 GB). We did not test this model.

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
- The app stores its data in `~/Library/Application Support/Lichtpult`. It does not copy your photos.
- The app uses the network only for these tasks:
  - It downloads an AI model from Hugging Face when you click the button.
  - It gets a larger version of a photo from iCloud when you open the large view.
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

## Tests

Run the unit tests:

```bash
swift test
```

You can also test the app without your photo library. These commands make test photos and a special test version of the app:

```bash
swift build
.build/debug/lichtpult-werkbank erzeugen /tmp/bilder
PRUEFSTAND=1 scripts/bauen.sh
LICHTPULT_ABLAGE=/tmp/ablage LICHTPULT_ORDNER=/tmp/bilder build/pruefstand/Lichtpult.app/Contents/MacOS/Lichtpult
```

> [!CAUTION]
> The test version can delete files in the test folder. Do not use a folder that contains your own photos.

## License

This repository does not have a license yet.

---

This README follows the writing rules of ASD-STE100 Simplified Technical English. We did not check each word against the official dictionary.
