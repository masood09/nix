"""Kodi's library, through JSON-RPC."""
import json
import time

import xbmc
import xbmcgui

import rules

EPISODE = ["title", "showtitle", "season", "episode", "tvshowid", "playcount", "lastplayed", "resume", "plot", "art", "runtime"]
MOVIE = ["title", "year", "lastplayed", "resume", "plot", "art", "runtime", "genre", "file"]
SHOW = ["title", "year", "plot", "art", "genre", "episode", "watchedepisodes"]
IN_PROGRESS = {"field": "inprogress", "operator": "true", "value": ""}
NEWEST = {"method": "lastplayed", "order": "descending"}
ADDED = {"method": "dateadded", "order": "descending"}
SHOWS = 12


def call(method, **params):
    reply = json.loads(xbmc.executeJSONRPC(json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params})))
    if "error" in reply:
        xbmc.log("melange: %s: %s" % (method, reply["error"]), xbmc.LOGERROR)
    return reply.get("result", {})


def episodes(**params):
    return call("VideoLibrary.GetEpisodes", properties=EPISODE, **params).get("episodes", [])


def show_episodes(tvshowid):
    fields = ["season", "episode", "tvshowid", "playcount", "lastplayed"]
    return call("VideoLibrary.GetEpisodes", tvshowid=tvshowid, properties=fields).get("episodes", [])


def finished():
    """When each show last had an episode played to the end."""
    watched = call(
        "VideoLibrary.GetEpisodes",
        properties=["tvshowid", "lastplayed"],
        filter={"field": "playcount", "operator": "greaterthan", "value": "0"},
        sort=NEWEST,
        limits={"end": 300},
    ).get("episodes", [])
    latest = {}
    for episode in watched:
        latest.setdefault(episode["tvshowid"], episode["lastplayed"])
    return latest


def continue_watching():
    movies = call("VideoLibrary.GetMovies", properties=MOVIE, filter=IN_PROGRESS, sort=NEWEST, limits={"end": 20}).get("movies", [])
    return rules.continue_watching(movies, episodes(filter=IN_PROGRESS, sort=NEWEST), finished())[:20]


def next_episodes():
    current = {e.get("tvshowid") for e in continue_watching()}
    rows = []
    for show in [s for s in finished() if s not in current][:SHOWS]:
        found = rules.next_episode(show_episodes(show))
        if found:
            details = call("VideoLibrary.GetEpisodeDetails", episodeid=found["episodeid"], properties=EPISODE)
            rows.append(details["episodedetails"])
    return rows


def recently_added():
    movies = call("VideoLibrary.GetMovies", properties=MOVIE + ["dateadded"], sort=ADDED, limits={"end": 40}).get("movies", [])
    shows = call("VideoLibrary.GetTVShows", properties=SHOW + ["dateadded"], sort=ADDED, limits={"end": 40}).get("tvshows", [])
    return sorted(movies + shows, key=lambda item: item["dateadded"], reverse=True)[:60]


def jellyfin():
    """Jellyfin's number for each movie and show: {("movie"|"tv", library id): number}."""
    found = {}
    for kind, name, method in (("movie", "movie", "VideoLibrary.GetMovies"), ("tv", "tvshow", "VideoLibrary.GetTVShows")):
        for item in call(method, properties=["file"]).get(name + "s", []):
            found[(kind, item[name + "id"])] = rules.jellyfin_id(item["file"])
    return found


def every(kind, unwatched=False):
    method, name, fields = ("GetMovies", "movies", MOVIE) if kind == "movie" else ("GetTVShows", "tvshows", SHOW)
    asked = {"properties": fields, "sort": {"method": "sorttitle", "order": "ascending"}}
    if unwatched:
        asked["filter"] = {"field": "playcount", "operator": "is", "value": "0"}
    return call("VideoLibrary." + method, **asked).get(name, [])


def season_of(episodeid):
    if not episodeid:
        return 0
    return (call("VideoLibrary.GetEpisodeDetails", episodeid=episodeid, properties=["season"]).get("episodedetails") or {}).get("season", 0)


def path_of(kind, dbid):
    """The add-on path of a movie or episode, which carries its Jellyfin number."""
    name = "movie" if kind == "movie" else "episode"
    method = "VideoLibrary.Get%sDetails" % name.title()
    return (call(method, **{name + "id": dbid, "properties": ["file"]}).get(name + "details") or {}).get("file", "")


def details(kind, dbid):
    name = "movie" if kind == "movie" else "tvshow"
    fields = ["title", "year", "plot", "art", "genre", "mpaa"] + (["runtime"] if kind == "movie" else [])
    method = "VideoLibrary.Get%sDetails" % ("Movie" if kind == "movie" else "TVShow")
    return call(method, **{name + "id": dbid, "properties": fields}).get(name + "details")


def target(kind, dbid, episode=0):
    """What Play starts: the movie, or the show's half-watched, next or first episode."""
    if kind == "movie":
        found = call("VideoLibrary.GetMovieDetails", movieid=dbid, properties=["resume"]).get("moviedetails")
        return found and dict(found["resume"], id=dbid)
    all_ = call("VideoLibrary.GetEpisodes", tvshowid=dbid, properties=["season", "episode", "tvshowid", "playcount", "lastplayed", "resume"]).get("episodes", [])
    started = [e for e in all_ if e["resume"]["position"]]
    found = (
        next((e for e in all_ if e["episodeid"] == episode), None)
        or (rules.newest(started) if started else None)
        or rules.next_episode(all_)
        or min((e for e in all_ if e["season"] > 0), key=rules.order, default=None)
    )
    return found and dict(found["resume"], id=found["episodeid"], season=found["season"], episode=found["episode"])


def show_episodes_full(tvshowid):
    fields = ["title", "season", "episode", "playcount", "resume", "plot", "art", "firstaired", "file"]
    return call("VideoLibrary.GetEpisodes", tvshowid=tvshowid, properties=fields).get("episodes", [])


def owned():
    """Where each title sits in the library, by its number in Jellyfin, which Seerr knows too."""
    found = {}
    for name, method in (("movie", "VideoLibrary.GetMovies"), ("tvshow", "VideoLibrary.GetTVShows")):
        for item in call(method, properties=["file"]).get(name + "s", []):
            found[rules.jellyfin_id(item["file"])] = item[name + "id"]
    found.pop("", None)
    return found


def after(episodeid):
    """The id of the episode that follows, or None."""
    details = call("VideoLibrary.GetEpisodeDetails", episodeid=episodeid, properties=["season", "episode", "tvshowid"])
    current = details.get("episodedetails")
    found = current and rules.following(show_episodes(current["tvshowid"]), current)
    return found["episodeid"] if found else None


def playing(kind, dbid):
    """Is this very movie or episode the one playing now?"""
    if not xbmc.getCondVisibility("Player.HasVideo"):
        return False
    tag = xbmc.Player().getVideoInfoTag()
    return tag.getMediaType() == kind and tag.getDbId() == dbid


def claim():
    """False while an earlier press is still turning into playback: two requests at once
    made Kodi 21.2 quit. The service releases it; the time limit covers a silent failure."""
    home = xbmcgui.Window(10000)
    if time.time() - float(home.getProperty("melange_starting") or 0) < 15:
        return False
    home.setProperty("melange_starting", str(time.time()))
    return True


def play(kind, dbid, resume):
    if not call("Player.Open", item={kind + "id": dbid}, options={"resume": resume}):
        play_failed()


def play_failed():
    import info  # it uses this module
    import pages

    home = xbmcgui.Window(10000)
    home.clearProperty("melange_starting")
    home.setProperty(pages.FAILED, "1")
    info.failed("Could not play that", RuntimeError("playback did not start"))
