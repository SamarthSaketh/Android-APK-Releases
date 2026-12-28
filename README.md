# Android APK Releases

Public Android APK downloads for my apps.

APK files are attached to **[Releases](../../releases)**, not stored in this repository. Each folder here holds the notes and download links for one app.

## Apps

| App | Folder | Latest download |
| --- | --- | --- |
| CloudSentinel | [cloudsentinel](cloudsentinel) | [Latest release](../../releases?q=cloudsentinel) |
| English Together | [english-together](english-together) | — |
| Japa Counter | [japa-counter](japa-counter) | [Latest release](../../releases?q=japa-counter) |
| MealLedger | [mealledger](mealledger) | — |
| MedRemind | [medremind](medremind) | — |
| Monevia | [monevia](monevia) | — |
| Notes | [notes](notes) | — |

## How releases are named

Each app has its own tag prefix, so the apps do not collide in one release list:

```
<app>-v<version>      e.g. cloudsentinel-v1.0.0
```

APK assets are named `<App>-v<version>-<build>.apk`.

Japa Counter's first three releases predate this layout and keep their plain `v1.0.x` tags.

## Installing

1. Open the app's release and download the `.apk`.
2. Allow "Install unknown apps" for your browser or file manager when Android asks.
3. Open the downloaded file and install.

If you already have the app installed and the new APK is signed with a different key, Android will refuse the update. Uninstall the old one first (this clears local data) and install again.

## Publishing a new APK

Actions → **Publish APK** → *Run workflow*. Pick the app, give the version, the build number and a direct URL to the `.apk`; the workflow downloads it, checks it really is an APK and creates the release with the file attached.
