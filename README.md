<p align="center">
  <img src="assets/tvgo-icon-1024.png" width="128" height="128" alt="TvGo App Icon" />
</p>

<h1 align="center">TvGo</h1>

<p align="center">
  <strong>Modern, Ad-Free Global Live TV — Web App (GitHub Pages) &amp; Native Apple Silicon macOS App</strong>
</p>

<p align="center">
  <a href="https://alexjmoore83-spec.github.io/TvGo/"><img src="https://img.shields.io/badge/Live%20Web%20App-GitHub%20Pages-06B6D4?style=for-the-badge" alt="Live Web App" /></a>
  <a href="https://github.com/alexjmoore83-spec/TvGo/releases/latest/download/TvGo-v1.0.0-macOS-arm64.dmg"><img src="https://img.shields.io/badge/Download-macOS%20Apple%20Silicon%20(.dmg)-F43F5E?style=for-the-badge" alt="Download macOS DMG" /></a>
  <a href="https://github.com/alexjmoore83-spec/TvGo/releases/latest/download/TvGo-v1.0.0-AndroidTV.apk"><img src="https://img.shields.io/badge/Download-Android%20TV%20%2F%20Fire%20TV%20(.apk)-10B981?style=for-the-badge" alt="Download Android TV APK" /></a>
  <img src="https://img.shields.io/badge/Countries-172-8B5CF6?style=for-the-badge" alt="172 Countries" />
</p>

---

**TvGo** is a fast, modern live television player built as a zero-backend **GitHub Pages static web app** (`docs/`), a **native Apple Silicon SwiftUI + AVKit macOS app** (`macos/`), and a **native Android TV / Fire TV Kotlin + Media3 app** (`android/`). Every channel is live-tested (playlist, variant, media segment, and CORS headers) and organized cleanly by country, with built-in **Ad Shield** protection and full **Dark & Light Mode** support.

## Live Demo & Downloads

- **Web App (GitHub Pages)**: [https://alexjmoore83-spec.github.io/TvGo/](https://alexjmoore83-spec.github.io/TvGo/) *(also works in Smart TV browsers on Samsung Tizen & LG webOS)*
- **Apple Silicon macOS App (`.dmg`)**: [Download TvGo-v1.0.0-macOS-arm64.dmg](https://github.com/alexjmoore83-spec/TvGo/releases/latest/download/TvGo-v1.0.0-macOS-arm64.dmg) (macOS 14+, Apple Silicon `arm64`)
  - Open the `.dmg`, drag **TvGo** into **Applications**. (Since it is ad-hoc signed, if macOS Gatekeeper asks on first launch, run `xattr -cr /Applications/TvGo.app` or use **System Settings → Privacy & Security → Open Anyway**.)
- **Android TV / Google TV / Onn Box / Amazon Fire Stick (`.apk`)**: [Download TvGo-v1.0.0-AndroidTV.apk](https://github.com/alexjmoore83-spec/TvGo/releases/latest/download/TvGo-v1.0.0-AndroidTV.apk)
  - Sideload via **Downloader** app or `adb install TvGo-v1.0.0-AndroidTV.apk`. Supports full D-pad remote navigation (`▲/▼` channel zapping in fullscreen, favorites, dark/light mode, and Media3 ExoPlayer Ad Shield).
  - *Note for Samsung & LG TVs*: Samsung TVs run Tizen and LG TVs run webOS rather than Android; use the Web App in your TV browser or connect an Onn Android TV box / Fire TV Stick / Google TV streamer to run the APK.

## Screenshots

### Dark Mode
![TvGo Web App Dark Mode](assets/screenshots/web-dark-mode.png)

### Light Mode
![TvGo Web App Light Mode](assets/screenshots/web-light-mode.png)

### Live Ad-Free Playback
![TvGo Live Playback](assets/screenshots/web-live-playback.png)

## Key Features

- **4,867 Live-Verified Channels Across 173 Countries**:
  - Includes expanded full-country lists for **United States (1,379)**, **Iran (446)**, **Italy (329)**, **United Kingdom (206)**, **Turkey (204)**, **France (192)**, **Germany (155)**, **Canada (129)**, and **Australia (61)**, plus 164 more countries (`4,434` CORS-verified for direct browser playback).
- **Built-In TvGo Ad Shield**:
  - **Web (`docs/app.js`)**: Custom `hls.js` loader (`AdBlockHlsLoader`) strips `#EXT-X-CUE-OUT` / `#EXT-X-CUE-IN` (SCTE-35), ad `#EXT-X-DATERANGE` interstitials, and `#EXT-X-DISCONTINUITY` SSAI ad pods before parsing, and intercepts ad/tracker requests in `fetch` & `XHR`.
  - **macOS (`macos/TvGo/AdShieldProxy.swift`)**: Local loopback HLS proxy (`127.0.0.1`) structurally strips SSAI ad segments before hardware-accelerated `AVPlayer` decoding, with automatic direct fallback.
- **Dark & Light Themes**: Instant `System`, `Dark`, and `Light` theme switching with multicolor glassmorphic accents matching the TvGo icon.
- **Country & Category Browsing**: Filter by country flag chips or the full-country picker modal, category tags (`News`, `Movies`, `Sports`, `Entertainment`, `Music`, `Kids`, `Documentary`, etc.), instant search (`/`), Favorites, Recently Watched, Picture-in-Picture, Theater mode, and quality selection.

## Native Apple Silicon macOS App

Build and bundle `build/TvGo.app` (`arm64`, macOS 14+):

```bash
chmod +x scripts/build-macos-app.sh
./scripts/build-macos-app.sh
open build/TvGo.app
```

## Refreshing & Live-Testing Channels

Re-probe streams from `mahvareh-online`, `freetvgarden-data-v2`, `iptv-org`, `Free-TV/IPTV`, `DarkNamaTv/FaTv`, `persiana-tv-epg`, and `Efeisot/iptv`:

```bash
python3 scripts/verify_channels.py
```

## Sources & Credits

Inspired by and sourced from open community IPTV catalogs including [mahvareh-online](https://github.com/mahvareh-online/mahvareh-online) and [freetvgarden-data-v2](https://github.com/abhijeet620380/freetvgarden-data-v2).
