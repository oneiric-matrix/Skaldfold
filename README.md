<div align="center">

# ᛊ Skaldfold

<p align="center">
  <strong>A comic-book-themed `.cbr` &amp; `.cbz` reader for Android, iOS, and iPadOS with a Nordic rune aesthetic, offline-first library management, and zero-cost cross-device sync.</strong>
</p>

[![Branch Progression](https://img.shields.io/badge/git-dev%20%E2%86%92%20unit%20%E2%86%92%20main-blueviolet?style=for-the-badge&logo=git)](./docs/BRANCHING_GUIDE.md)
[![Status Board](https://img.shields.io/badge/project-6--stage%20lifecycle-blue?style=for-the-badge&logo=github)](./docs/ISSUE_LIFECYCLE.md)
[![Unit Tests](https://img.shields.io/badge/tests-100%25%20logic%20coverage-brightgreen?style=for-the-badge&logo=checkmarx)](./docs/NEW_REPO_SETUP.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg?style=for-the-badge)](LICENSE)

---

</div>

## 💡 The Idea

### Overview
**Skaldfold** brings a crisp, comic-book-inspired reading experience across **Android**, **iOS**, and **iPadOS**, defaulting to **dark mode** (with a Light/Dark toggle in Settings) and featuring a **Nordic rune** brand emblem. Users can organize comics from local folders, Google Drive, and iCloud Drive into a unified library with reading queues, reading lists, lazy offline caching, and **\$0/mo** cross-device sync.

### Key Highlights & Features
* 📚 **Unified Library & Rescan**: Automatically scans linked folders on app load and on manual **Rescan**. Missing comics stay visible greyed out and non-interactive (preserving progress and list memberships) and auto-relink if restored.
* 🗂️ **`.cbz` & `.cbr` (RAR4/RAR5) Support**: Equal first-class support with `ComicInfo.xml` metadata & cover extraction (`FrontCover` tag → cover filename match → natural-sorted first image → Nordic rune placeholder).
* 📖 **Smooth Comic Reader**: LTR default with global/per-comic RTL (manga) toggle, single-page on phone and optional dual-page spread on iPad landscape, pinch-to-zoom, and single-tap overlay toggle for the back button.
* ☁️ **In-App Cloud Folder Browsing & 2 GB LRU Cache**: Browse Google Drive folders in-app (and iCloud Drive via native Files picker on sideloaded builds). Cloud comics download lazily on first open and auto-evict least-recently-read files when exceeding the configurable cache limit (2 GB default).
* 🔄 **Zero-Cost Sync (\$0/mo)**: Local-first SQLite combined with **LAN P2P (mDNS)** for same-Wi-Fi sync and **Google Drive `appDataFolder`** (`skaldfold-sync.json`) for async cross-device sync.
* 📦 **Easy Testing Distribution**: GitHub Actions builds both an Android **`.apk`** and an unsigned iPadOS **`.ipa`** ready for **Sideloadly**.

---

## 🛠️ Tech Stack & Architecture

| Component | Technology | Purpose |
| :--- | :--- | :--- |
| **App Framework** | Flutter (Dart 3.9 / Flutter 3.35.1) | Single codebase for Android, iOS & iPadOS with responsive phone/tablet UI |
| **State Management** | Riverpod | Compile-safe reactive state for scans, downloads, sync & reader |
| **Navigation** | `go_router` | Declarative routing with back-button rules & deep links |
| **Local Database** | Drift (SQLite) | Local-first reactive store for library, progress, queues, lists & LRU cache |
| **Archives** | `archive` (`.cbz`) + `libunrar` via Dart FFI (`.cbr`) | On-demand ZIP & RAR4/RAR5 extraction without loading full archives into RAM |
| **Metadata** | `xml` (Dart) | `ComicInfo.xml` parsing for title, author, page count & cover hint |
| **Cloud Storage** | Google Drive API v3 + iOS Files / iCloud | In-app Drive folder browser & Sideloadly-compatible iCloud picker |
| **Sync (\$0/mo)** | Google Drive `appDataFolder` + mDNS (`bonsoir`) + local HTTP/WS | Async cloud snapshot + instant same-Wi-Fi P2P sync (LWW timestamps) |
| **CI/CD** | GitHub Actions | Automated `flutter test`, Android `.apk` (Ubuntu), and unsigned `.ipa` (macOS) |

```text
[Device A SQLite (Drift)]
   ├── Same Wi-Fi?  ──► mDNS discovery (_skaldfold._tcp) ──► Direct P2P merge (LWW) ──► [Device B SQLite]
   └── Apart / Cloud ──► Google Drive appDataFolder (skaldfold-sync.json) ◄──────────── [Device B SQLite]
```

---

## 🏗️ Build & Engineering Rules

This repository strictly enforces the **Oneiric Engineering Standards**:

### 1. Strict Branch Hierarchy
```text
dev/* ──(Automated PR)──> unit ──(Manual)──> quality ──(Manual)──> integration ──(Manual)──> nightly ──(Manual)──> main
```
* 📖 *Full details*: [`docs/BRANCHING_GUIDE.md`](./docs/BRANCHING_GUIDE.md)

### 2. Issue Lifecycle & Board Management
* Prefix every issue title with `[Gen]` (e.g., `[Gen][FEATURE]: ...`).
* 6-stage lifecycle: `Triaging ──> In Progress ──> In Review ──> Auto-Testing ──> Manual Testing ──> Done`.
* 📖 *Full details*: [`docs/ISSUE_LIFECYCLE.md`](./docs/ISSUE_LIFECYCLE.md)

### 3. Unit Test Coverage & 6-Pillar Code Review
* 100% logic path coverage and automated 6-pillar review before merging `dev/*` into `unit`.

---

## 🚀 Getting Started

### Prerequisites
* [Flutter](https://docs.flutter.dev/get-started/install) (`>= 3.35.1`)
* [Git](https://git-scm.com/)

### Local Development
```bash
git clone https://github.com/oneiric-matrix/Skaldfold.git
cd Skaldfold
flutter pub get
flutter analyze
flutter test --coverage
flutter run
```

### Building `.apk` & Unsigned `.ipa`
Push a tag (`v*`) or trigger **Build APK & Unsigned IPA** manually in GitHub Actions to download:
* `skaldfold-android-apk` → `app-release.apk` (install directly on Android)
* `skaldfold-ios-ipa` → `Skaldfold-unsigned.ipa` (sideload onto iPad via **Sideloadly**)

---

<div align="center">
  <sub>Built with ❤️ by the <strong>Oneiric Matrix</strong> team. Powered by Antigravity.</sub>
</div>
