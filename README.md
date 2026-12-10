# Link Downloader (Flutter, Material 3)

Paste a social media link, tap **Download**, and the video/photo is saved to your Gallery (album "Link Downloader").

- **YouTube** and **direct file links** work out of the box (on-device).
- **TikTok, Instagram, Facebook, X, Reddit…** need a cobalt-compatible server
  (https://github.com/imputnet/cobalt). Self-host one, then put its URL in the app's Settings.

## Get the APK (no Flutter install needed)
1. Create an empty GitHub repo and upload this folder's contents (keep the `.github` folder).
2. Open the repo's **Actions** tab → **Build APK** runs automatically (≈5–8 min).
3. Open the finished run → download **link-downloader-apk** → unzip → install `app-release.apk`
   on your phone (allow "Install unknown apps").

## Build locally instead
```
flutter create --platforms=android --org com.linkdownloader --project-name link_downloader .
python3 tool/patch_android.py
flutter build apk --release
```

Only download content you own or have permission to save.
