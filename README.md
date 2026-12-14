# AudioAZ for iOS (Ad-Free)

Native SwiftUI iOS client for [AudioAZ](https://audioaz.com/en) — zero ads, no account required, unlimited offline downloads, and sideloadable via Flarestore or AltStore.

## Features

- **Full AudioAZ Catalog**: Home feed (Continue Listening, Curated Collections, Popular, Read-Along, CEFR English levels A1–C1, New Releases, Top Genres), instant search, browse by Genre, Author, or Language.
- **Native Audio Player**: Background playback (`AVAudioSession`), Lock Screen & Control Center (`MPNowPlayingInfoCenter` / `MPRemoteCommandCenter`), variable speed (`0.75x`–`2.0x`), customizable skip intervals, Sleep Timer (`5m`–`60m` + End of Chapter), chapter switcher, and timestamped Bookmarks.
- **Read-Along Ebook Reader**: Syncs with the currently playing chapter, works offline once downloaded, with Paper / Sepia / Dark themes, Serif / Sans typography, font size controls, and docked mini playback controls.
- **Unlimited Offline Downloads**: Download individual chapters or entire books (including read-along ebook chapters) with storage management.
- **Kids Mode & Multi-Language**: One-tap Kids Mode (children's catalog, hides mature titles), full AudioAZ language switcher, and warm cream/espresso Light & Dark themes.

## Sideloading via Flarestore / AltStore

1. **Auto-updating Source Repo (recommended)**:
   Add the `source.json` URL from the `gh-pages` branch in Flarestore:
   `https://raw.githubusercontent.com/aguoguoguo/audioaz-ios/gh-pages/source.json`
   *(Note: If the repository is private, download the `AudioAZ.ipa` directly from GitHub Actions artifacts or Releases and import it into Flarestore.)*

2. **Building Locally on macOS**:
   ```bash
   brew install xcodegen
   ./Tools/build-ipa.sh
   ```
   The unsigned IPA is output to `build/AudioAZ.ipa`.
