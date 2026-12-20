"""A grid of Seerr's titles, over the page it was opened from so that Back returns there.

It grows as you near its end. The posters are added here rather than loaded by the skin: a
pop-up screen whose list the skin loads crashed Kodi as it closed.
"""
import threading

import xbmc
import xbmcgui

import info
import library
import pages
import rules
from seerr import ADDON, Seerr, SignedOut

GRID = 9200
COLUMNS = 5
AHEAD = 2 * COLUMNS  # how near its end the highlight gets before the next page is fetched


def card(title, dbid):
    kind = title["type"]
    here = dbid or title["status"] == rules.AVAILABLE
    state = rules.STATES[rules.AVAILABLE] if here and title["status"] != rules.PARTIAL else rules.STATES.get(title["status"], "")
    item = xbmcgui.ListItem(title["title"], offscreen=True)
    item.setArt({"poster": rules.picture(title["poster"], "w342"), "backdrop": rules.picture(title.get("backdrop"), "w1280")})
    item.setProperty("facts", "  ·  ".join(filter(None, [title["date"][:4], "Movie" if kind == "movie" else "Series", state])))
    item.setProperty("plot", title["plot"])
    item.setProperty("key", "%s:%d" % (kind, title["id"]))
    item.setProperty("detailed", "1")
    item.setProperty("badge", "owned" if here else "wanted" if state else "")
    item.setProperty("open", "%d:%s:%d" % (title["id"], kind, dbid))
    return item


class Grid:
    """What a grid of titles does, for a window or a pop-up to be built on."""

    running = True
    generation = 0
    loading = False

    def fetch(self, number):
        """One page of titles, and how many pages there are."""
        return Seerr().page_of(self.path, number)

    def begin(self):
        """Start the list again, as a new search or a changed filter does."""
        self.generation += 1
        self.loaded, self.last, self.keys = 0, 1, set()
        self.getControl(GRID).reset()

    def grow(self, upto):
        """Fetch pages until there are `upto` titles or no more. False if Seerr could not be reached."""
        generation = self.generation
        while self.loaded < self.last and len(self.keys) < upto:
            try:
                titles, last = self.fetch(self.loaded + 1)
            except (SignedOut, OSError) as error:
                info.failed("Could not reach Seerr", error)
                self.last = self.loaded  # no more tries until it is started again
                return False
            if generation != self.generation:  # restarted meanwhile
                return True
            self.loaded, self.last = self.loaded + 1, last
            fresh = [t for t in titles if (t["type"], t["id"]) not in self.keys]
            self.keys.update((t["type"], t["id"]) for t in fresh)
            self.getControl(GRID).addItems([card(t, self.owned.get(t["jellyfin"], 0)) for t in fresh])
        return True

    def more(self):
        if self.loading or self.loaded >= self.last:
            return
        self.loading = True
        try:
            self.grow(len(self.keys) + 1)
        finally:
            self.loading = False

    def watch(self):
        monitor = xbmc.Monitor()
        while self.running and not monitor.waitForAbort(0.3):
            try:
                at, count = int(xbmc.getInfoLabel("Container(%d).CurrentItem" % GRID)), int(xbmc.getInfoLabel("Container(%d).NumItems" % GRID))
            except ValueError:
                continue
            if count and at >= count - AHEAD and not self.loading:
                threading.Thread(target=self.more, daemon=True).start()

    def nothing(self):
        info.notify("Nothing found")
        self.close()

    def onInit(self):
        if getattr(self, "filled", False):
            return
        self.filled = True
        self.owned = library.owned()
        self.begin()
        if not self.grow(self.back["at"] + 1):
            self.close()
            return
        if not self.keys:
            self.nothing()
            return
        self.setFocusId(GRID)
        self.getControl(GRID).selectItem(self.back["at"])
        threading.Thread(target=self.watch, daemon=True).start()
        pages.follow(self.then)

    def onClick(self, control):
        if control == GRID:
            tmdb, kind, dbid = self.getControl(GRID).getSelectedItem().getProperty("open").split(":")
            self.back["at"] = self.getControl(GRID).getSelectedPosition()
            info.show(kind, int(tmdb), int(dbid))


class Page(Grid, xbmcgui.WindowXMLDialog):
    pass


def show(path, name, at=0, then=()):
    with pages.opened(show, path=path, name=name, at=at) as back:
        page = Page("script-homerows-browse.xml", ADDON.getAddonInfo("path"))
        page.path, page.back, page.then = path, back, then
        page.setProperty("title", name)
        pages.window(page)
        try:
            page.doModal()
        finally:
            page.running = False
