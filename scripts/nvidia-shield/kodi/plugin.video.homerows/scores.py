"""The scores Seerr's detail page shows, kept on disk so a card's appear at once."""
import threading
import time
import urllib.error

import rules
import seerr

KEEP = 2 * 24 * 3600  # the line under a title says "Releases ..." and "Ongoing", which change
SAVING = threading.Lock()  # the card in focus and the fetch ahead both save
ICONS = {"Rotten": "rt_rotten", "Spilled": "rt_aud_rotten"}


def certification(kind, details):
    if kind == "tv":
        found = [r["rating"] for r in details.get("contentRatings", {}).get("results", []) if r["iso_3166_1"] == "US"]
    else:
        found = [d["certification"] for r in details.get("releases", {}).get("results", []) if r["iso_3166_1"] == "US" for d in r["release_dates"]]
    return next((rating for rating in found if rating), "")


def read(client, kind, tmdb, details=None):
    """Scores as the strings the skin shows; a missing one is empty."""
    details = details or client.call("%s/%d" % (kind, tmdb))
    try:
        found = client.call("%s/%d/%s" % (kind, tmdb, "ratingscombined" if kind == "movie" else "ratings"))
    except urllib.error.HTTPError as error:
        if error.code != 404:  # 404 is Seerr for "not rated"
            raise
        found = {}
    tomatoes = (found.get("rt") or {}) if kind == "movie" else found
    imdb = (found.get("imdb") or {}).get("criticsScore") if kind == "movie" else None
    critics, audience = tomatoes.get("criticsScore"), tomatoes.get("audienceScore")
    return {
        "cert": certification(kind, details),
        "facts": rules.facts_line(kind, details),
        "backdrop": details.get("backdropPath") or "",
        "rt": "%d%%" % critics if critics is not None else "",
        "rt_icon": ICONS.get(tomatoes.get("criticsRating"), "rt_fresh"),
        "aud": "%d%%" % audience if audience is not None else "",
        "aud_icon": ICONS.get(tomatoes.get("audienceRating"), "rt_aud_fresh"),
        "imdb": "%.1f" % imdb if imdb else "",
        "tmdb": "%d%%" % round(details["voteAverage"] * 10) if details.get("voteAverage") else "",
    }


def saved(key):
    """A card's scores if a recent answer is on disk, without asking Seerr."""
    found = (seerr.cached("scores") or {}).get(key)
    fresh = found and time.time() - found["at"] < KEEP and "facts" in found["scores"]
    return found["scores"] if fresh else None


def get(key):
    """For a card's "movie:123". Asks Seerr only when the saved answer is old."""
    known = saved(key)
    if known is not None:
        return known
    kind, tmdb = key.split(":")
    scores = read(seerr.Seerr(), kind, int(tmdb))
    with SAVING:
        everything = seerr.cached("scores") or {}
        everything[key] = {"at": time.time(), "scores": scores}
        seerr.store("scores", everything)
    return scores


def show(window, key, scores):
    for name in ("cert", "facts", "rt", "rt_icon", "aud", "aud_icon", "imdb", "tmdb"):
        window.setProperty("score." + name, scores.get(name, ""))
    window.setProperty("score.key", key)


def key(kind, tmdb):
    return "%s:%d" % (kind, tmdb) if tmdb else ""


