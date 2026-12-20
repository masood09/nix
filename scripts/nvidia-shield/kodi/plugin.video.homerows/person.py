"""A cast member's page, laid out like Seerr's: who they are and what they appear in."""
import xbmc
import xbmcgui

import info
import library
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
            xbmc.log("homerows: Seerr: %r" % error, xbmc.LOGWARNING)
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
        self.setProperty("acted", "Appears in" if self.lists[ACTED] else "")
        self.setProperty("worked", "Crew" if self.lists[WORKED] else "")
        # as Seerr does: what they are known for comes first
        first = ACTED if person.get("knownForDepartment") == "Acting" else WORKED
        self.fill(first if self.lists[first] else ACTED + WORKED - first)

    def fill(self, tab):
        panel = self.getControl(APPEARANCES)
        panel.reset()
        items = []
        for title, what in self.lists[tab]:
            dbid = self.owned.get(title["jellyfin"], 0)
            item = xbmcgui.ListItem(title["title"], what, offscreen=True)
            item.setArt({"poster": rules.picture(title["poster"], "w342")})
            item.setProperty("open", "%d:%s:%d" % (title["id"], title["type"], dbid))
            here = dbid or title["status"] == rules.AVAILABLE
            item.setProperty("badge", "owned" if here else "wanted" if title["status"] in rules.STATES else "")
            items.append(item)
        panel.addItems(items)
        # the list being shown is in full colour and bold, the other one dimmed
        for name, label, mine in (("acted", "Appears in", ACTED), ("worked", "Crew", WORKED)):
            if self.lists[mine]:
                self.setProperty(name, ("[B]%s[/B]" if mine == tab else "[COLOR grey]%s[/COLOR]") % label)
        if items:
            self.setFocusId(APPEARANCES)

    def onClick(self, control):
        if control in (ACTED, WORKED):
            self.fill(control)
        elif control == APPEARANCES:
            tmdb, kind, dbid = self.getControl(APPEARANCES).getSelectedItem().getProperty("open").split(":")
            info.show(kind, int(tmdb), int(dbid))


def show(person):
    page = Page("script-homerows-person.xml", ADDON.getAddonInfo("path"))
    page.person = person
    page.doModal()
