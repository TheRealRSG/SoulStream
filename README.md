<p align="center">
  <img src="docs/branding/soulstream-logo-256.png" alt="SoulStream" width="256" height="256">
</p>

<h1 align="center">SoulStream</h1>

<p align="center">
  A native iOS music player for local files and self-hosted libraries, with SoulSync and Lidarr requests plus in-car collaborative queueing.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MPL--2.0-brightgreen.svg" alt="License: MPL 2.0"></a>
  <a href="#requirements"><img src="https://img.shields.io/badge/platform-iOS%2026.1%2B-blue.svg" alt="Platform: iOS 26.1+"></a>
  <a href="https://swift.org"><img src="https://img.shields.io/badge/Swift-6-orange.svg" alt="Swift 6"></a>
</p>

## Screenshots

| Home | Discover | Player | Album |
| :---: | :---: | :---: | :---: |
| <img src="assets/screenshots/home.jpeg" width="150"> | <img src="assets/screenshots/discover.jpeg" width="150"> | <img src="assets/screenshots/player.jpeg" width="150"> | <img src="assets/screenshots/album.jpeg" width="150"> |

## What is SoulStream?

SoulStream is a fork of [Minidisc](https://github.com/Loriage/Minidisc), a native iOS music player written in Swift and SwiftUI. Minidisc itself is a fork of [Cassette](https://github.com/CassetteLab/cassette).

SoulStream keeps Minidisc's Subsonic and OpenSubsonic playback, local files, CarPlay, and library management, and adds:

- A **Requests** tab for [SoulSync](https://github.com/Nezreka/SoulSync) and Lidarr.
- Native SoulSync `/api/v1` search, wishlist, and download status.
- Collaborative listening over Apple SharePlay and a CarPlay QR-code passenger queue. Passengers with SoulStream pair over peer-to-peer Wi-Fi and Bluetooth; passengers without the app can use a browser page served by the host iPhone.

SoulStream supports the Subsonic and OpenSubsonic APIs and works with [Navidrome](https://www.navidrome.org) and other compatible servers. Local music folders can be used on their own or alongside a server library.

## Features

**Native iOS experience**

- Native iOS 26 interface with Liquid Glass.
- Mini-player integrated into the tab bar.
- Background playback with Lock Screen and Control Center controls.
- AirPlay and CarPlay support.
- Siri and Shortcuts integration.
- Small and medium Recently Played and Now Playing widgets plus Lock Screen widgets, with shortcuts back to the player. Medium widgets can open SoulStream to play or pause.

**Playback**

- Gapless playback and crossfade.
- ReplayGain support.
- Lossless streaming and Ogg Opus support.
- Lyrics, shuffle, repeat and queue management.
- Downloads prefetch lyrics when available, including a best-effort backfill for existing downloads on an unmetered connection. Alternate lyric languages and romanization can be shown alongside the original; explicitly marked background and duet lines receive distinct styling.
- Share selected lyric lines as an image, optionally including a public server link when sharing is supported.

**Requests**

- Connect SoulSync, Lidarr, or both.
- Search SoulSync external catalogs and manage the wishlist.
- Keep the existing Lidarr artist, album, and queue tools.

**Listen together**

- Start a SharePlay session from FaceTime, Messages, or the player.
- Host a local passenger session from the iPhone or CarPlay.
- Passengers can scan a QR code with any phone camera, including the code shown on the CarPlay radio, and queue songs from a browser page served by the host iPhone. SoulStream guests can still pair with the in-app scanner.
- The guest page works on the same Wi-Fi network or the host’s Personal Hotspot. No Docker container or extra server is required.

**Privacy**

- No advertising, analytics or tracking.
- Direct communication with your music server and any enabled third-party providers. Automatic lyrics may send track metadata to LRCLIB; download prefetch can be disabled in Playback settings.
- Credentials stored in the iOS Keychain.

## Installation

### Build from source

Prerequisites:

- Xcode 26 or later on a compatible Mac.
- An Apple Developer account for signing builds on a physical device.

```bash
git clone https://github.com/TheRealRSG/SoulStream.git
cd SoulStream
open SoulStream.xcodeproj
```

1. Select your development team under **Signing & Capabilities**.
2. Enable **Group Activities** (SharePlay), **CarPlay**, Siri, and the `group.com.limitless.soulstream` App Group for the app and widget extension. CarPlay requires a [specific entitlement from Apple](https://developer.apple.com/carplay/). Register the App Group and widget bundle identifier with your signing team for physical-device builds.
3. Select an iPhone or simulator running iOS 26.1 or later.
4. Press **⌘R** to build and run.

## Requirements

- iOS 26.1 or later.
- Local music files, a Subsonic-compatible server, or both.

## Architecture

- **UI.** SwiftUI views with `@Observable` and `@MainActor` view models.
- **Services.** Swift actors such as `PlayerService`, `LibraryService`, and `SoulSyncClient`.
- **Playback.** `AudioStreamingEngine` uses a custom AudioStreaming fork.
- **Integrations.** Dedicated clients for ListenBrainz, Last.fm, AudioMuse-AI, Lidarr, Aurral, and SoulSync.
- **Collaboration.** A shared session protocol with SharePlay (`GroupActivities`) and `MultipeerConnectivity` transports.
- **Persistence.** SwiftData for application data and Keychain for credentials.
- **Concurrency.** Swift 6 with strict concurrency enabled.

## License

SoulStream is licensed under the [Mozilla Public License 2.0](LICENSE).

See [NOTICE](NOTICE) and [COPYRIGHT](COPYRIGHT) for upstream attribution to Minidisc and Cassette.

## Acknowledgments

- [Minidisc](https://github.com/Loriage/Minidisc) by NO HIT Dev, the project SoulStream is forked from.
- [Cassette](https://github.com/CassetteLab/cassette) by Mathieu Dubart, the original project Minidisc is based on.
- [SoulSync](https://github.com/Nezreka/SoulSync) for the `/api/v1` request API.
- The [Navidrome](https://www.navidrome.org) team and the [OpenSubsonic](https://opensubsonic.netlify.app) community.
