# Kodi on the NVIDIA Shield

A home screen for Kodi 21: your own rows from the Jellyfin library, Seerr's Discover rows
under them, and pages for titles and people laid out like Seerr's.

```text
kodi/
├── build.sh               # makes the Melange skin out of the Estuary inside Kodi
├── mark.sh                # draws the round Melange mark build.sh and the Projectivy card use
├── skin/                  # what Melange changes in Estuary
├── plugin.video.melange/  # the rows, the pages, Seerr, scores and the next episode
├── rules_test.py          # python3 -B rules_test.py
├── grid_test.py           # python3 -B grid_test.py
└── pages_test.py          # python3 -B pages_test.py
```

## Build

`./build.sh <skin.estuary folder> <plugin.video.jellyfin folder> <output folder>`, with
`nix shell nixpkgs#imagemagick`. It writes `skin.melange/` and `splash.jpg`.

Estuary is `assets/addons/skin.estuary` inside Kodi's APK. The Jellyfin add-on comes from
`https://kodi.jellyfin.org`. Neither is kept here.

## Install

There is no install script yet. With Kodi closed, copy into
`/sdcard/Android/data/org.xbmc.kodi/files/.kodi/`:

1. `skin.melange/`, `plugin.video.melange/`, the Jellyfin add-on and what it needs into
   `addons/`: `script.module.` certifi, chardet, dateutil, idna, requests, six,
   typing_extensions, urllib3 and websocket, from Kodi's mirror.
2. `splash.jpg` into `media/`.

Then in Kodi:

- Enable the add-ons and choose the Melange skin.
- Sign in to Jellyfin, in "Add-on" mode, and turn its connection message off.
- Set Melange's "Address" setting to Seerr's, then choose "Connect Seerr" on the home page
  and approve the code in Jellyfin.
- Audio: device and passthrough device "Kodi IEC packer", 7.1 channels, passthrough for
  AC3, E-AC3, DTS, DTS-HD and TrueHD. Video: adjust refresh rate on start and stop.

YouTube and trailers open SmartTube, which has to be installed.

## From the earlier names

The skin was called Sunset (`skin.sunset`) and the add-on Home rows (`plugin.video.homerows`). To
move a Kodi that has them, with Kodi closed: rename both folders in `addons/` and in
`userdata/addon_data/` to `skin.melange` and `plugin.video.melange`, put the new build in
`addons/`, change `lookandfeel.skin` in `userdata/guisettings.xml`, and rename the two ids in the
`installed` table of `userdata/Database/Addons33.db`. Back it up first.

## What stays on the Shield

The Seerr session, and the Jellyfin add-on's sign-in, which Melange also reads to ask
Jellyfin what is in a file.

The score icons are from Seerr (MIT); the marks belong to their owners.
