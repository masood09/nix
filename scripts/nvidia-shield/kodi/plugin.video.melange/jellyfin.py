"""Asks Jellyfin what is in a file, with the sign-in its add-on keeps on this device."""
import json
import os
import urllib.request

import xbmcvfs

SAVED = "special://profile/addon_data/plugin.video.jellyfin/data.json"


def streams(number):
    """The video, audio and subtitle streams of a title; [] if Jellyfin cannot be asked."""
    path = xbmcvfs.translatePath(SAVED)
    if not number or not os.path.exists(path):
        return []
    with open(path, encoding="utf-8") as file:
        server = json.load(file)["Servers"][0]
    url = "%s/Users/%s/Items/%s" % (server["address"].rstrip("/"), server["UserId"], number)
    request = urllib.request.Request(url, headers={"Authorization": 'MediaBrowser Token="%s"' % server["AccessToken"]})
    with urllib.request.urlopen(request, timeout=10) as reply:
        sources = json.load(reply).get("MediaSources") or [{}]
    return sources[0].get("MediaStreams") or []
