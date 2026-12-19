# TCL TV settings

Saves the TV's picture, sound and HDMI settings over ADB, puts them back after a
factory reset, and switches off unwanted apps. No export was found in the TV itself.

```bash
nix shell nixpkgs#android-tools nixpkgs#gawk
export TV_ADDR=<tv address>
export TV_JUMP=<ssh host>      # only if this machine cannot reach the TV itself

./save.sh                      # writes data/; several minutes, changes nothing
./restore.sh settings          # compares only
./restore.sh settings --apply  # writes, then restart the TV
./restore.sh picture           # compares the input and picture mode on screen
./restore.sh picture --apply
```

## Switching apps off

```bash
./apps.sh                      # shows which apps in data/apps-off.txt are on
./apps.sh --apply              # switches them off
./apps.sh --undo               # switches them back on
```

It refuses a list naming an app the TV is known to need. That guard is not a full list:
add apps a few at a time, then check the inputs, the remote and Home Assistant.

## After a factory reset

1. Finish the TV's own setup: network, remote, accounts. None of that is saved here.
2. Turn on Developer options and USB debugging, connect, and accept the prompt on the
   TV. Home Assistant's ADB and Android TV Remote connections need pairing again too.
3. `./restore.sh settings --apply`, then restart the TV.
4. `./restore.sh picture --apply` once for each input and mode below, with that mode on
   screen. The script writes the mode on screen, so the HDR10 and Dolby Vision ones
   are expected to need that kind of video playing.
5. Choose the picture mode for each input, and set the volume, by hand.
6. `./apps.sh --apply`, because a reset brings the apps back.

Picture settings that differ from TCL's defaults, as saved on 2026-12-19:

| Input | Mode | Number | Settings |
|---|---|---|---|
| HDMI 1 | Filmmaker | 60 | backlight 40, sharpness 12, gamma 6, colour temperature 7, peak brightness 3 |
| HDMI 1 | HDR10 Filmmaker | 29 | sharpness 12, gamma 6, colour temperature 0, peak brightness 3 |
| HDMI 1 | HDR10 Game | 21 | backlight 28 |
| HDMI 1 | Dolby Vision Bright | 46 | sharpness 12, gamma 6, colour temperature 0; motion smoothing and both noise reductions off |
| HDMI 1 | Dolby Vision Dark | 47 | backlight 60, sharpness 12, gamma 6, colour temperature 0 |
| Apps | Standard | 0 | backlight 70, energy saving 0 |

These are the service's numbers, which may not be the ones the TV's menu shows.

## Not covered

- Picture settings TCL keeps outside its per-mode store: VRR, ALLM, low blue light, the
  light sensor, motion acceleration, performance mode, overscan and aspect ratio.
- `picture.tsv` holds fields `restore.sh` does not write, such as AI upscaling, SDR to
  HDR, tone mapping and the Dolby Vision detail options. On 2026-12-19 none of them
  differed between inputs, so they looked untouched.
- The HDMI entries in `settings.tsv` are written back as settings. Whether the TV then
  applies them to its ports is untested; all were at 0 when saved.

## Files

- `data/picture.tsv`: one line per input and mode, then fields 0 to 50 of TCL's store.
  Inputs: 1 to 3 tuners and AV, 15 to 18 HDMI 1 to 4, 21 apps. `restore.sh` names the
  fields it writes. Custom white balance and gamma curves are not saved; none was
  switched on.
- `data/settings.tsv`: the Android settings worth putting back.
- `data/apps-off.txt`: the apps to keep off.
- `data/android-settings.sops.yaml`: every Android setting and the list of installed
  packages, for reference. It holds device identifiers, so it is encrypted to the admin
  key. No script reads or updates it.

## Where the numbers come from

From TCL's own settings app and `com.tcl.tv.display.jar`, pulled from the TV (a TCL
Smart TV Pro on Android 14) and decompiled. They are undocumented and may change with a
firmware update: run `save.sh` into another directory and compare before restoring with
an old copy.
