"""A studio's, network's or search's titles, over the page it was opened from.

The posters are added here rather than loaded by the skin: a pop-up screen whose list the
skin loads crashed Kodi as it closed.
"""
import xbmc
import xbmcgui

import info
import library
import pages
import rules
from seerr import ADDON, Seerr, SignedOut

GRID = 9200


def card(title, dbid):
    kind = title["type"]
    here = dbid or title["status"] == rules.AVAILABLE
    state = rules.STATES[rules.AVAILABLE] if here and title["status"] != rules.PARTIAL else rules.STATES.get(title["status"], "")
    item = xbmcgui.ListItem(title["title"], offscreen=True)
    item.setArt({"poster": rules.picture(title["poster"], "w342"), "backdrop": rules.picture(title.get("backdrop"), "w1280")})
    item.setProperty("facts", "  ·  ".join(filter(None, [title["date"][:4], "Movie" if kind == "movie" else "Series", state])))
    item.setProperty("plot", title["plot"])
    item.setProperty("key", "%s:%d" % (kind, title["id"]))
    item.setProperty("badge", "owned" if here else "wanted" if state else "")
    item.setProperty("open", "%d:%s:%d" % (title["id"], kind, dbid))
    return item


class Page(xbmcgui.WindowXMLDialog):
    def onInit(self):
        if getattr(self, "filled", False):
            return
        self.filled = True
        try:
            titles = Seerr().titles(self.path, 3)
        except (SignedOut, OSError) as error:
            info.failed("Could not reach Seerr", error)
            self.close()
            return
        if not titles:
            info.notify("Nothing found")
            self.close()
            return
        owned = library.owned()
        self.getControl(GRID).addItems([card(title, owned.get(title["jellyfin"], 0)) for title in titles])
        self.setFocusId(GRID)
        self.getControl(GRID).selectItem(self.back["at"])
        pages.follow(self.then)

    def onClick(self, control):
        if control == GRID:
            tmdb, kind, dbid = self.getControl(GRID).getSelectedItem().getProperty("open").split(":")
            self.back["at"] = self.getControl(GRID).getSelectedPosition()
            info.show(kind, int(tmdb), int(dbid))


def show(path, name, at=0, then=()):
    with pages.opened(show, path=path, name=name, at=at) as back:
        page = Page("script-homerows-browse.xml", ADDON.getAddonInfo("path"))
        page.path, page.back, page.then = path, back, then
        page.setProperty("title", name)
        pages.window(page)
        page.doModal()
