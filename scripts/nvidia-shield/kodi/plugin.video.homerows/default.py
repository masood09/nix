import sys
from urllib.parse import parse_qsl, quote, urlencode

import xbmcgui
import xbmcplugin

import discover
import library
import rules
import scores

# Dark brown to a Gruvbox colour, so TMDB's pictures match the skin.
TONES = ("fe8019", "83a598", "fabd2f", "d3869b", "8ec07c", "fb4934", "b8bb26")


def link(**asked):
    return sys.argv[0] + "?" + urlencode(asked)


def library_facts(item, kind):
    if kind == "episode":
        parts = ["S%d E%d" % (item["season"], item["episode"]), item["title"]]
    else:
        parts = [str(item["year"] or "")] + item["genre"][:1]
    if kind == "tvshow":
        unwatched = item["episode"] - item["watchedepisodes"]
        return parts + ["%d Unwatched" % unwatched if unwatched else "Watched"]
    seen = item["resume"]["position"]
    left = round(((item["resume"]["total"] - seen) if seen else item["runtime"]) / 60)
    return parts + ["%d min%s" % (left, " left" if seen else "") if left else ""]


def library_extra(item, kind):
    """What the library knows and Seerr does not: how far along you are."""
    if kind == "tvshow":
        unwatched = item["episode"] - item["watchedepisodes"]
        return "%d Unwatched" % unwatched if unwatched else "Watched"
    seen = item["resume"]["position"]
    return "%d min left" % round((item["resume"]["total"] - seen) / 60) if seen else ""


def library_entry(item, numbers, answers):
    kind = next(k for k in ("episode", "movie", "tvshow") if k + "id" in item)
    dbid, art = item[kind + "id"], item["art"]
    # A card never shows the picture behind the page, so a film's fanart is its last resort.
    # "thumb" is left out for films: it is often the poster.
    names = ("thumb", "tvshow.landscape", "tvshow.fanart") if kind == "episode" else ("landscape", "fanart", "poster")
    wide = next((art[name] for name in names if art.get(name)), "")
    media = "movie" if kind == "movie" else "tv"
    owner = item["tvshowid"] if kind == "episode" else dbid
    tmdb = numbers.get((media, owner), 0)

    # Seerr's background when it is known, so Kodi shows the same picture as Seerr does.
    own = art.get("tvshow.fanart" if kind == "episode" else "fanart", "")
    behind = rules.picture(answers.get(scores.key(media, tmdb), {}).get("scores", {}).get("backdrop"), "w1280") or own

    row = xbmcgui.ListItem(item["showtitle"] if kind == "episode" else item["title"], offscreen=True)
    # Kodi replaces the standard pictures of a library item with its own, so "card" is ours.
    row.setArt({"card": wide, "poster": art.get("poster", ""), "backdrop": behind})
    row.setProperty("facts", "  ·  ".join(part for part in library_facts(item, kind) if part))
    row.setProperty("key", scores.key(media, tmdb))
    if kind != "episode":  # an episode is described by itself, not by its show
        row.setProperty("detailed", "1")
        row.setProperty("extra", library_extra(item, kind))
    # A film's landscape thumbnail has its title printed on it, so the card adds none.
    if kind != "episode" and art.get("landscape") == wide:
        row.setProperty("lettered", "1")
    info = row.getVideoInfoTag()
    info.setPlot(item["plot"])
    # Not a resume point: with one, Kodi asks "resume?" before the card's page can open.
    if kind != "tvshow" and item["resume"]["position"]:
        row.setProperty("percent", str(round(100 * item["resume"]["position"] / item["resume"]["total"])))
    return link(do="info", kind=media, id=tmdb, dbid=owner, episode=dbid if kind == "episode" else 0), row, False


def title_entry(title, owned):
    kind, dbid = title["type"], owned.get(title["jellyfin"])
    here = dbid or title["status"] == rules.AVAILABLE
    state = rules.STATES[rules.AVAILABLE] if here and title["status"] != rules.PARTIAL else rules.STATES.get(title["status"], "")
    row = xbmcgui.ListItem(title["title"], offscreen=True)
    row.setArt({"poster": rules.picture(title["poster"], "w342"), "backdrop": rules.picture(title.get("backdrop"), "w1280")})
    facts = [title["date"][:4], "Movie" if kind == "movie" else "Series", state]
    row.setProperty("facts", "  ·  ".join(fact for fact in facts if fact))
    row.setProperty("key", scores.key(kind, title["id"]))
    row.setProperty("detailed", "1")
    row.setProperty("badge", "owned" if here else "wanted" if state else "")
    row.getVideoInfoTag().setPlot(title["plot"])
    return link(do="info", kind=kind, id=title["id"], dbid=dbid or 0), row, False


def numbers():
    """The TMDB number of each thing in the library, as far as Seerr has told us."""
    import seerr

    known = seerr.cached("ids") or {}
    return {key: known[number] for key, number in library.jellyfin().items() if number in known}


def browse_entry(name, picture, path, backdrop=""):
    row = xbmcgui.ListItem(name, offscreen=True)
    row.setArt({"card": picture, "backdrop": backdrop})
    return link(do="browse", path=path, title=name), row, False


def entries(asked):
    name = asked.get("row")
    local = {
        "continue": library.continue_watching,
        "next": library.next_episodes,
        "added": library.recently_added,
        "all-movies": lambda: library.every("movie"),
        "all-shows": lambda: library.every("tv"),
        "unwatched": lambda: library.every("movie", True),
    }
    if name in local:
        import seerr

        known, answers = numbers(), seerr.cached("scores") or {}
        return [library_entry(item, known, answers) for item in local[name]()]
    if name in ("studios", "networks"):
        tiles = discover.STUDIOS if name == "studios" else discover.NETWORKS
        return [browse_entry(title, rules.picture(logo, "w780_filter(duotone,ebdbb2,bdae93)"), path) for title, logo, path in tiles]

    import seerr  # only these need it, and starting without it is quicker

    if name in discover.GENRES:
        path = discover.GENRES[name][1]
        return [
            browse_entry(genre["name"], rules.picture(genre["picture"], "w780_filter(duotone,1d1512,%s)" % TONES[i % len(TONES)]), path % genre["id"], rules.picture(genre.get("backdrop"), "w1280"))
            for i, genre in enumerate(seerr.cached(name))
        ]
    titles = seerr.cached(name)
    owned = library.owned()
    return [title_entry(title, owned) for title in titles]


def search():
    """Seerr only: ask for a name, and list what it finds."""
    text = xbmcgui.Dialog().input("Search Seerr").strip()
    if not text:
        return
    import browse
    import pages

    # Encoded here, with %20 for a space: Seerr refuses the "+" that urlencode writes.
    pages.run(browse.show, path="search?query=" + quote(text, safe=""), name="Results for " + text)


def act(asked):
    if asked["do"] == "search":
        search()
    elif asked["do"] == "explore":
        import explore
        import pages

        pages.run(explore.show, kind=asked["kind"])
    elif asked["do"] == "browse":
        import browse  # a pop-up: Kodi refuses to change screens while this script's spinner is up
        import pages

        pages.run(browse.show, path=asked["path"], name=asked["title"])
    else:
        import info
        import pages

        if asked["do"] == "signin":
            info.sign_in()
        else:
            pages.run(info.show, kind=asked["kind"], tmdb=int(asked["id"]), dbid=int(asked.get("dbid", 0)), episode=int(asked.get("episode", 0)))


def main():
    asked = dict(parse_qsl(sys.argv[2][1:]))
    if "do" in asked:
        act(asked)
        return
    handle = int(sys.argv[1])
    xbmcplugin.addDirectoryItems(handle, entries(asked))
    xbmcplugin.endOfDirectory(handle, cacheToDisc=False)


main()
