"""A grid of Seerr's titles, over the page it was opened from so that Back returns there.

It grows as you near its end. The posters are added here rather than loaded by the skin: a
pop-up screen whose list the skin loads crashed Kodi as it closed.
"""
import threading
import time
import traceback

import xbmc
import xbmcgui

import cards
import info
import library
import pages
from seerr import ADDON, Seerr, SignedOut

GRID = 9200
COLUMNS = 5  # the skin's grid is 1040 wide, five cards of 207
AHEAD = 2 * COLUMNS  # how near its end the highlight gets before the next page is fetched
RETRY = 15  # seconds before a page that could not be had is asked for again


class Grid:
    """What a grid of titles does, for a window or a pop-up to be built on."""

    running = True
    generation = 0
    loading = False
    failing = False  # the last ask failed: said once, and asked again after a pause
    retry_at = 0.0
    modal = False  # a pop-up has no other pop-ups to wait for; a page pauses while one is open over it
    closes_when_empty = True  # a search with no result closes; a page of filters stays to be changed
    empty_focus = GRID  # where the focus goes when there is nothing to show

    def fetch(self, number):
        """One page of titles, and how many pages there are."""
        return Seerr().page_of(self.path, number)

    def begin(self):
        """Start the list again, as a new search or a changed filter does."""
        with self.guard:
            self.generation += 1
            self.loaded, self.last, self.keys = 0, 1, set()
            self.failing, self.retry_at = False, 0.0
            self.getControl(GRID).reset()

    @staticmethod
    def fail(error):
        if isinstance(error, SignedOut):
            text = "Seerr needs you to connect again"
        elif isinstance(error, OSError):
            text = "Could not reach Seerr"
        else:
            text = "Seerr sent something unexpected"
        info.failed(text, error)

    def failed_page(self, error):
        if not isinstance(error, (SignedOut, OSError, ValueError, KeyError)):
            xbmc.log("melange: %s" % traceback.format_exc(), xbmc.LOGERROR)  # ours, not Seerr's: keep the trace
        if isinstance(error, SignedOut):
            self.last = self.loaded  # asking again would only be refused until it is connected
        else:
            self.retry_at = time.time() + RETRY
        if not self.failing:
            self.fail(error)
        self.failing = True

    def grow(self, upto, wait=True):
        """Fetch pages until there are `upto` titles or no more; False if a page could not be had.

        One at a time: two asking for the same page would count it twice and skip the next.
        With `wait` off, a call that finds another at work returns at once."""
        if not self.flight.acquire(wait):
            return True
        try:
            generation = self.generation
            while self.loaded < self.last and len(self.keys) < upto:
                try:
                    titles, last = self.fetch(self.loaded + 1)
                    with self.guard:
                        if generation != self.generation:  # started again meanwhile
                            return True
                        fresh = [t for t in titles if (t["type"], t["id"]) not in self.keys]
                        items = [cards.title_item(t, self.owned.get(t["jellyfin"], 0)) for t in fresh]  # before anything is recorded
                        self.loaded, self.last = self.loaded + 1, last
                        self.keys.update((t["type"], t["id"]) for t in fresh)
                        self.getControl(GRID).addItems(items)
                        self.failing = False
                except Exception as error:  # whatever it was, asking again at once would only repeat it
                    if generation == self.generation:  # a list since started again is not the one that failed
                        self.failed_page(error)
                    return False
            return True
        finally:
            self.flight.release()

    def more(self):
        if self.loading or self.loaded >= self.last or time.time() < self.retry_at:
            return
        self.loading = True
        try:
            self.grow(len(self.keys) + 1, wait=False)
        finally:
            self.loading = False

    def watch(self):
        monitor = xbmc.Monitor()
        while self.running and not monitor.waitForAbort(0.3):
            if not self.modal and xbmc.getCondVisibility("System.HasActiveModalDialog"):
                continue  # what is on screen is not this page's grid
            try:
                at, count = int(xbmc.getInfoLabel("Container(%d).CurrentItem" % GRID)), int(xbmc.getInfoLabel("Container(%d).NumItems" % GRID))
            except ValueError:
                continue
            # near the end, or still waiting for a first page that failed
            if (at >= count - AHEAD if count else not self.keys) and not self.loading:
                threading.Thread(target=self.more, daemon=True).start()

    def nothing(self):
        info.notify("Nothing found")
        self.close()

    def onInit(self):
        if getattr(self, "filled", False):
            return
        self.filled = True
        self.guard, self.flight = threading.Lock(), threading.Lock()
        self.owned = library.owned()
        self.begin()
        loaded = self.grow(self.back["at"] + 1)
        threading.Thread(target=self.watch, daemon=True).start()  # also for a page that opens empty and is filtered later
        if not loaded and self.closes_when_empty:
            self.close()
            return
        if loaded and not self.keys:
            self.nothing()
            if self.closes_when_empty:
                return
        if self.keys:
            self.setFocusId(GRID)
            self.getControl(GRID).selectItem(self.back["at"])
        else:
            self.setFocusId(self.empty_focus)
        pages.follow(self.then)

    video = False

    def onClick(self, control):
        if control == pages.NOWPLAYING:
            self.video = True
            self.close()
        elif control == GRID:
            tmdb, kind, dbid = self.getControl(GRID).getSelectedItem().getProperty("open").split(":")
            self.back["at"] = self.getControl(GRID).getSelectedPosition()
            info.show(kind, int(tmdb), int(dbid))


class Page(Grid, xbmcgui.WindowXMLDialog):
    modal = True

    def first_row(self, focus):
        try:
            return focus == GRID and int(xbmc.getInfoLabel("Container(%d).CurrentItem" % GRID)) <= COLUMNS
        except ValueError:
            return False

    def onAction(self, action):
        if not pages.pill(self, action, self.first_row, GRID):
            super().onAction(action)


def show(path, name, at=0, then=()):
    with pages.opened(show, path=path, name=name, at=at) as back:
        page = Page("script-melange-browse.xml", ADDON.getAddonInfo("path"))
        page.path, page.back, page.then = path, back, then
        page.setProperty("title", name)
        pages.window(page)
        try:
            page.doModal()
        finally:
            page.running = False
        if page.video:
            pages.to_video()
