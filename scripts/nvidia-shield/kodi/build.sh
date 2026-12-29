#!/usr/bin/env bash
# Builds the Melange skin from the Estuary that ships inside Kodi.
#
#   ./build.sh <skin.estuary folder> <plugin.video.jellyfin folder> <output folder>
#
# Needs ImageMagick: nix shell nixpkgs#imagemagick
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
estuary=$1 jellyfin=$2/resources/skins/default out=$3/skin.melange
credit="Masood Ahmed"
[ -f "$estuary/xml/Home.xml" ] || { echo "no Estuary in $estuary" >&2; exit 1; }
[ -d "$jellyfin/1080i" ] || { echo "no Jellyfin add-on in $2" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
rm -rf "$out"
mkdir -p "$out"/media/melange
cp -r "$estuary"/. "$out"
rm -rf "$out"/colors/* "$out"/themes "$out"/resources/screenshot-* "$out"/media/{curial,flat}.xbt "$out"/extras/backgrounds/*
cp -r "$here"/skin/. "$out"

sed -i -e 's/id="skin.estuary"/id="skin.melange"/' -e 's/name="Estuary"/name="Melange"/' "$out/addon.xml"
sed -i '/<assets>/,/<\/assets>/{/screenshot/d}' "$out/addon.xml"
sed -i '0,/<include file=/s//<include file="Includes_Melange.xml"\/>\n\t&/' "$out/xml/Includes.xml"
# Estuary tints its background picture; the skin already has its colours.
sed -i 's/<texture colordiffuse="primary_background">special:\/\/skin\/extras/<texture>special:\/\/skin\/extras/' "$out/xml/Includes.xml"
grep -q 'id="skin.melange"' "$out/addon.xml"
grep -q 'Includes_Melange' "$out/xml/Includes.xml"
grep -q '<texture>special://skin/extras/backgrounds/primary.jpg' "$out/xml/Includes.xml"

# The Jellyfin add-on fixes the colours in its own windows. Kodi prefers the skin's copy.
mkdir -p "$out"/media/jellyfin
cp -r "$jellyfin"/media/. "$out"/media/jellyfin
for window in "$jellyfin"/1080i/*.xml; do
    sed -E -e 's/ff222326/FF2E2320/Ig; s/ff303034/FF3C2F2A/Ig; s/ff(464646|525252|404040)/FF504540/Ig' \
        -e 's/ff(00a4dc|0288d1)/FFB57614/Ig; s/ffe1e1e1/FFEBDBB2/Ig' \
        -e 's#>([a-z_/-]+\.(png|gif))<#>jellyfin/\1<#g; s#diffuse="([a-z_/-]+\.png)"#diffuse="jellyfin/\1"#g' \
        "$window" >"$out/xml/${window##*/}"
done

bg=$out/extras/backgrounds art=$out/media/melange dark='#1d1512'
fonts=$estuary/fonts
# The wallpaper: warm, dark at the top with an amber glow low down, and no shapes in it. A little
# grain keeps the gradient from banding.
magick -size 1920x1080 gradient:'#1b0f0b'-'#5a2a14' \
    \( -size 1920x1080 radial-gradient:'#e8913388'-'#e8913300' -roll +0+420 \) -compose Over -composite \
    \( -size 1920x1080 radial-gradient:'#00000000'-'#00000066' \) -compose Over -composite \
    +noise Gaussian -attenuate 0.05 -quality 94 "$work/wall.jpg"
wallpaper=$work/wall.jpg
# The shading is part of the picture, so the Shield has one layer to draw.
magick "$wallpaper" \
    \( -size 1080x1920 gradient:"$dark"-'#1d151200' -rotate -90 -channel A -evaluate multiply .85 +channel \) -composite \
    \( -size 1920x1080 gradient:'#1d151200'-"$dark" \) -composite -quality 92 "$bg/home.jpg"
magick "$wallpaper" -fill "$dark" -colorize 25 -quality 92 "$bg/primary.jpg"
# laid over a title's artwork on the home page: dark on the left for text, and behind the rows
magick \( -size 1080x1920 gradient:'#1d1512f0'-'#1d151200' -rotate -90 \) \
    \( -size 1920x1080 gradient:'#1d151210'-'#1d1512f5' \) -compose Over -composite "$art/backdrop-shade.png"
for shape in "wide 355 200" "poster 184 276" "tile 260 120"; do
    read -r name w h <<<"$shape"
    box="roundrectangle 0,0,$((w - 1)),$((h - 1)),15,15"
    magick -size "${w}x$h" xc:none -fill white -draw "$box" "$art/mask-$name.png"
    magick \( -size "${w}x$h" gradient:'#1a110e00'-'#1a110ef0' \) "$art/mask-$name.png" -compose DstIn -composite "$art/shade-$name.png"
    edge="roundrectangle 22,22,$((w + 25)),$((h + 25)),17,17"
    # Gruvbox yellow, soft and narrow, with no edge
    magick -size "$((w + 48))x$((h + 48))" xc:none -fill none -stroke '#fabd2f90' \
        \( +clone -strokewidth 4 -draw "$edge" -channel RGBA -blur 0x2.5 \) \
        -delete 0 -background none -compose Over -flatten "$art/focus-$name.png"
done
magick -size 56x56 xc:none -fill white -draw "circle 27.5,27.5 27.5,0" "$art/pill.png"
# The mark, drawn by mark.sh so that the Projectivy card can use the same.
"$here/mark.sh" "$work/logo.png"
magick "$work/logo.png" -resize 256x256 "$out/resources/icon.png"
# Kodi shows this while it starts if it is at .kodi/media/splash.jpg: the mark, the name and the credit, centred
magick -size 100x100 xc:none -fill '#ff2b2b' -draw "path 'M50,90 C8,58 -6,30 18,14 C32,4 46,12 50,27 C54,12 68,4 82,14 C106,30 92,58 50,90 Z'" -trim +repage -resize x40 "$work/heart.png"
magick -background none -font "$fonts/Roboto-Thin.ttf" -fill '#ebdbb2' -pointsize 120 -kerning 30 label:'MELANGE' "$work/name.png"
words=(magick -background none -font "$fonts/NotoSans-Regular.ttf" -fill '#d5c4a1' -pointsize 34)
"${words[@]}" label:'Handcrafted with' "$work/by1.png"
"${words[@]}" label:"by $credit" "$work/by2.png"
magick "$work/by1.png" \( -size 14x1 xc:none \) "$work/heart.png" \( -size 14x1 xc:none \) "$work/by2.png" -background none -gravity center +append "$work/credit.png"
magick "$wallpaper" "$work/logo.png" -gravity north -geometry +0+250 -composite \
    "$work/name.png" -gravity north -geometry +0+650 -composite \
    "$work/credit.png" -gravity north -geometry +0+810 -composite -quality 93 "$3/splash.jpg"
badge=(magick -size 72x72 xc:none -stroke none)
"${badge[@]}" -fill "#b8bb26" -draw "circle 35.5,35.5 35.5,2" -fill none -stroke "$dark" -strokewidth 8 -draw "polyline 20,37 31,48 52,25" "$art/badge-owned.png"
"${badge[@]}" -fill "#fabd2f" -draw "circle 35.5,35.5 35.5,2" -fill none -stroke "$dark" -strokewidth 7 -draw "polyline 36,17 36,38 50,46" "$art/badge-wanted.png"
# the buttons on a title's page: corners only slightly rounded
magick -size 40x40 xc:none -fill white -draw "roundrectangle 0,0,39,39,8,8" "$art/button.png"
# a line along the bottom, for the highlighted name on a title's page
magick -size 8x32 "xc:#ffffff00" -fill "#ffffffff" -draw "rectangle 0,29 7,31" "PNG32:$art/underline.png"
# toasts: a dark rounded card with a faint yellow edge
magick -size 80x80 xc:none -fill '#282828f5' -stroke '#fabd2f80' -strokewidth 2 -draw "roundrectangle 1,1,78,78,18,18" "PNG32:$art/toast.png"
# the keyboard: Estuary's, with the title page's buttons in place of its orange ones
# a key is 120 wide on a 90 pitch, so its highlight has to sit inside it
magick -size 120x120 xc:none -fill white -draw "roundrectangle 18,18,101,101,12,12" "PNG32:$art/key.png"
kb=$out/xml/DialogKeyboard.xml
sed -i 's|<texturefocus colordiffuse="button_focus">buttons/roundbutton-fo.png</texturefocus>|<texturefocus colordiffuse="selected">melange/key.png</texturefocus>\n<focusedcolor>FF241A14</focusedcolor>|
    s|\(<textureradioo[nf]*focus\) colordiffuse="FFFFFFFF"|\1 colordiffuse="FF241A14"|
    s|\(<textureradioo[nf]*nofocus\) colordiffuse="FFFFFFFF"|\1 colordiffuse="white"|
    s|colordiffuse="button_focus">colors/grey.png|colordiffuse="60FABD2F">colors/white.png|
    s|colordiffuse="button_focus"|colordiffuse="selected"|g
    s|content="DefaultDialogButton"|content="MelangeKeyboardButton"|
    s|<itemgap>dialogbuttons_itemgap</itemgap>|<itemgap>16</itemgap>|
    s|<texture border="40">buttons/button-alt-nofo.png</texture>|<texture colordiffuse="FF3C2F2A" border="10">melange/button.png</texture>|
    /<top>184<\/top>/,+3 s|<texture colordiffuse="dialog_tint">colors/white.png</texture>|<texture />|' "$kb"
sed -i '/<include name="KeyboardButton">/,/<\/include>/ s|<texturefocus colordiffuse="button_focus">buttons/roundbutton-fo.png</texturefocus>|<texturefocus colordiffuse="selected">melange/key.png</texturefocus>\n<focusedcolor>FF241A14</focusedcolor>|' "$out/xml/Includes_Buttons.xml"
grep -q 'melange/key.png' "$kb" || { echo "keyboard not restyled: has Estuary changed?" >&2; exit 1; }
# the menu's icons, drawn at twice their size
icon=(magick -size 112x112 xc:none -stroke white -fill none)
"${icon[@]}" -strokewidth 9 -draw "circle 49,49 49,27" -draw "stroke-linecap round line 67,67 84,84" -resize 56x56 "PNG32:$art/search.png"
"${icon[@]}" -strokewidth 10 -draw "circle 56,56 56,38" -strokewidth 11 \
    -draw "line 56,25 56,36 line 56,76 56,87 line 25,56 36,56 line 76,56 87,56" \
    -draw "line 34,34 42,42 line 70,70 78,78 line 78,34 70,42 line 42,70 34,78" -resize 56x56 "PNG32:$art/settings.png"
# the side bar's icons, drawn at twice their size
star=$(awk 'BEGIN{pi=3.14159265; for(k=0;k<10;k++){r=(k%2==0)?50:21; a=-pi/2+k*pi/5; printf "%.1f,%.1f ", 64+r*cos(a), 68+r*sin(a)}}')
rail() { name=$1; shift; magick -size 128x128 xc:none -stroke white -fill none -strokewidth 8 -draw "stroke-linecap round stroke-linejoin round $*" -resize 64x64 "PNG32:$art/rail-$name.png"; }
rail added "circle 64,64 64,18 line 64,64 64,36 line 64,64 84,78"
rail movies "roundrectangle 28,14 100,114 8,8 line 28,44 100,44 line 28,84 100,84 line 64,44 64,84"
rail shows "roundrectangle 14,32 114,96 12,12 line 44,114 84,114 line 50,14 64,32 line 78,14 64,32"
rail unwatched "ellipse 64,64 50,30 0,360 circle 64,64 64,52"
rail sort "line 38,22 38,106 polyline 20,42 38,22 56,42 line 90,22 90,106 polyline 72,86 90,106 108,86"
rail genre "roundrectangle 18,18 56,56 6,6 roundrectangle 72,18 110,56 6,6 roundrectangle 18,72 56,110 6,6 roundrectangle 72,72 110,110 6,6"
rail year "roundrectangle 16,26 112,112 10,10 line 16,54 112,54 line 42,12 42,38 line 86,12 86,38"
rail rating "polygon $star"
rail language "circle 64,64 64,16 ellipse 64,64 22,48 0,360 line 16,64 112,64"
rail company "roundrectangle 26,18 102,112 6,6 line 26,48 102,48 rectangle 48,64 58,76 rectangle 70,64 80,76 rectangle 55,92 73,112"
rail providers "circle 64,64 64,14 polygon 52,44 52,84 88,64"
rail status "circle 64,64 64,14 line 64,58 64,92 circle 64,40 64,41"
rail reset "circle 64,64 64,14 line 46,46 82,82 line 82,46 46,82"
rail nowplaying "line 30,74 30,102 line 56,30 56,102 line 82,52 82,102 line 108,86 108,102"
for name in added movies shows unwatched sort genre year rating language company providers status reset nowplaying; do
    [ -s "$art/rail-$name.png" ] || { echo "no icon rail-$name.png" >&2; exit 1; }
done
# the video player: a thin rounded bar with a knob, and plain white icons
magick -size 48x12 xc:none -fill white -draw "roundrectangle 0,0,47,11,6,6" "$art/track.png"
magick -size 12x12 xc:none -fill white -draw "circle 6,6 6,0" -crop 6x12+0+0 +repage "$art/fill-left.png"
magick -size 12x12 xc:none -fill white -draw "circle 6,6 6,0" -crop 6x12+6+0 +repage "$art/fill-right.png"
magick -size 4x12 xc:white "$art/fill-mid.png"
magick -size 36x36 xc:none \( -size 36x36 xc:none -fill '#00000099' -draw "circle 18,20 18,6" -blur 0x1.5 \) -compose Over -composite \
    -fill white -draw "circle 18,18 18,5" "$art/knob.png"
magick -size 76x76 xc:none -fill white -draw "circle 38,38 38,0" "$art/round.png"
magick -size 4x12 xc:none -fill white -draw "roundrectangle 0,0,3,11,2,2" "$art/tick.png"
glyph() { name=$1; shift; magick -size 128x128 xc:none -stroke white -fill none -strokewidth 8 -draw "stroke-linecap round stroke-linejoin round $*" -resize 76x76 "PNG32:$art/player-$name.png"; }
number() { magick "$art/player-$1.png" -stroke none -fill white -font "$fonts/NotoSans-Regular.ttf" -pointsize 23 -gravity center -annotate +0+8 "${2}" "$art/player-$1.png"; }
# replay and forward 10: an arc from the top round to the upper left, a head at its end; the other is its mirror
magick -size 128x128 xc:none -stroke white -fill none -strokewidth 8 -draw "stroke-linecap round arc 24,30 104,110 -90,225" -stroke none -fill white -draw "polygon 49,28 44,51 26,33" -resize 76x76 "PNG32:$art/player-skipfwd.png"
magick "$art/player-skipfwd.png" -flop "PNG32:$art/player-skipback.png"
number skipfwd 10
number skipback 10
glyph audio "polygon 22,52 44,52 70,30 70,98 44,76 22,76 arc 78,48 106,80 -55,55 arc 88,34 122,94 -55,55"
glyph captions "roundrectangle 14,28 114,100 16,16"
magick "$art/player-captions.png" -stroke none -fill white -font "$fonts/NotoSans-Regular.ttf" -pointsize 26 -gravity center -annotate +0+0 'CC' "$art/player-captions.png"
glyph chapters "line 54,38 110,38 line 54,64 110,64 line 54,90 110,90 circle 28,38 28,40 circle 28,64 28,66 circle 28,90 28,92"
glyph stop "roundrectangle 34,34 94,94 12,12"
glyph info "circle 64,64 64,14 line 64,58 64,92 circle 64,40 64,41"
glyph settings "circle 64,64 64,40 line 64,18 64,34 line 64,94 64,110 line 18,64 34,64 line 94,64 110,64 line 31,31 42,42 line 86,86 97,97 line 97,31 86,42 line 42,86 31,97"
for name in skipfwd skipback audio captions chapters stop info settings; do
    [ -s "$art/player-$name.png" ] || { echo "no player icon $name" >&2; exit 1; }
done
# the file line: lettering and boxes to match the logos Kodi's skin draws
sed -i '/<name>font_flag<\/name>/i\<name>font_badge</name>\n\t\t\t<filename>NotoSans-Regular.ttf</filename>\n\t\t\t<size>15</size>\n\t\t</font>\n\t\t<font>' "$out/xml/Font.xml"
grep -q font_badge "$out/xml/Font.xml"
magick -size 50x22 xc:none -fill none -stroke white -strokewidth 2 -draw "rectangle 6,1 43,20" "$art/box.png"
magick -size 44x22 xc:none -fill none -stroke white -strokewidth 2 -draw "rectangle 3,1 40,20" "$art/box-near.png"
magick -size 60x44 xc:none -fill white -draw "polygon 4,15 16,15 30,3 30,41 16,29 4,29" -fill none -stroke white -strokewidth 4 \
    -draw "arc 26,14 42,30 -55,55" -draw "arc 24,4 54,40 -55,55" "$art/speaker.png"
magick -size 60x44 xc:none -fill none -stroke white -strokewidth 6 \
    -draw "arc 5,9 30,35 45,315" -draw "arc 33,9 58,35 45,315" "$art/subtitles.png"
# The library's posters load after its page opens; move to the first once they are there.
sed -i 's|</timers>|    <timer>\n        <name>library_first_card</name>\n        <start reset="true">Window.IsActive(1190) + Integer.IsGreater(Container(9200).NumItems,0)</start>\n        <stop>!Window.IsActive(1190)</stop>\n        <onstart>SetFocus(9200,0,absolute)</onstart>\n    </timer>\n</timers>|' "$out/xml/Timers.xml"
grep -q library_first_card "$out/xml/Timers.xml"

echo "built $out"
