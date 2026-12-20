# NVIDIA Shield setup

Keeps the Shield's app clean-up and settings, so they can be put back after a factory
reset. It shares `../adb-tv.sh` with the TV's scripts.

```bash
nix shell nixpkgs#android-tools nixpkgs#gawk
export TV_ADDR=<shield address>
export TV_JUMP=<ssh host>      # only if this machine cannot reach the Shield itself

./save.sh                      # writes data/settings.tsv; changes nothing
./restore.sh                   # compares only
./restore.sh --apply           # puts everything back
```

## After a factory reset

1. Finish the Shield's own setup: network, remote, Google account.
2. Install Projectivy Launcher, and open it once. `restore.sh` stops without it, because
   it switches Google's home screen off.
3. Turn on Developer options and network debugging, connect, and accept the prompt on
   screen. Home Assistant's Android TV Remote connection needs pairing again too.
4. `./restore.sh --apply`, then restart the Shield.
5. Run `./restore.sh` again after a while: the Shield's own setup can install apps such
   as Netflix late. Apply once more if it lists any.
6. Install Kodi and SmartTube, and sign in again.

## What it does

- Makes Projectivy the home screen.
- Switches Google's home screen off, and back on if Projectivy does not take over.
- Deletes the apps in `data/apps-deleted.txt`, and switches off the built-in ones in
  `data/apps-off.txt`. Both refuse an app the device is known to need.
- Writes `data/settings.tsv`: animation speed, HDMI control, game mode (ALLM), upscaling,
  fan, the remote's menu button, sleep, screensaver, click sounds, Wi-Fi scanning, and
  Android backup off. It also sets Projectivy's accessibility service, which handles the
  Home button, replacing any other accessibility service.
- Switches Wi-Fi off, only while the Shield is using a network cable.

To switch the built-in apps back on:
`../tcl-tv/apps.sh --undo "$PWD/data/apps-off.txt"`. NVIDIA's updater is among them, so
the Shield gets no system updates until it is on again.

## Not covered

- Kodi, Projectivy and SmartTube: their logins and settings. A Kodi copy holds passwords,
  so it does not belong in this public repo.
- The video output mode (resolution, HDR, colour), which the Shield keeps where ADB
  cannot write it, and volume and Bluetooth pairings.
- Location, NVIDIA's data collection, time zone and the device's name, which its setup asks
  for.
