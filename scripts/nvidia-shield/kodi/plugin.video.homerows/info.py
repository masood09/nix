"""A title's own page, laid out like Seerr's."""
import datetime
import math

import xbmc
import xbmcgui

import jellyfin
import library
import pages
import rules
import scores
import stream
from seerr import ADDON, Seerr, SignedOut, identifiers

PLAY, RESTART, REQUEST, EPISODES, TRAILER, STREAM = 20, 21, 22, 23, 24, 25
CAST, MORE = 300, 400
HERO = 90
CREW = 600
DISCOVER = xbmcgui.Window(10000)
def notify(text):
    xbmcgui.Dialog().notification("Seerr", text, xbmcgui.NOTIFICATION_INFO, 4000, False)


def failed(text, error):
    """A toast for something you asked for and did not get. Background work only logs."""
    xbmc.log("homerows: %s: %r" % (text, error), xbmc.LOGWARNING)
    xbmcgui.Dialog().notification("Something Went Wrong", text, xbmcgui.NOTIFICATION_ERROR, 5000, False)


def sign_in():
    try:
        quick_connect()
    except (SignedOut, OSError, ValueError, KeyError) as error:
        failed("Could not connect to Seerr", error)


def quick_connect():
    """Quick Connect: show a code and wait until it is approved in Jellyfin."""
    seerr = Seerr()
    started = seerr.call("auth/jellyfin/quickconnect/initiate", {})
    box, monitor = xbmcgui.DialogProgress(), xbmc.Monitor()
    box.create("Connect Seerr", "In Jellyfin, open your profile, choose Quick Connect and enter:[CR][CR][B]%s[/B]" % started["code"])
    try:
        for second in range(0, 600, 3):
            if box.iscanceled() or monitor.waitForAbort(3):
                return
            box.update(100 - second // 6)
            if seerr.call("auth/jellyfin/quickconnect/check", secret=started["secret"])["authenticated"]:
                seerr.sign_in(started["secret"])
                DISCOVER.setProperty("homerows_fetch", "1")
                notify("Connected")
                return
    finally:
        box.close()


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


def crew(kind, details):
    """The people behind the camera and the studios: a heading each, over names that open a page."""
    people = [("Creator", [(p["name"], "person:%d" % p["id"])]) for p in details.get("createdBy", [])] if kind == "tv" else []
    jobs = ("Director", "Screenplay", "Writer", "Novel", "Original Music Composer", "Director of Photography")
    short = {"Original Music Composer": "Music", "Director of Photography": "Photography"}
    for job in jobs:
        people += [(short.get(job, job), [(p["name"], "person:%d" % p["id"])]) for p in details["credits"]["crew"] if p.get("job") == job][:2]
    studios = details.get("networks" if kind == "tv" else "productionCompanies", [])[:2]
    if studios:
        where = "discover/tv/network/%d" if kind == "tv" else "discover/movies/studio/%d"
        names = [(s["name"], "browse:%s=%s" % (where % s["id"], s["name"])) for s in studios]
        people = people[:7] + [("Network" if kind == "tv" else "Studios", names)]
    return people[:8]


def entry(name, second, picture, path=""):
    item = xbmcgui.ListItem(name, second, offscreen=True)
    item.setArt({"thumb": picture})
    item.setProperty("open", path)
    return item


class Page(xbmcgui.WindowXMLDialog):
    def prepare(self, kind, tmdb, dbid, episode):
        self.kind, self.tmdb, self.dbid, self.episode = kind, tmdb, dbid, episode
        self.details, self.action, self.stream = None, None, None

    def set(self, **values):
        for name, value in values.items():
            self.setProperty(name, value or "")

    def onInit(self):
        if getattr(self, "filled", False):
            return
        self.filled = True
        local = library.details(self.kind, self.dbid) if self.dbid else None
        if local:
            self.from_library(local)
        if self.tmdb:
            try:
                self.from_seerr(Seerr(), local)
            except SignedOut:
                if not local:
                    self.close()
                    sign_in()
                    return
            except OSError as error:
                failed("Could not reach Seerr", error)
        self.close_up()
        if self.focused() not in (CAST, MORE):  # leave a highlight that was moved while this loaded
            self.setFocusId(PLAY if self.getProperty("play") else REQUEST if self.getProperty("request") else TRAILER)
        pages.follow(self.then)

    def close_up(self):
        """Bring Cast up by whatever this title lacks. The skin cannot size a list to its
        contents, so the lines of the description are estimated."""
        missing = (0 if self.getProperty("file_resolution") else 55) + (0 if self.getProperty("state") else 34)
        missing += 0 if self.getProperty("tagline") else 38
        lines = min(4, max(1, math.ceil(len(self.getProperty("plot")) / 108)))
        missing += (4 - lines) * 42 + (86 if not self.getProperty("crew4job") else 0)
        self.getControl(HERO).setHeight(max(700, 925 - missing))

    def focused(self):
        try:
            return self.getFocusId()
        except RuntimeError:  # nothing has the focus yet
            return 0

    def from_library(self, local):
        art = local["art"]
        self.set(
            title=local["title"],
            year=str(local.get("year") or ""),
            facts="  ·  ".join(filter(None, [running_time(local.get("runtime", 0) / 60), ", ".join(local["genre"][:3])])),
            plot=local["plot"],
            poster=art.get("poster"),
            backdrop=art.get("fanart"),
        )
        target = library.target(self.kind, self.dbid, self.episode)
        if target:
            self.episode = target["id"]
            label = "Resume" if target["position"] else "Play"
            where = " S%d E%d" % (target["season"], target["episode"]) if self.kind == "tv" else ""
            left = " (%d min left)" % ((target["total"] - target["position"]) / 60) if target["position"] else ""
            self.set(play=label + where + left, restart="From Beginning" if target["position"] else "")
        self.set(episodes="Episodes" if self.kind == "tv" else "")
        if target:
            self.file_facts(target["id"])

    def file_facts(self, dbid):
        """Picture, sound and subtitles of what Play would start."""
        number = rules.item_id(library.path_of(self.kind, dbid))
        try:
            found = rules.describe(jellyfin.streams(number))
        except (OSError, ValueError, KeyError) as error:
            xbmc.log("homerows: Jellyfin: %r" % error, xbmc.LOGWARNING)
            return
        self.set(**{"file_" + name: value.upper() for name, value in found.items() if name in ("language", "subtitles")})
        self.set(**{"file_" + name: value for name, value in found.items() if name not in ("language", "subtitles")})

    def from_seerr(self, seerr, local):
        details = self.details = seerr.call("%s/%d" % (self.kind, self.tmdb))
        self.set(episodes="Episodes" if self.kind == "tv" else "")
        if not local:
            # reached from somewhere that did not know it is in the library
            number = ((details.get("mediaInfo") or {}).get("jellyfinMediaId") or "").replace("-", "")
            self.dbid = library.owned().get(number, 0) if number else 0
            local = library.details(self.kind, self.dbid) if self.dbid else None
            if local:
                self.from_library(local)
        kind = self.kind
        status = (details.get("mediaInfo") or {}).get("status", 1)
        date = details.get("releaseDate") or details.get("firstAirDate") or ""
        minutes = details.get("runtime") or 0
        genres = ", ".join(genre["name"] for genre in details["genres"][:3])
        seasons = details.get("numberOfSeasons") or 0
        length = running_time(minutes) if minutes else "%d Season%s" % (seasons, "" if seasons == 1 else "s") if seasons else ""
        self.set(
            title=details.get("title") or details.get("name"),
            year=date[:4],
            facts="  ·  ".join(filter(None, [length, genres, released(date), SERIES.get(details.get("status"), "") if kind == "tv" else ""])),
            tagline=details.get("tagline"),
            plot=details.get("overview") or (local or {}).get("plot"),
            poster=rules.picture(details.get("posterPath"), "w500") or self.getProperty("poster"),
            backdrop=rules.picture(details.get("backdropPath"), "w1280") or self.getProperty("backdrop"),
        )
        for number, (job, names) in enumerate(crew(kind, details)):
            self.set(**{"crew%djob" % number: job})
            for letter, (name, opens) in zip("ab", names):
                self.set(**{"crew%d%s" % (number, letter): name, "crew%d%sopen" % (number, letter): opens})
        state = rules.STATES.get(status, "")
        if not state and not local and date[:10] > datetime.date.today().isoformat():
            state = "Out on " + day(date)
        can_request = rules.requestable(status) if kind == "movie" else status != rules.BLOCKLISTED and bool(rules.open_seasons(details))
        self.set(state=state, request=("Request" if kind == "movie" else "Request Seasons") if can_request and not (local and kind == "movie") else "")
        if not local:
            # Not in the library, but watchable now: the streaming add-on takes it from there.
            # A series starts at its first episode, since nothing here knows what is watched.
            ids = identifiers(details)
            self.stream = {"kind": kind, "tmdb": self.tmdb, "title": details.get("title") or details.get("name") or "", "year": date[:4], "imdb": ids["imdb"], "tvdb": ids["tvdb"], "premiered": date[:10]}
            if kind == "tv":
                self.stream["showtitle"] = details.get("name") or self.stream["title"]
                self.stream["season"], self.stream["episode"] = 1, 1
            self.set(stream="Stream" if kind == "movie" else "Stream S01E01")
        videos = [v for v in details.get("relatedVideos", []) if v.get("site") == "YouTube"]
        self.trailer = next((v["url"] for kind_ in ("Trailer", "Teaser") for v in videos if v.get("type") == kind_), "")
        self.set(trailer="Watch Trailer" if self.trailer else "")
        scores.show(self, scores.key(kind, self.tmdb), scores.read(seerr, kind, self.tmdb, details))

        cast = [entry(p["name"], p.get("character", ""), rules.picture(p.get("profilePath"), "w185"), str(p["id"])) for p in details["credits"]["cast"][:20]]
        self.getControl(CAST).addItems(cast)
        owned = library.owned()
        more = []
        for title in seerr.titles("%s/%d/recommendations" % (kind, self.tmdb)):
            here = owned.get(title["jellyfin"])
            path = "%d:%s:%d" % (title["id"], title["type"], here or 0)
            more.append(entry(title["title"], title["date"][:4], rules.picture(title["poster"], "w342"), path))
        self.getControl(MORE).addItems(more)
        self.set(has_cast="1" if cast else "", has_more="1" if more else "")

    def onClick(self, control):
        if control == CAST:
            import person  # it opens this page in turn

            person.show(int(self.getControl(CAST).getSelectedItem().getProperty("open")))
        elif CREW <= control < CREW + 16:
            number, second = divmod(control - CREW, 2)
            self.open_crew(self.getProperty("crew%d%sopen" % (number, "ab"[second])))
        elif control == MORE:
            tmdb, kind, dbid = self.getControl(MORE).getSelectedItem().getProperty("open").split(":")
            show(kind, int(tmdb), int(dbid))
        elif control in (PLAY, RESTART):
            self.action = "play" if control == PLAY else "restart"
            self.close()
        elif control == EPISODES:
            import seasons  # it uses this page's helpers

            season = int(library.season_of(self.episode) or 1) if self.dbid else 1
            seasons.show(self.tmdb, self.dbid, season)
        elif control == TRAILER:
            xbmc.executebuiltin("StartAndroidActivity(org.smarttube.stable,android.intent.action.VIEW,,%s)" % self.trailer)
        elif control == REQUEST:
            self.request()
        elif control == STREAM:
            self.action = "stream"
            self.close()

    def open_crew(self, opens):
        kind, value = opens.split(":", 1)
        if kind == "person":
            import person

            person.show(int(value))
            return
        import browse

        browse.show(*value.split("=", 1))

    def request(self):
        body = {"mediaType": self.kind, "mediaId": self.tmdb}
        if self.kind == "tv":
            open_ = rules.open_seasons(self.details)
            names = ["%s, %d Episodes" % (season["name"], season["episodeCount"]) for season in open_]
            picked = xbmcgui.Dialog().multiselect("Which Seasons?", names)
            body["seasons"] = [open_[index]["seasonNumber"] for index in picked or []]
            if not body["seasons"]:
                return
        try:
            Seerr().call("request", body)
        except (SignedOut, OSError, ValueError) as error:
            failed("Seerr did not take the request", error)
            return
        DISCOVER.setProperty("homerows_fetch", "1")
        self.set(request="", state="Requested")
        notify("Requested " + self.getProperty("title"))


def show(kind, tmdb, dbid=0, episode=0, then=()):
    with pages.opened(show, kind=kind, tmdb=tmdb, dbid=dbid, episode=episode):
        open_page(kind, tmdb, dbid, episode, then)


def open_page(kind, tmdb, dbid, episode, then):
    page = Page("script-homerows-info.xml", ADDON.getAddonInfo("path"))
    page.prepare(kind, tmdb, dbid, episode)
    page.then = then
    pages.window(page)
    page.doModal()
    action = page.action
    if not action:
        return
    pages.remember()
    xbmc.executebuiltin("Dialog.Close(all,true)")
    if action == "stream":
        stream.play(**page.stream)
        return
    if library.claim():
        library.play("movie" if kind == "movie" else "episode", page.episode if kind == "tv" else page.dbid, action == "play")
