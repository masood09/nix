"""Watch a title that is not in the library, through the streaming add-on."""
import json
import re
import urllib.request
from urllib.parse import urlencode

import xbmc
import xbmcgui
import xbmcvfs

# The streaming add-on does the whole job: it searches its providers, hands the link to the
# service behind them and starts Kodi's player. Nothing here picks a source or a quality.
ADDON = "plugin.video.umbrella"
API = "https://api.real-debrid.com/rest/1.0/"


def available():
    return xbmc.getCondVisibility("System.AddonIsEnabled(%s)" % ADDON)


def token():
    """The service token, which the streaming add-on already holds."""
    path = xbmcvfs.translatePath("special://userdata/addon_data/%s/settings.xml" % ADDON)
    found = re.search(r'id="realdebridtoken"[^>]*>([^<]+)<', xbmcvfs.File(path).read())
    return found.group(1) if found else ""


def api(path, payload=None):
    request = urllib.request.Request(API + path, headers={"Authorization": "Bearer " + token()}, data=None if payload is None else urlencode(payload).encode())
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.loads(response.read().decode())
    except Exception as error:
        # An account that cannot be read is treated as one with nothing in it, so a failure has
        # to appear in the log rather than disappear into the provider search.
        xbmc.log("Real-Debrid: %s failed: %s" % (path, error), xbmc.LOGWARNING)
        return {}


def normalize(name):
    return re.sub(r"[^a-z0-9]", "", (name or "").lower())


def film(row):
    """The link for the release file itself.

    The service lists a torrent's files and its links in the same order, and a release row
    often starts with a sample clip and an nfo: taking the first link plays 30 seconds of
    trailer. A row that lists no files has one link, which is the file."""
    info = api("torrents/info/%s" % row["id"])
    files, links = info.get("file") or info.get("files") or [], info.get("links") or []
    if not files:
        return links[0] if links else ""
    wanted = normalize(row.get("filename"))
    fallback = ""
    for entry, link in zip(files, links):
        path = entry.get("path") or ""
        name = normalize(path.rsplit("/", 1)[-1])
        if "sample" in name or not path.lower().endswith((".mkv", ".mp4", ".m4v", ".avi", ".ts", ".m2ts")):
            continue
        if wanted and wanted in name:
            return link
        fallback = fallback or link
    return fallback


def owned(title, year):
    """A file already finished in the service account, as a link Kodi can play, or "".

    A finished download is not a cached torrent: sending the same magnet back starts a new
    torrent at 0%, so a provider search can only re-download it, and the release it holds is
    whatever the trackers list now. The account's own row still has a link that serves months
    later, which is how these titles played before. The name is the only thing a download row
    offers to match on, and it carries no links: those only appear on the row's own info page,
    and each one has to be unlocked to know whether it still serves."""
    words = [word for word in re.findall(r"[a-z0-9]+", (title or "").lower()) if len(word) > 2]
    if not words or not year:
        return ""
    rows = api("torrents?limit=1000&filter=downloaded") or []
    tried = 0
    for row in sorted(rows, key=lambda row: row.get("added") or "", reverse=True):
        name = normalize(row.get("filename"))
        if not (year in name and all(word in name for word in words)):
            continue
        # The service answers only a few requests a second, so this stops after the freshest
        # handful of rows rather than the whole account.
        tried += 1
        if tried > 5:
            return ""
        link = film(row)
        if not link:
            continue
        played = api("unrestrict/link", {"link": link})
        if played.get("download"):
            return played["download"]
    return ""


def play(kind, tmdb, title, year="", showtitle="", season=0, episode=0, imdb="", tvdb="", premiered=""):
    """Ask the streaming add-on to play one title. An episode wants the show's name, its
    season and its number; the add-on finds the episode itself.

    The identifiers travel with it: the providers that index cached releases can only be
    searched by those ids, and without one the add-on is left with title searches over the
    public trackers. Seerr carries an IMDb id for movies, and for a show only its TVDb id and
    the show's IMDb id, which is why an episode is asked for under its show's names and
    numbers rather than its own.

    Only a movie is looked for in the account. A show's rows are named per episode, and the
    search path finds episodes as well as it finds anything else."""
    if not available():
        xbmcgui.Dialog().notification("Real-Debrid", "Install Umbrella to stream", xbmcgui.NOTIFICATION_INFO, 4000, False)
        return False
    if kind == "movie":
        link = owned(title, year)
        if link:
            xbmc.executebuiltin("RunPlugin(plugin://plugin.video.umbrella/?%s)" % urlencode({"action": "play_URL", "caller": "realdebrid", "url": link}))
            return True
    args = {
        "action": "play_info",
        "title": title,
        "year": year,
        "tmdb": tmdb,
        "imdb": imdb,
        "tvdb": tvdb,
        "season": season,
        "episode": episode,
        "tvshowtitle": showtitle,
        "premiered": premiered,
        "meta": "",
        # select=0 shows the source list, so the file is chosen by hand; select=1 would take
        # what the add-on rates as best, which has been too large for this device.
        "select": "0",
    }
    # PlayMedia, not RunPlugin: the file only arrives when the player owns the plugin path.
    xbmc.executebuiltin("PlayMedia(plugin://plugin.video.umbrella/?%s)" % urlencode(args))
    return True
