"""Talks to Seerr, and keeps its lists on disk so the home page never waits for it."""
import json
import os
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.cookiejar import LWPCookieJar

import xbmcaddon
import xbmcvfs

import discover

ADDON = xbmcaddon.Addon("plugin.video.homerows")
DATA = xbmcvfs.translatePath(ADDON.getAddonInfo("profile"))
SESSION = os.path.join(DATA, "session")
SAVED = [0.0]  # when the session was last written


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
            url += ("&" if "?" in url else "?") + urllib.parse.urlencode(query)
        data = None if body is None else json.dumps(body).encode()
        request = urllib.request.Request(url, data, {"Content-Type": "application/json"})
        try:
            with self.open(request, timeout=15) as reply:
                result = json.load(reply)
                if reply.headers.get("Set-Cookie"):
                    self.keep(False)  # Seerr renews the session as it is used, 30 days at a time
                return result
        except urllib.error.HTTPError as error:
            if error.code == 401 or (error.code == 403 and path == "auth/me"):
                raise SignedOut from error
            if error.code == 403:
                self.call("auth/me")  # raises SignedOut if it was the session and not this request
            raise

    def keep(self, always=True):
        """Save the session. Once a minute is enough for a renewal: a list of scores asks hundreds of times."""
        if not always and time.time() - SAVED[0] < 60:
            return
        SAVED[0] = time.time()
        # Written aside and moved into place: the service and a page can save at once.
        aside = "%s.%d.%d" % (SESSION, os.getpid(), threading.get_ident())
        self.jar.save(aside, ignore_discard=True)
        os.replace(aside, SESSION)

    def sign_in(self, secret):
        self.call("auth/jellyfin/quickconnect/authenticate", {"secret": secret})
        self.keep()

    def page_of(self, path, number, **query):
        """One page of titles, and how many pages there are."""
        reply = self.call(path, page=number, **query)
        found = {}
        for title in reply["results"]:
            if title.get("mediaType") in ("movie", "tv"):
                found.setdefault((title["mediaType"], title["id"]), slim(title))
        return list(found.values()), reply["totalPages"]

    def titles(self, path, pages=1):
        found = {}
        for number in range(1, pages + 1):
            batch, last = self.page_of(path, number)
            for title in batch:
                found.setdefault((title["type"], title["id"]), title)
            if number >= last:
                break
        return list(found.values())

    def update(self):
        """Fetch every list; True if anything changed."""
        changed = [store(name, self.titles(path)) for name, path in discover.TITLES.items()]
        for name, (path, _) in discover.GENRES.items():
            genres = [{"id": g["id"], "name": g["name"], "picture": (g["backdrops"] or [None])[0], "backdrop": (g["backdrops"][1:] or [None])[0]} for g in self.call(path)]
            changed.append(store(name, genres))
        media = self.call("media", take=2000)["results"]
        changed.append(store("ids", {m["jellyfinMediaId"].replace("-", ""): m["tmdbId"] for m in media if m.get("jellyfinMediaId")}))
        return any(changed)


def identifiers(details):
    """The ids a title is known by outside Seerr, from its details. A movie's IMDb id is on the
    top level as well; a show's appears only under externalIds, so reading the top level alone
    sends a show to the providers with no id at all."""
    found = details.get("externalIds") or {}
    return {"imdb": found.get("imdbId") or details.get("imdbId") or "",
            "tvdb": str(found.get("tvdbId") or "")}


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
