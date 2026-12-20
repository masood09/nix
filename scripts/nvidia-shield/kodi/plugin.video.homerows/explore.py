"""Movies and series from Seerr's Discover, narrowed by a panel of filters on the left.

A page of its own, like Home and My Library: the top menu works from it.

Left on the first column opens the panel; Right or Back closes it. Each row opens a list to
choose from, and the posters start again at once. The choices are kept for next time.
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
from seerr import ADDON, DATA, Seerr, SignedOut

FIRST, LAST = 9310, 9318
MENU = {9001: "ActivateWindow(Home)", 9002: "ActivateWindow(1190)", 9003: "youtube", 9004: "search", 9005: "ActivateWindow(Settings)", 9007: "movie", 9008: "tv"}
STORE = os.path.join(DATA, "filters.json")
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


def fresh():
    return {"sort": "popularity.desc", "genre": [], "years": [0, 0], "rating": 0, "language": [], "company": [], "providers": [], "status": []}


def query(kind, chosen):
    """Seerr's parameters for the choices made."""
    found = {"sortBy": chosen["sort"]}
    date = "primaryReleaseDate" if kind == "movie" else "firstAirDate"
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
        found["language"] = chosen["language"][0]
    if chosen["company"]:
        found["studio" if kind == "movie" else "network"] = chosen["company"][0]
    if chosen["providers"]:
        found["watchProviders"] = "|".join(str(number) for number, _ in chosen["providers"])
    if kind == "tv" and chosen["status"]:
        found["status"] = "|".join(str(number) for number, _ in chosen["status"])
    return found


def names(pairs):
    shown = ", ".join(name for _, name in pairs[:2])
    return shown + (" +%d" % (len(pairs) - 2) if len(pairs) > 2 else "") if pairs else "Any"


def years_label(years):
    start, end = years
    if not start and not end:
        return "Any"
    return next((name for name, a, b in DECADES if (a, b) == (start, end)), "Before %d" % (end + 1) if not start else "%d - %s" % (start, end or "now"))


class Page(browse.Grid, xbmcgui.WindowXML):  # a page of its own, with the top menu
    def fetch(self, number):
        path = "discover/" + ("movies" if self.kind == "movie" else "tv")
        return self.seerr.page_of(path, number, **query(self.kind, self.chosen))

    def nothing(self):
        self.setProperty("empty", "1")  # the panel stays, to change the filters

    def onInit(self):
        if not getattr(self, "filled", False):
            self.seerr = Seerr()
            self.lists = {}
            self.labels()
        super().onInit()

    # what is chosen, kept between visits
    def save(self):
        try:
            kept = json.load(open(STORE))
        except (OSError, ValueError):
            kept = {}
        kept[self.kind] = self.chosen
        with open(STORE, "w") as stored:
            json.dump(kept, stored)

    def labels(self):
        chosen = self.chosen
        sort = next((name for name, value in SORTS[self.kind] if value == chosen["sort"]), "Popular")
        shown = {"sort": sort, "genre": names(chosen["genre"]), "year": years_label(chosen["years"]), "rating": "%d+" % chosen["rating"] if chosen["rating"] else "Any",
                 "language": chosen["language"][1] if chosen["language"] else "Any", "company": chosen["company"][1] if chosen["company"] else "Any",
                 "providers": names(chosen["providers"]), "status": names(chosen["status"])}
        for name, value in shown.items():
            self.setProperty("f_" + name, value)
        active = sum(1 for key, value in chosen.items() if value != fresh()[key])
        self.setProperty("hint", "%d filter%s" % (active, "" if active == 1 else "s") if active else "")

    def reload(self):
        self.save()
        self.labels()
        self.clearProperty("empty")
        self.begin()
        self.setProperty("loading", "1")
        try:
            self.grow(1)
            if not self.keys:
                self.nothing()
        finally:
            self.clearProperty("loading")

    # the panel
    def onAction(self, action):
        what = action.getId()
        if self.getProperty("filters"):
            if what in (xbmcgui.ACTION_PREVIOUS_MENU, xbmcgui.ACTION_NAV_BACK, xbmcgui.ACTION_MOVE_RIGHT):
                self.clearProperty("filters")
                self.setFocusId(browse.GRID)
                return
        elif what == xbmcgui.ACTION_MOVE_LEFT and self.getFocusId() == browse.GRID and self.first_column():
            self.setProperty("filters", "1")
            self.setFocusId(FIRST)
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
        row = {9310: "sort", 9311: "genre", 9312: "year", 9313: "rating", 9314: "language", 9315: "company", 9316: "providers", 9317: "status", 9318: "reset"}.get(control)
        try:
            changed = getattr(self, "pick_" + row)()
        except (SignedOut, OSError) as error:
            info.failed("Could not reach Seerr", error)
            return
        if changed:
            self.reload()

    def menu(self, control):
        """The top bar, as on the other pages. A script's page takes its clicks itself."""
        what = MENU[control]
        if what in ("movie", "tv"):
            if what != self.kind:
                self.switch(what)
            self.setFocusId(browse.GRID)
        elif what == "search":
            xbmc.executebuiltin("RunPlugin(plugin://plugin.video.homerows/?do=search)")
        elif what == "youtube":
            xbmc.executebuiltin("StartAndroidActivity(org.smarttube.stable)")
        else:
            pages.after.append(what)
            self.close()

    def switch(self, kind):
        """The other of Movies and TV Series, in this same page."""
        self.kind = self.back["kind"] = kind
        self.back["at"] = 0
        self.chosen, self.lists = stored(kind), {}
        self.describe()
        self.reload()

    def describe(self):
        self.setProperty("page", self.kind)
        self.setProperty("company_name", "Studio" if self.kind == "movie" else "Network")
        self.setProperty("is_tv", "1" if self.kind == "tv" else "")

    # one list for each row: True if the choice changed
    def pick_sort(self):
        options = SORTS[self.kind]
        now = next((i for i, (_, value) in enumerate(options) if value == self.chosen["sort"]), 0)
        got = xbmcgui.Dialog().select("Sort By", [name for name, _ in options], preselect=now)
        if got < 0 or options[got][1] == self.chosen["sort"]:
            return False
        self.chosen["sort"] = options[got][1]
        return True

    def listed(self, path, **query):
        """A list from Seerr, fetched once a visit."""
        key = (path, tuple(sorted(query.items())))
        if key not in self.lists:
            self.lists[key] = self.seerr.call(path, **query)
        return self.lists[key]

    def pick_many(self, heading, key, options):
        """Several at once from (name, id) pairs."""
        have = [number for number, _ in self.chosen[key]]
        got = xbmcgui.Dialog().multiselect(heading, [name for name, _ in options], preselect=[i for i, (_, number) in enumerate(options) if number in have])
        if got is None:
            return False
        picked = [[options[i][1], options[i][0]] for i in got]
        changed = picked != self.chosen[key]
        self.chosen[key] = picked
        return changed

    def pick_genre(self):
        genres = self.listed("genres/" + self.kind)
        return self.pick_many("Genres", "genre", [(genre["name"], genre["id"]) for genre in genres])

    def pick_year(self):
        options = ["Any"] + [name for name, _, _ in DECADES] + ["Pick Years..."]
        got = xbmcgui.Dialog().select("Year", options)
        if got < 0:
            return False
        if got == 0:
            years = [0, 0]
        elif got <= len(DECADES):
            years = list(DECADES[got - 1][1:])
        else:
            years = [self.year("From year"), self.year("To year")]
        changed = years != self.chosen["years"]
        self.chosen["years"] = years
        return changed

    @staticmethod
    def year(heading):
        text = xbmcgui.Dialog().input(heading + " (empty for any)", type=xbmcgui.INPUT_NUMERIC)
        return int(text) if text.isdigit() and 1800 < int(text) < 2200 else 0

    def pick_rating(self):
        got = xbmcgui.Dialog().select("Rating", ["Any"] + ["%d and above" % number for number in RATINGS[1:]], preselect=RATINGS.index(self.chosen["rating"]))
        if got < 0 or RATINGS[got] == self.chosen["rating"]:
            return False
        self.chosen["rating"] = RATINGS[got]
        return True

    def pick_language(self):
        """The language a title was made in."""
        got = xbmcgui.Dialog().select("Original Language", ["Any"] + [name for name, _ in LANGUAGES] + ["Other..."])
        if got < 0:
            return False
        if got == 0:
            picked = []
        elif got <= len(LANGUAGES):
            picked = [LANGUAGES[got - 1][1], LANGUAGES[got - 1][0]]
        else:
            every = sorted(self.listed("languages"), key=lambda language: language["english_name"])
            more = xbmcgui.Dialog().select("Original Language", [language["english_name"] for language in every])
            if more < 0:
                return False
            picked = [every[more]["iso_639_1"], every[more]["english_name"]]
        changed = picked != self.chosen["language"]
        self.chosen["language"] = picked
        return changed

    def pick_company(self):
        options = discover.STUDIOS if self.kind == "movie" else discover.NETWORKS
        got = xbmcgui.Dialog().select("Studio" if self.kind == "movie" else "Network", ["Any"] + [name for name, _, _ in options])
        if got < 0:
            return False
        picked = [] if got == 0 else [int(options[got - 1][2].rsplit("/", 1)[1]), options[got - 1][0]]
        changed = picked != self.chosen["company"]
        self.chosen["company"] = picked
        return changed

    def region(self):
        if "region" not in self.lists:
            try:
                me = self.seerr.call("auth/me")
                self.lists["region"] = self.seerr.call("user/%d/settings/main" % me["id"]).get("region") or "US"
            except (SignedOut, OSError, KeyError, ValueError):
                self.lists["region"] = "US"
        return self.lists["region"]

    def pick_providers(self):
        found = self.listed("watchproviders/" + ("movies" if self.kind == "movie" else "tv"), watchRegion=self.region())
        found = sorted(found, key=lambda provider: provider.get("displayPriority", 99))[:40]
        return self.pick_many("Where to Watch", "providers", [(provider["name"], provider["id"]) for provider in found])

    def pick_status(self):
        return self.pick_many("Status", "status", STATUSES)

    def pick_reset(self):
        changed = self.chosen != fresh()
        self.chosen.update(fresh())
        return changed


def stored(kind):
    try:
        kept = json.load(open(STORE)).get(kind) or {}
    except (OSError, ValueError):
        kept = {}
    return dict(fresh(), **{key: value for key, value in kept.items() if key in fresh()})


def show(kind, at=0, then=()):
    with pages.opened(show, kind=kind, at=at) as back:
        page = Page("script-homerows-explore.xml", ADDON.getAddonInfo("path"))
        page.kind, page.back, page.then = kind, back, then
        page.chosen = stored(kind)
        page.setProperty("scriptbar", "1")
        page.describe()
        pages.window(page)
        try:
            page.doModal()
        finally:
            page.running = False
