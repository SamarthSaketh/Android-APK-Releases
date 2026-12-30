# Android APK Releases

Public Android APK downloads for my apps.

APK files are attached to **[Releases](../../releases)**, not stored in this repository. Each folder here holds the notes and download links for one app.

## Apps

| App | Source | Downloads | Latest |
| --- | --- | --- | --- |
| **CloudSentinel** | [SamarthSaketh/CloudSentinel](https://github.com/SamarthSaketh/CloudSentinel) | [cloudsentinel](cloudsentinel) | [![](https://img.shields.io/github/v/release/SamarthSaketh/Android-APK-Releases?filter=cloudsentinel-v*&label=%20&color=blue)](https://github.com/SamarthSaketh/Android-APK-Releases/releases?q=cloudsentinel-v&expanded=true) |
| **English Together** | [SamarthSaketh/English-Together](https://github.com/SamarthSaketh/English-Together) | [english-together](english-together) | [![](https://img.shields.io/github/v/release/SamarthSaketh/Android-APK-Releases?filter=english-together-v*&label=%20&color=blue)](https://github.com/SamarthSaketh/Android-APK-Releases/releases?q=english-together-v&expanded=true) |
| **Japa Counter** | [SamarthSaketh/Japa-Counter](https://github.com/SamarthSaketh/Japa-Counter) | [japa-counter](japa-counter) | [![](https://img.shields.io/github/v/release/SamarthSaketh/Android-APK-Releases?filter=v*&label=%20&color=blue)](https://github.com/SamarthSaketh/Android-APK-Releases/releases) |
| **MealLedger** | [SamarthSaketh/MealLedger](https://github.com/SamarthSaketh/MealLedger) | [mealledger](mealledger) | [![](https://img.shields.io/github/v/release/SamarthSaketh/Android-APK-Releases?filter=mealledger-v*&label=%20&color=blue)](https://github.com/SamarthSaketh/Android-APK-Releases/releases?q=mealledger-v&expanded=true) |
| **MedRemind** | [SamarthSaketh/MedRemind](https://github.com/SamarthSaketh/MedRemind) | [medremind](medremind) | [![](https://img.shields.io/github/v/release/SamarthSaketh/Android-APK-Releases?filter=medremind-v*&label=%20&color=blue)](https://github.com/SamarthSaketh/Android-APK-Releases/releases?q=medremind-v&expanded=true) |
| **Monevia** | [SamarthSaketh/Monevia](https://github.com/SamarthSaketh/Monevia) | [monevia](monevia) | [![](https://img.shields.io/github/v/release/SamarthSaketh/Android-APK-Releases?filter=monevia-v*&label=%20&color=blue)](https://github.com/SamarthSaketh/Android-APK-Releases/releases?q=monevia-v&expanded=true) |
| **Notes** | [SamarthSaketh/Notes](https://github.com/SamarthSaketh/Notes) | [notes](notes) | [![](https://img.shields.io/github/v/release/SamarthSaketh/Android-APK-Releases?filter=notes-v*&label=%20&color=blue)](https://github.com/SamarthSaketh/Android-APK-Releases/releases?q=notes-v&expanded=true) |

Each app's folder holds its README and download links; the **Source** column points at the repository the app is built from (those repositories are private).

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
