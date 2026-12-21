"""What belongs in each row. Plain data in and out, so it runs without Kodi."""
import datetime
import re


def jellyfin_id(path):
    """The title's number in a path of the Jellyfin add-on; the one before it is the library's."""
    numbers = re.findall(r"(?<![0-9a-f])[0-9a-f]{32}(?![0-9a-f])", path)
    return numbers[1] if len(numbers) > 1 else ""


def item_id(path):
    """A movie's or episode's own Jellyfin number, from its path in the add-on."""
    found = re.search(r"[?&]id=([0-9a-f]{32})", path)
    return found.group(1) if found else ""


LANGUAGES = {
    "eng": "English", "fre": "French", "fra": "French", "ger": "German", "deu": "German", "spa": "Spanish", "ita": "Italian",
    "jpn": "Japanese", "kor": "Korean", "chi": "Chinese", "zho": "Chinese", "hin": "Hindi", "urd": "Urdu", "ara": "Arabic",
    "rus": "Russian", "por": "Portuguese", "dut": "Dutch", "nld": "Dutch", "dan": "Danish", "swe": "Swedish", "nor": "Norwegian",
    "fin": "Finnish", "pol": "Polish", "tur": "Turkish", "bul": "Bulgarian", "ces": "Czech", "cze": "Czech", "ell": "Greek",
    "gre": "Greek", "heb": "Hebrew", "hun": "Hungarian", "ron": "Romanian", "rum": "Romanian", "hrv": "Croatian", "slv": "Slovenian",
    "slk": "Slovak", "slo": "Slovak", "tha": "Thai", "vie": "Vietnamese", "ind": "Indonesian", "msa": "Malay", "may": "Malay",
    "ukr": "Ukrainian", "est": "Estonian", "lav": "Latvian", "lit": "Lithuanian", "isl": "Icelandic", "ice": "Icelandic",
    "tam": "Tamil", "tel": "Telugu", "ben": "Bengali", "cat": "Catalan", "srp": "Serbian", "fas": "Persian", "per": "Persian",
}
AUDIO = {"truehd": "TrueHD", "eac3": "Dolby Digital+", "ac3": "Dolby Digital", "dts": "DTS", "aac": "AAC", "flac": "FLAC", "opus": "Opus", "mp3": "MP3"}
# names of the logos in Kodi's built-in skin
AUDIO_LOGOS = {"DTS-HD MA": "dtshd_ma", "DTS-HD HRA": "dtshd_hra"}
HDR = {"HDR10": "hdr10", "HDR10Plus": "hdr10", "HLG": "hlg"}


def languages(streams, most=4):
    """"English, French +3": each language once, English first, then the file's order."""
    codes = dict.fromkeys(LANGUAGES.get(s.get("Language"), (s.get("Language") or "").upper()) for s in streams)
    names = sorted((name for name in codes if name and name != "UND"), key=lambda name: name != "English")
    more = " +%d" % (len(names) - most) if len(names) > most else ""
    return ", ".join(names[:most]) + more


def describe(streams):
    """What a file holds: logo names for picture and sound, texts for the languages."""
    of = {kind: [s for s in streams if s.get("Type") == kind] for kind in ("Video", "Audio", "Subtitle")}
    found = dict.fromkeys(("resolution", "hdr", "vcodec", "acodec", "channels", "atmos"), "")
    if of["Video"]:
        v = of["Video"][0]
        width, height = v.get("Width") or 0, v.get("Height") or 0
        found["resolution"] = "4k" if width >= 3200 else "1080" if width >= 1800 else "720" if width >= 1200 else "480" if height else ""
        kind = v.get("VideoRangeType") or ""
        found["hdr"] = "dolbyvision" if "DOVI" in kind else HDR.get(kind, "")
        found["vcodec"] = v.get("Codec") or ""
    if of["Audio"]:
        a = next((s for s in of["Audio"] if s.get("IsDefault")), of["Audio"][0])
        profile = a.get("Profile") or ""
        found["acodec"] = AUDIO_LOGOS.get(profile.split(" + ")[0], a.get("Codec") or "")
        found["channels"] = str(a.get("Channels") or "")
        found["atmos"] = "yes" if "Atmos" in profile + (a.get("DisplayTitle") or "") + (a.get("Title") or "") else ""
    return dict(found, language=languages(of["Audio"], 3), subtitles=languages(of["Subtitle"], 2))


def season_numbers(seasons, local):
    """The seasons to list: Seerr's and the library's, in order, with specials last."""
    numbers = {s["seasonNumber"] for s in seasons if s.get("episodeCount")} | {e["season"] for e in local}
    return sorted(numbers, key=lambda number: (number == 0, number))


def merge_episodes(listed, local):
    """A season's episodes as Seerr lists them, each with the library's copy if there is one.
    Without Seerr's list, the library's own."""
    mine = {e["episode"]: e for e in local}
    rows = [
        {"number": e["episodeNumber"], "title": e.get("name") or "", "date": e.get("airDate") or "", "plot": e.get("overview") or "",
         "still": e.get("stillPath"), "here": mine.pop(e["episodeNumber"], None)}
        for e in listed
    ]
    rows += [
        {"number": number, "title": e.get("title") or "", "date": e.get("firstaired") or "", "plot": e.get("plot") or "", "still": None, "here": e}
        for number, e in mine.items()
    ]
    return sorted(rows, key=lambda row: row["number"])


def order(episode):
    return (episode["season"], episode["episode"])


def newest(items):
    return max(items, key=lambda item: item["lastplayed"])


def continue_watching(movies, episodes, finished):
    """Half-watched movies and shows, newest first, each show once.

    finished maps a show to when an episode of it was last played to the end. A show
    that has moved on since its half-watched episode belongs in next_episodes instead.
    """
    shows = {}
    for episode in episodes:
        shows.setdefault(episode["tvshowid"], []).append(episode)
    latest = [newest(group) for group in shows.values()]
    current = [e for e in latest if e["lastplayed"] >= finished.get(e["tvshowid"], "")]
    return sorted(movies + current, key=lambda item: item["lastplayed"], reverse=True)


def appearances(credits, part="character"):
    """A person's titles as Seerr lists them: each once, with every character, most voted first."""
    found = {}
    for credit in credits:
        if credit.get("mediaType") in ("movie", "tv"):
            found.setdefault((credit["mediaType"], credit["id"]), []).append(credit)
    ordered = sorted(found.values(), key=lambda group: group[0].get("voteCount") or 0, reverse=True)
    return [(group[0], ", ".join(dict.fromkeys(c[part] for c in group if c.get(part)))) for group in ordered]


def following(episodes, current):
    """The episode after current, or None. Specials (season 0) are never next."""
    later = [e for e in episodes if e["season"] > 0 and order(e) > order(current)]
    return min(later, key=order) if later else None


def next_episode(episodes):
    """The first unwatched episode after the one finished last, or None."""
    watched = [e for e in episodes if e["playcount"] > 0 and e["season"] > 0]
    if not watched:
        return None
    last = max(watched, key=lambda e: (e["lastplayed"], order(e)))
    return following([e for e in episodes if e["playcount"] == 0], last)


PENDING, PROCESSING, PARTIAL, AVAILABLE, BLOCKLISTED = 2, 3, 4, 5, 6  # Seerr's media status
STATES = {
    PENDING: "Waiting for Approval",
    PROCESSING: "On Its Way",
    PARTIAL: "Partly Here",
    AVAILABLE: "In Your Library",
    BLOCKLISTED: "Blocked in Seerr",
}


def picture(path, size):
    return "https://image.tmdb.org/t/p/%s%s" % (size, path) if path else ""


def requestable(status):
    return status not in STATES


def open_seasons(show):
    """The seasons nobody has asked for yet. Specials are left out."""
    media = show.get("mediaInfo") or {}
    taken = {s["seasonNumber"] for s in media.get("seasons") or [] if not requestable(s["status"])}
    for request in media.get("requests") or []:
        if request["status"] in (1, 2):  # waiting or approved
            taken.update(s["seasonNumber"] for s in request.get("seasons") or [])
    return [s for s in show["seasons"] if s["seasonNumber"] > 0 and s["seasonNumber"] not in taken]


def running_time(minutes):
    """"2h 47m": how long you would be sitting down for."""
    hours, rest = divmod(int(minutes), 60)
    return " ".join(filter(None, ["%dh" % hours if hours else "", "%dm" % rest if rest else ""]))


def day(text):
    try:
        year, month, date = (int(part) for part in text[:10].split("-"))
        return "%s %d, %d" % (datetime.date(year, month, date).strftime("%B"), date, year) if year > 1900 else text[:10]  # Android has no %-d
    except ValueError:
        return ""


# Seerr's words for a series, in plainer ones where they differ
SERIES = {"Returning Series": "Ongoing", "Ended": "Ended", "Canceled": "Cancelled", "In Production": "In Production", "Planned": "Planned"}


def released(date):
    """The release date, marked when it is still to come."""
    if date[:10] > datetime.date.today().isoformat():
        return "Releases " + day(date)
    return day(date)


def facts_line(kind, details):
    """"2h 47m  ·  Science Fiction, Adventure  ·  February 27, 2024": the line under a title."""
    date = details.get("releaseDate") or details.get("firstAirDate") or ""
    minutes = details.get("runtime") or 0
    seasons = details.get("numberOfSeasons") or 0
    length = running_time(minutes) if minutes else "%d Season%s" % (seasons, "" if seasons == 1 else "s") if seasons else ""
    genres = ", ".join(genre["name"] for genre in (details.get("genres") or [])[:3])
    return "  ·  ".join(filter(None, [length, genres, released(date), SERIES.get(details.get("status"), "") if kind == "tv" else ""]))


def availability(title, dbid):
    """(is it in the library, what to say about it) for a title from Seerr."""
    here = bool(dbid) or title["status"] == AVAILABLE
    state = STATES[AVAILABLE] if here and title["status"] != PARTIAL else STATES.get(title["status"], "")
    return here, state


def badge(here, state):
    return "owned" if here else "wanted" if state else ""


def short_facts(title, state):
    """What a card says before its details arrive: year, kind and where it stands."""
    return "  ·  ".join(filter(None, [title["date"][:4], "Movie" if title["type"] == "movie" else "Series", state]))
