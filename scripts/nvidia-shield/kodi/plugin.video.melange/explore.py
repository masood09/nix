"""Movies and series from Seerr's Discover, narrowed by filters in a bar down the left.

A page of its own, like Home and My Library: the top menu works from it.

Left on the first column moves to the bar, where each row opens a list to choose from and the
posters start again at once; Right or Back returns to them (with none to return to, Back leaves
the page). An icon is yellow while its filter is set. The choices are kept for next time.
"""
import datetime
import json
import os

import xbmc
import xbmcgui

import browse
import discover
import info
import pages
import asking
from seerr import ADDON, DATA, Seerr, SignedOut

FIRST_ROW = 9310
ROWS = {9310: "sort", 9311: "genre", 9312: "year", 9313: "rating", 9314: "language", 9315: "company", 9316: "providers", 9317: "status", 9318: "reset"}
MENU = {9001: "ActivateWindow(Home)", 9002: "ActivateWindow(1190)", 9003: "youtube", 9004: "search", 9005: "ActivateWindow(Settings)", 9007: "movie", 9008: "tv", 9009: "ActivateWindow(fullscreenvideo)"}
STORE = os.path.join(DATA, "filters.json")
KINDS = {
    "movie": {"title": "Movies", "path": "discover/movies", "date": "primaryReleaseDate", "company": "studio", "company_name": "Studio", "companies": discover.STUDIOS,
              "genres": "genres/movie", "providers": "watchproviders/movies"},
    "tv": {"title": "TV Series", "path": "discover/tv", "date": "firstAirDate", "company": "network", "company_name": "Network", "companies": discover.NETWORKS,
           "genres": "genres/tv", "providers": "watchproviders/tv"},
}
SORTS = {
    "movie": (("Popular", "popularity.desc"), ("Newest", "primary_release_date.desc"), ("Oldest", "primary_release_date.asc"), ("Top Rated", "vote_average.desc"), ("A to Z", "title.asc")),
    "tv": (("Popular", "popularity.desc"), ("Newest", "first_air_date.desc"), ("Oldest", "first_air_date.asc"), ("Top Rated", "vote_average.desc"), ("A to Z", "name.asc")),
}
DECADES = (("2020s", 2020, 2029), ("2010s", 2010, 2019), ("2000s", 2000, 2009), ("1990s", 1990, 1999), ("1980s", 1980, 1989), ("1970s", 1970, 1979), ("Before 1970", 0, 1969))
RATINGS = (0, 5, 6, 7, 8)
LANGUAGES = (("English", "en"), ("Spanish", "es"), ("French", "fr"), ("German", "de"), ("Italian", "it"), ("Portuguese", "pt"), ("Hindi", "hi"), ("Japanese", "ja"),
             ("Korean", "ko"), ("Chinese", "zh"), ("Russian", "ru"), ("Turkish", "tr"), ("Arabic", "ar"), ("Thai", "th"), ("Swedish", "sv"), ("Danish", "da"), ("Polish", "pl"))
STATUSES = (("Returning", 0), ("In Production", 2), ("Ended", 3), ("Cancelled", 4))
ENOUGH_VOTES = 100  # a rating from a handful of votes says little
# What a row says when nothing is chosen. The skin leaves such a row's icon grey by these words.
ANY, POPULAR = "Any", "Popular"
HOME_REGION = "CA"  # whose streaming services, when the account in Seerr does not say
FIT = 15  # the characters a row's value has room for beside its name


def defaults():
    return {"sort": "popularity.desc", "genre": [], "years": [0, 0], "rating": 0, "language": [], "company": [], "providers": [], "status": []}


def query(kind, chosen, region):
    """Seerr's parameters for the choices made."""
    found = {"sortBy": chosen["sort"]}
    date = KINDS[kind]["date"]
    start, end = chosen["years"]
    if start:
        found[date + "Gte"] = "%04d-01-01" % start
    if end:
        found[date + "Lte"] = "%04d-12-31" % end
    elif chosen["sort"].endswith("date.desc"):
        found[date + "Lte"] = datetime.date.today().isoformat()  # newest means out already
    if chosen["genre"]:
        found["genre"] = ",".join(str(number) for number, _ in chosen["genre"])
    if chosen["rating"]:
        found["voteAverageGte"] = chosen["rating"]
    if chosen["rating"] or chosen["sort"].startswith("vote_average"):
        found["voteCountGte"] = ENOUGH_VOTES
    if chosen["language"]:
        found["language"] = chosen["language"][0]  # Seerr's name for the language a title was made in
    if chosen["company"]:
        found[KINDS[kind]["company"]] = chosen["company"][0]
    if chosen["providers"]:
        # TMDB ignores the providers unless it is told whose they are
        found["watchProviders"] = "|".join(str(number) for number, _ in chosen["providers"])
        found["watchRegion"] = region
    if kind == "tv" and chosen["status"]:
        found["status"] = "|".join(str(number) for number, _ in chosen["status"])
    return found


def fit(text):
    return text if len(text) <= FIT else text[:FIT - 3] + "..."


def summary(pairs):
    return ANY if not pairs else fit(pairs[0][1]) if len(pairs) == 1 else "%d selected" % len(pairs)


def years_label(years):
    start, end = years
    if not start and not end:
        return ANY
    return next((name for name, a, b in DECADES if (a, b) == (start, end)), "Before %d" % (end + 1) if not start else "%d - %s" % (start, end or "now"))


def pair(kept, first):
    """A saved [id, name] if it is one, with an id of the type asked for."""
    return isinstance(kept, list) and len(kept) == 2 and type(kept[0]) is first and isinstance(kept[1], str)


def pairs(kept):
    return isinstance(kept, list) and all(pair(each, int) for each in kept)


def year_ok(year):
    return type(year) is int and (year == 0 or 1800 < year < 2200)


def saved_choices(kind):
    """What was chosen last time; whatever in the file is not one of the choices is left out."""
    try:
        kept = json.load(open(STORE)).get(kind)
    except (OSError, ValueError, AttributeError):
        kept = None
    if not isinstance(kept, dict):
        kept = {}
    chosen = defaults()
    if kept.get("sort") in [value for _, value in SORTS[kind]]:
        chosen["sort"] = kept["sort"]
    if isinstance(kept.get("years"), list) and len(kept["years"]) == 2 and all(year_ok(year) for year in kept["years"]):
        chosen["years"] = kept["years"]
    if type(kept.get("rating")) is int and kept["rating"] in RATINGS:
        chosen["rating"] = kept["rating"]
    for key in ("genre", "providers", "status"):
        if pairs(kept.get(key)):
            chosen[key] = kept[key]
    if pair(kept.get("company"), int):
        chosen["company"] = kept["company"]
    if pair(kept.get("language"), str):
        chosen["language"] = kept["language"]
    return chosen


class Page(browse.Grid, xbmcgui.WindowXML):  # a page of its own, with the top menu
    closes_when_empty = False
    empty_focus = FIRST_ROW
    last_row = FIRST_ROW  # where Left from the posters goes

    def fetch(self, number):
        region = self.streaming_region() if self.chosen["providers"] else ""
        return Seerr().page_of(KINDS[self.kind]["path"], number, **query(self.kind, self.chosen, region))

    def nothing(self):
        self.setProperty("empty", "1")  # the bar stays, to change the filters
        self.setFocusId(self.empty_focus)

    def onInit(self):
        if not getattr(self, "filled", False):
            self.seerr = Seerr()
            self.lists = {}
            self.region = None
            self.show_choices()
        super().onInit()

    # what is chosen, kept between visits
    def save(self):
        try:
            try:
                kept = json.load(open(STORE))
            except (OSError, ValueError):
                kept = {}
            kept[self.kind] = self.chosen
            with open(STORE, "w") as stored:
                json.dump(kept, stored)
        except OSError as error:  # not worth losing the list for
            xbmc.log("melange: choices not saved: %r" % error, xbmc.LOGWARNING)

    def show_choices(self):
        chosen = self.chosen
        sort = next((name for name, value in SORTS[self.kind] if value == chosen["sort"]), POPULAR)
        shown = {"sort": sort, "genre": summary(chosen["genre"]), "year": years_label(chosen["years"]), "rating": "%d+" % chosen["rating"] if chosen["rating"] else ANY,
                 "language": fit(chosen["language"][1]) if chosen["language"] else ANY, "company": fit(chosen["company"][1]) if chosen["company"] else ANY,
                 "providers": summary(chosen["providers"]), "status": summary(chosen["status"])}
        for name, value in shown.items():
            self.setProperty("f_" + name, value)

    def reload(self):
        self.save()
        self.show_choices()
        self.clearProperty("empty")
        self.begin()
        self.setProperty("loading", "1")
        try:
            loaded = self.grow(1)
        finally:
            self.clearProperty("loading")
        if loaded and not self.keys:
            self.nothing()

    # the bar down the left
    def onAction(self, action):
        what = action.getId()
        try:
            focus = self.getFocusId()
        except RuntimeError:  # nothing has the focus yet
            focus = 0
        if focus in ROWS:
            self.last_row = focus
            leaving = what in (xbmcgui.ACTION_PREVIOUS_MENU, xbmcgui.ACTION_NAV_BACK)
            if what == xbmcgui.ACTION_MOVE_RIGHT or leaving:
                if self.keys:
                    self.setFocusId(browse.GRID)
                    return
                if not leaving:
                    return  # nothing to move to; Back still leaves the page
        elif what == xbmcgui.ACTION_MOVE_LEFT and focus == browse.GRID and self.first_column():
            self.setFocusId(self.last_row)
            return
        super().onAction(action)

    def first_column(self):
        try:
            return (int(xbmc.getInfoLabel("Container(%d).CurrentItem" % browse.GRID)) - 1) % browse.COLUMNS == 0
        except ValueError:
            return True

    def onClick(self, control):
        if control == browse.GRID:
            return super().onClick(control)
        if control in MENU:
            return self.menu(control)
        row = ROWS.get(control)
        if not row:
            return None
        try:
            changed = getattr(self, "pick_" + row)()
        except (SignedOut, OSError, ValueError, KeyError) as error:
            info.failed("Could not reach Seerr", error)
            return
        if changed:
            self.reload()

    def menu(self, control):
        """The top bar, as on the other pages. A script's page takes its clicks itself."""
        what = MENU[control]
        if what in KINDS:
            if what != self.kind:
                self.switch(what)
            self.setFocusId(browse.GRID if self.keys else self.empty_focus)
        elif what == "search":
            found = asking.ask()
            if found:
                browse.show(*found)  # over this page, so a video started from it brings both back
        elif what == "youtube":
            xbmc.executebuiltin("StartAndroidActivity(org.smarttube.stable)")
        elif what.startswith("ActivateWindow(fullscreen"):
            xbmc.executebuiltin(what)  # this page is a window, not a pop-up: it stays under the video
        else:
            pages.after.append(what)
            self.close()

    def switch(self, kind):
        """The other of Movies and TV Series, in this same page."""
        self.kind = self.back["kind"] = kind
        self.back["at"] = 0
        self.chosen, self.lists, self.region, self.last_row = saved_choices(kind), {}, None, FIRST_ROW
        self.show_kind()
        self.reload()

    def show_kind(self):
        self.setProperty("page", self.kind)
        self.setProperty("company_name", KINDS[self.kind]["company_name"])
        self.setProperty("is_tv", "1" if self.kind == "tv" else "")

    # one list for each row: True if the choice changed
    def pick_sort(self):
        options = SORTS[self.kind]
        now = next((i for i, (_, value) in enumerate(options) if value == self.chosen["sort"]), 0)
        got = xbmcgui.Dialog().select("Sort By", [name for name, _ in options], preselect=now)
        return got >= 0 and self.choose("sort", options[got][1])

    def choose(self, key, value):
        """Set a choice; True if it changed."""
        changed = value != self.chosen[key]
        self.chosen[key] = value
        return changed

    def fetched(self, path, **parameters):
        """A list from Seerr, fetched once a visit."""
        key = (path, tuple(sorted(parameters.items())))
        if key not in self.lists:
            self.lists[key] = self.seerr.call(path, **parameters)
        return self.lists[key]

    def pick_many(self, heading, key, options):
        """Several at once from (name, id) pairs."""
        have = [number for number, _ in self.chosen[key]]
        got = xbmcgui.Dialog().multiselect(heading, [name for name, _ in options], preselect=[i for i, (_, number) in enumerate(options) if number in have])
        if got is None:
            return False
        return self.choose(key, [[options[i][1], options[i][0]] for i in got])

    def pick_genre(self):
        genres = self.fetched(KINDS[self.kind]["genres"])
        return self.pick_many("Genres", "genre", [(genre["name"], genre["id"]) for genre in genres])

    def pick_year(self):
        options = [ANY] + [name for name, _, _ in DECADES] + ["Pick Years..."]
        got = xbmcgui.Dialog().select("Year", options)
        if got < 0:
            return False
        if got == 0:
            years = [0, 0]
        elif got <= len(DECADES):
            years = list(DECADES[got - 1][1:])
        else:
            years = [self.year("From year"), self.year("To year")]
            if years[0] and years[1] and years[0] > years[1]:
                years.reverse()
        return self.choose("years", years)

    @staticmethod
    def year(heading):
        text = xbmcgui.Dialog().input(heading + " (empty for any)", type=xbmcgui.INPUT_NUMERIC)
        return int(text) if text.isdigit() and 1800 < int(text) < 2200 else 0

    def pick_rating(self):
        got = xbmcgui.Dialog().select("Rating", [ANY] + ["%d and above" % number for number in RATINGS[1:]], preselect=RATINGS.index(self.chosen["rating"]))
        return got >= 0 and self.choose("rating", RATINGS[got])

    def pick_language(self):
        """The language a title was made in."""
        got = xbmcgui.Dialog().select("Original Language", [ANY] + [name for name, _ in LANGUAGES] + ["Other..."])
        if got < 0:
            return False
        if got == 0:
            picked = []
        elif got <= len(LANGUAGES):
            picked = [LANGUAGES[got - 1][1], LANGUAGES[got - 1][0]]
        else:
            every = sorted(self.fetched("languages"), key=lambda language: language["english_name"])
            more = xbmcgui.Dialog().select("Original Language", [language["english_name"] for language in every])
            if more < 0:
                return False
            picked = [every[more]["iso_639_1"], every[more]["english_name"]]
        return self.choose("language", picked)

    def pick_company(self):
        kind = KINDS[self.kind]
        got = xbmcgui.Dialog().select(kind["company_name"], [ANY] + [name for name, _, _ in kind["companies"]])
        if got < 0:
            return False
        picked = [] if got == 0 else [discover.company_id(kind["companies"][got - 1][2]), kind["companies"][got - 1][0]]
        return self.choose("company", picked)

    def streaming_region(self):
        """Whose streaming services these are: the account's own choice in Seerr, or Canada.

        A guess made because Seerr could not be asked is not kept, so the next ask tries again."""
        if self.region:
            return self.region
        try:
            client = Seerr()  # not this page's own, which another thread may be using
            mine = client.call("user/%d/settings/main" % client.call("auth/me")["id"])
        except (SignedOut, OSError, KeyError, ValueError):
            return HOME_REGION
        self.region = mine.get("streamingRegion") or mine.get("discoverRegion") or HOME_REGION
        return self.region

    def pick_providers(self):
        found = self.fetched(KINDS[self.kind]["providers"], watchRegion=self.streaming_region())
        found = sorted(found, key=lambda provider: provider.get("displayPriority", 99))[:40]
        return self.pick_many("Where to Watch", "providers", [(provider["name"], provider["id"]) for provider in found])

    def pick_status(self):
        return self.pick_many("Status", "status", STATUSES)

    def pick_reset(self):
        changed = self.chosen != defaults()
        self.chosen.update(defaults())
        return changed


def show(kind, at=0, then=()):
    with pages.opened(show, kind=kind, at=at) as back:
        page = Page("script-melange-explore.xml", ADDON.getAddonInfo("path"))
        page.kind, page.back, page.then = kind, back, then
        page.chosen = saved_choices(kind)
        page.setProperty("scriptbar", "1")
        page.show_kind()
        pages.window(page)
        try:
            page.doModal()
        finally:
            page.running = False
