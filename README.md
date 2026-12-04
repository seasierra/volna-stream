# VolnaStream

A searchable desktop database of movies and series, with a torrent client and player for magnet links you
paste yourself. Built with Flutter, media_kit (libmpv) and librqbit.

## Requirements

- Flutter 3.50 or later, Rust (MSVC toolchain), Visual Studio C++ Build Tools with a Windows SDK and CMake
- Windows Developer Mode, which Flutter needs to build apps with plugins
- A free API key from [The Movie Database](https://www.themoviedb.org/settings/api), entered in the app with
  **Add TMDB key**. It is saved in `tmdb.dat`, encrypted by Windows for your user.

## Run

    flutter run -d windows

## Build

    flutter build windows --release

The app is the whole folder `build\windows\x64\runner\Release`. The build compiles the Rust core with cargo
and downloads libmpv.

## Portable executable

    .\build-portable.ps1

builds `dist\VolnaStream.exe`, the whole app in one file. It unpacks the program into
`%APPDATA%\dev.volnastream\app` and uses the same data folders as any other build. The file is unsigned, so
Smart App Control, when on, blocks it.

## Use

Search by name, or pick genres under **My sections** and browse them. The panel at the right describes the
selected title. The Watch later button, in the list and in the panel, keeps a title in a list, opened by the
star in the top bar.

The app finds no torrents. Paste a magnet link for the selected title, in the panel, or on its own under
**Downloads**. The round button on the picture then plays it. Start, Pause and Stop control the download:
Start fetches all the torrent's videos, and Stop, pressed twice, removes the torrent and deletes its files.
Download and share only what you have the right to. Like any torrent client, the app uploads to other peers
while it downloads, and they can see your address.

## Test

    flutter test
    cargo test --manifest-path core/Cargo.toml

## Layout

- `lib/` interface; `backend.dart` talks to the core, `player.dart` plays
- `core/src/catalog.rs` search and title pages from The Movie Database
- `core/src/torrent.rs` librqbit session and local streaming server
- `core/src/swarm.rs` tells trackers when a torrent stops, and remembers its peers for the next start
- `core/src/api.rs` the commands the interface calls, on a private loopback address
- `windows/` runner; its `CMakeLists.txt` also builds the core

## Data

- `%LOCALAPPDATA%\dev.volnastream\downloads` files; the `session` folder beside it holds the torrent list,
  including any tracker passkeys in your links, so do not share it
- `%LOCALAPPDATA%\dev.volnastream\player.log` log of the latest playback
- `%LOCALAPPDATA%\dev.volnastream\torrents.log` what was asked of the torrents, what failed and when each one
  changed state
- `%APPDATA%\dev.volnastream\settings.json` your sections, recent searches, watch later list and the magnet
  links you pasted

This product uses the TMDB API but is not endorsed or certified by TMDB.
