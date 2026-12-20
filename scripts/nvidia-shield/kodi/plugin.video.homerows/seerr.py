"""Talks to Seerr, and keeps its lists on disk so the home page never waits for it."""
import json
import os
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from http.cookiejar import LWPCookieJar

import xbmcaddon
import xbmcvfs

import discover

ADDON = xbmcaddon.Addon("plugin.video.homerows")
DATA = xbmcvfs.translatePath(ADDON.getAddonInfo("profile"))
SESSION = os.path.join(DATA, "session")


class SignedOut(Exception):
    pass


def cached(name):
    try:
        with open(os.path.join(DATA, name + ".json"), encoding="utf-8") as file:
            return json.load(file)
    except (OSError, ValueError):
        return []


def store(name, value):
    """Save a list; True if it differs from the saved one."""
    if cached(name) == value:
        return False
    path = os.path.join(DATA, name + ".json")
    with open(path + ".new", "w", encoding="utf-8") as file:
        json.dump(value, file)
    os.replace(path + ".new", path)
    return True


class Seerr:
    def __init__(self):
        os.makedirs(DATA, exist_ok=True)
        self.jar = LWPCookieJar(SESSION)
        if os.path.exists(SESSION):
            self.jar.load(ignore_discard=True)
        self.open = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(self.jar)).open

    def call(self, path, body=None, **query):
        url = "%s/api/v1/%s" % (ADDON.getSetting("url").rstrip("/"), path)
        if query:
            url += "?" + urllib.parse.urlencode(query)
        data = None if body is None else json.dumps(body).encode()
        request = urllib.request.Request(url, data, {"Content-Type": "application/json"})
        try:
            with self.open(request, timeout=15) as reply:
                return json.load(reply)
        except urllib.error.HTTPError as error:
            if error.code == 401:
                raise SignedOut from error
            raise

    def sign_in(self, secret):
        self.call("auth/jellyfin/quickconnect/authenticate", {"secret": secret})
        self.jar.save(ignore_discard=True)

    def titles(self, path, pages=1):
        found = {}
        for page in range(1, pages + 1):
            reply = self.call(path, page=page)
            for title in reply["results"]:
                if title["mediaType"] in ("movie", "tv"):
                    found.setdefault((title["mediaType"], title["id"]), slim(title))
            if page >= reply["totalPages"]:
                break
        return list(found.values())

    def unfinished(self):
        """Requested titles that are not completely there yet, newest first."""
        wanted = {}
        for request in self.call("request", filter="unavailable", sort="added", take=40)["results"]:
            media = request["media"]
            wanted.setdefault((media["mediaType"], media["tmdbId"]), media)
        with ThreadPoolExecutor(4) as pool:
            details = pool.map(lambda key: self.call("%s/%d" % key), wanted)
            return [slim(dict(found, mediaType=kind, mediaInfo=media)) for (kind, _), media, found in zip(wanted, wanted.values(), details)]

    def update(self):
        """Fetch every list; True if anything changed."""
        changed = [store(name, self.titles(path)) for name, path in discover.TITLES.items()]
        for name, (path, _) in discover.GENRES.items():
            genres = [{"id": g["id"], "name": g["name"], "picture": (g["backdrops"] or [None])[0], "backdrop": (g["backdrops"][1:] or [None])[0]} for g in self.call(path)]
            changed.append(store(name, genres))
        changed.append(store("requests", self.unfinished()))
        media = self.call("media", take=2000)["results"]
        changed.append(store("ids", {m["jellyfinMediaId"].replace("-", ""): m["tmdbId"] for m in media if m.get("jellyfinMediaId")}))
        return any(changed)


def slim(title):
    media = title.get("mediaInfo") or {}
    return {
        "id": title["id"],
        "type": title["mediaType"],
        "title": title.get("title") or title.get("name") or "",
        "date": title.get("releaseDate") or title.get("firstAirDate") or "",
        "plot": title.get("overview") or "",
        "poster": title.get("posterPath") or "",
        "backdrop": title.get("backdropPath") or "",
        "rating": title.get("voteAverage") or 0,
        "status": media.get("status", 1),
        "jellyfin": (media.get("jellyfinMediaId") or "").replace("-", ""),
    }
