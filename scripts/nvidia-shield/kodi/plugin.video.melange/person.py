"""A cast member's page, laid out like Seerr's: who they are and what they appear in."""
import xbmcgui

import info
import library
import pages
import rules
from seerr import ADDON, Seerr, SignedOut, slim

APPEARANCES = 500
ACTED, WORKED = 510, 511  # the two tabs


def born(person, day):
    """"Born December 27, 1995", or both dates for someone who has died, then the place."""
    birth, death = day(person.get("birthday") or ""), day(person.get("deathday") or "")
    when = "%s to %s" % (birth, death) if birth and death else "Born " + birth if birth else ""
    return "  |  ".join(filter(None, [when, person.get("placeOfBirth")]))


class Page(xbmcgui.WindowXMLDialog):
    def onInit(self):
        if getattr(self, "filled", False):
            return
        self.filled = True
        try:
            seerr = Seerr()
            person = seerr.call("person/%d" % self.person)
            credits = seerr.call("person/%d/combined_credits" % self.person)
        except (SignedOut, OSError) as error:
            info.failed("Could not reach Seerr", error)
            self.close()
            return
        self.setProperty("name", person["name"])
        self.setProperty("born", born(person, info.day))
        self.setProperty("biography", person.get("biography") or "")
        self.setProperty("photo", rules.picture(person.get("profilePath"), "w500"))

        owned = library.owned()
        self.lists = {}
        for tab, credit_list, part in ((ACTED, credits.get("cast", []), "character"), (WORKED, credits.get("crew", []), "job")):
            self.lists[tab] = [(slim(credit), what) for credit, what in rules.appearances(credit_list, part)]
        self.owned = owned
        self.setProperty("acted", "Appears In" if self.lists[ACTED] else "")
        self.setProperty("worked", "Crew" if self.lists[WORKED] else "")
        # as Seerr does: what they are known for comes first
        first = ACTED if person.get("knownForDepartment") == "Acting" else WORKED
        first = first if self.lists[first] else ACTED + WORKED - first
        tab = self.back["tab"] if self.lists.get(self.back["tab"]) else first
        self.fill(tab)
        self.getControl(APPEARANCES).selectItem(min(self.back["at"], len(self.lists[tab]) - 1) if self.lists[tab] else 0)
        pages.follow(self.then)

    def fill(self, tab):
        self.back["tab"] = tab
        panel = self.getControl(APPEARANCES)
        panel.reset()
        items = []
        for title, what in self.lists[tab]:
            dbid = self.owned.get(title["jellyfin"], 0)
            item = xbmcgui.ListItem(title["title"], what, offscreen=True)
            item.setArt({"poster": rules.picture(title["poster"], "w342")})
            item.setProperty("open", "%d:%s:%d" % (title["id"], title["type"], dbid))
            item.setProperty("badge", rules.badge(*rules.availability(title, dbid)))
            items.append(item)
        panel.addItems(items)
        if items:
            self.setFocusId(APPEARANCES)

    video = False

    def onAction(self, action):
        if not pages.pill(self, action, lambda focus: focus in (ACTED, WORKED), lambda: ACTED if self.getProperty("acted") else WORKED):
            super().onAction(action)

    def onClick(self, control):
        if control == pages.NOWPLAYING:
            self.video = True
            self.close()
        elif control in (ACTED, WORKED):
            self.back["at"] = 0
            self.fill(control)
        elif control == APPEARANCES:
            tmdb, kind, dbid = self.getControl(APPEARANCES).getSelectedItem().getProperty("open").split(":")
            self.back["at"] = self.getControl(APPEARANCES).getSelectedPosition()
            info.show(kind, int(tmdb), int(dbid))


def show(person, at=0, tab=0, then=()):
    with pages.opened(show, person=person, at=at, tab=tab) as back:
        page = Page("script-melange-person.xml", ADDON.getAddonInfo("path"))
        page.person, page.back, page.then = person, back, then
        pages.window(page)
        page.doModal()
        if page.video:
            pages.to_video()
