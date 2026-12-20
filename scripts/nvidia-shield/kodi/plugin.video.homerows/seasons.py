"""A show's seasons and episodes, laid out like Seerr's."""
import xbmc
import xbmcgui

import info
import library
import rules
import stream
from seerr import ADDON, Seerr, SignedOut, identifiers

SEASONS, EPISODES, REQUEST, STREAM = 600, 700, 800, 900


class Page(xbmcgui.WindowXMLDialog):
    def prepare(self, tmdb, dbid, season):
        self.tmdb, self.dbid, self.start = tmdb, dbid, season
        self.play, self.stream, self.shown, self.filled = None, None, None, False

    def onInit(self):
        if self.filled:
            return
        self.filled = True
        self.local = library.show_episodes_full(self.dbid) if self.dbid else []
        self.details, self.fetched, self.seerr = {}, {}, None
        if self.tmdb:
            try:
                self.seerr = Seerr()
                self.details = self.seerr.call("tv/%d" % self.tmdb)
            except (SignedOut, OSError) as error:
                info.failed("Could not reach Seerr", error)
                self.seerr = None
        local = library.details("tv", self.dbid) if self.dbid else None
        # An episode is only findable through its show: these are the ids the search runs on.
        self.ids = identifiers(self.details)
        self.year = (self.details.get("firstAirDate") or "")[:4]
        self.showtitle = self.details.get("name") or (local or {}).get("title", "")
        self.setProperty("title", self.showtitle)
        backdrop = rules.picture(self.details.get("backdropPath"), "w1280") or (local or {}).get("art", {}).get("fanart", "")
        self.setProperty("backdrop", backdrop)

        self.numbers = rules.season_numbers(self.details.get("seasons") or [], self.local)
        items = []
        for number in self.numbers:
            item = xbmcgui.ListItem("Specials" if number == 0 else "Season %d" % number, self.state_of(number), offscreen=True)
            items.append(item)
        self.getControl(SEASONS).addItems(items)
        if not items:
            return
        first = self.numbers.index(self.start) if self.start in self.numbers else 0
        self.getControl(SEASONS).selectItem(first)
        self.load(first)
        self.setFocusId(EPISODES)

    def state_of(self, number):
        media = self.details.get("mediaInfo") or {}
        status = next((s["status"] for s in media.get("seasons") or [] if s["seasonNumber"] == number), 1)
        here = sum(1 for e in self.local if e["season"] == number)
        total = next((s["episodeCount"] for s in self.details.get("seasons") or [] if s["seasonNumber"] == number), here)
        if here and here >= total:
            return "In Your Library"
        if here:
            return "%d of %d Here" % (here, total)
        asked = any(number in [s["seasonNumber"] for s in r.get("seasons") or []] for r in media.get("requests") or [] if r["status"] in (1, 2))
        return "Requested" if asked or status in (rules.PENDING, rules.PROCESSING) else "%d Episodes" % total

    def episodes_of(self, number):
        if number not in self.fetched and self.seerr:
            try:
                self.fetched[number] = self.seerr.call("tv/%d/season/%d" % (self.tmdb, number))["episodes"]
            except (SignedOut, OSError) as error:
                xbmc.log("homerows: Seerr: %r" % error, xbmc.LOGWARNING)
        local = [e for e in self.local if e["season"] == number]
        return rules.merge_episodes(self.fetched.get(number, []), local)

    def load(self, position):
        number = self.shown = self.numbers[position]
        items = []
        for episode in self.episodes_of(number):
            here = episode["here"]
            item = xbmcgui.ListItem("%d.  %s" % (episode["number"], episode["title"]), offscreen=True)
            item.setArt({"thumb": rules.picture(episode["still"], "w400") or (here or {}).get("art", {}).get("thumb", "")})
            item.setProperty("plot", episode["plot"])
            seen = here["resume"]["position"] if here else 0
            if not here:
                state = "Not in Your Library"
                # The label says which episode Stream starts, so it cannot be mistaken
                # for the season that is on screen.
                item.setProperty("stream", "S%02dE%02d" % (number, episode["number"]))
            elif seen:
                state = "%d min left" % ((here["resume"]["total"] - seen) / 60)
                item.setProperty("percent", str(round(100 * seen / here["resume"]["total"])))
            else:
                state = "Watched" if here["playcount"] else "In Your Library"
            item.setProperty("facts", "  ·  ".join(filter(None, [info.day(episode["date"]), state])))
            item.setProperty("here", str(here["episodeid"]) if here else "")
            items.append(item)
        control = self.getControl(EPISODES)
        control.reset()
        control.addItems(items)
        # start on the episode to be watched next
        pending = [i for i, item in enumerate(items) if item.getProperty("percent")]
        unseen = [i for i, e in enumerate(self.episodes_of(number)) if e["here"] and not e["here"]["playcount"]]
        if pending or unseen:
            control.selectItem((pending or unseen)[0])
        wanted = next((s for s in rules.open_seasons(self.details) if s["seasonNumber"] == number), None) if self.details else None
        missing = not all(e["here"] for e in self.episodes_of(number))
        self.setProperty("request", "Request This Season" if wanted and missing else "")

    def onAction(self, action):
        if action.getId() in (xbmcgui.ACTION_PREVIOUS_MENU, xbmcgui.ACTION_NAV_BACK):
            self.close()
            return
        try:
            focus = self.getFocusId()
            step = {xbmcgui.ACTION_MOVE_LEFT: -1, xbmcgui.ACTION_MOVE_RIGHT: 1}.get(action.getId())
            if focus == EPISODES and step:  # left and right change season from anywhere in the list
                position = self.getControl(SEASONS).getSelectedPosition() + step
                if 0 <= position < len(self.numbers):
                    self.getControl(SEASONS).selectItem(position)
                    self.load(position)
            # the season under the highlight is the one listed
            elif focus == SEASONS:
                xbmc.sleep(60)
                position = self.getControl(SEASONS).getSelectedPosition()
                if self.numbers[position] != self.shown:
                    self.load(position)
        except RuntimeError:  # nothing has the focus yet
            pass

    def onClick(self, control):
        if control == SEASONS:
            self.load(self.getControl(SEASONS).getSelectedPosition())
            self.setFocusId(EPISODES)
        elif control == EPISODES:
            here = self.getControl(EPISODES).getSelectedItem().getProperty("here")
            if here:
                self.play = int(here)
                self.close()
        elif control == REQUEST:
            try:
                Seerr().call("request", {"mediaType": "tv", "mediaId": self.tmdb, "seasons": [self.shown]})
            except (SignedOut, OSError, ValueError) as error:
                info.failed("Seerr did not take the request", error)
                return
            info.DISCOVER.setProperty("homerows_fetch", "1")
            self.setProperty("request", "")
            self.getControl(SEASONS).getSelectedItem().setLabel2("Requested")
            info.notify("Requested season %d of %s" % (self.shown, self.getProperty("title")))
        elif control == STREAM:
            picked = self.episodes_of(self.shown)[self.getControl(EPISODES).getSelectedPosition()]
            self.stream = (self.shown, picked["number"], picked["title"], picked["date"])
            self.close()


def show(tmdb, dbid, season=1):
    page = Page("script-homerows-seasons.xml", ADDON.getAddonInfo("path"))
    page.prepare(tmdb, dbid, season)
    page.doModal()
    if page.stream:
        xbmc.executebuiltin("Dialog.Close(all,true)")
        season, number, title, aired = page.stream
        stream.play("tv", tmdb, title, year=page.year, showtitle=page.showtitle, season=season, episode=number,
                    imdb=page.ids["imdb"], tvdb=page.ids["tvdb"], premiered=aired[:10])
        return
    if page.play:
        xbmc.executebuiltin("Dialog.Close(all,true)")
        if library.claim():
            library.play("episode", page.play, True)
