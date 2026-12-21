"""Refreshes the home rows when something changes, and starts the next episode."""
import json
import threading
import time

import xbmc
import xbmcgui

import discover
import library
import pages
import scores
import seerr

HOME = xbmcgui.Window(10000)
FETCH_EVERY = 30 * 60


def reload(monitor, *rows):
    """Load rows again: "melange" is in the path of our own, "melange_discover" of Seerr's.
    Kodi never loads a hidden list, and empty rows are hidden, so the skin shows them all
    while melange_loading is set."""
    HOME.setProperty("melange_loading", "1")
    for row in rows:
        HOME.setProperty(row, str(int(time.time() * 10)))
    monitor.waitForAbort(1)
    HOME.clearProperty("melange_loading")


class Player(xbmc.Player):
    episode = None

    def release(self):
        HOME.clearProperty("melange_starting")

    def onAVStarted(self):
        self.release()
        self.episode = None
        if self.isPlayingVideo():
            info = self.getVideoInfoTag()
            queue = xbmc.PlayList(xbmc.PLAYLIST_VIDEO)
            # Checked now, because Kodi has forgotten the position once a video ends.
            last = queue.getposition() >= queue.size() - 1
            if last and info.getMediaType() == "episode" and info.getDbId() > 0:
                self.episode = info.getDbId()

    def onPlayBackStopped(self):
        self.release()
        self.episode = None
        HOME.setProperty(pages.STOPPED, "1")  # you pressed Stop: the page you came from can come back at once

    def onPlayBackError(self):
        library.play_failed()
        self.episode = None

    # Kodi calls this only when a video reaches its end by itself.
    def onPlayBackEnded(self):
        ended, self.episode = self.episode, None
        upcoming = library.after(ended) if ended else None
        if upcoming:
            library.play("episode", upcoming, False)
        else:
            HOME.setProperty(pages.STOPPED, "1")  # the end, with nothing after it


class Monitor(xbmc.Monitor):
    stale = True

    def onNotification(self, sender, method, data):
        if method in ("VideoLibrary.OnScanFinished", "VideoLibrary.OnCleanFinished", "Player.OnStop"):
            self.stale = True
        elif method in ("VideoLibrary.OnUpdate", "VideoLibrary.OnRemove"):
            # A library sync sends one of these per title; OnScanFinished follows a scan.
            self.stale = self.stale or not json.loads(data or "{}").get("transaction")


class Fetcher:
    """Updates Seerr's lists in the background, so a slow server holds nothing up."""

    thread = None
    ahead = None
    due = 0
    changed = True  # show what is on disk at once

    def tick(self):
        if HOME.getProperty("melange_fetch"):
            HOME.clearProperty("melange_fetch")
            self.due = 0
        if time.time() >= self.due and not (self.thread and self.thread.is_alive()) and seerr.ADDON.getSetting("url"):
            self.due = time.time() + FETCH_EVERY
            self.thread = threading.Thread(target=self.fetch, daemon=True)
            self.thread.start()

    def look_ahead(self):
        if fetch_ahead():
            self.changed = True

    def fetch(self):
        try:
            self.changed = seerr.Seerr().update() or self.changed
            HOME.clearProperty("melange_signin")
            if not (self.ahead and self.ahead.is_alive()):
                self.ahead = threading.Thread(target=self.look_ahead, daemon=True)
                self.ahead.start()
        except seerr.SignedOut:
            HOME.setProperty("melange_signin", "1")
        except Exception as error:  # an unreachable server must not stop the service
            xbmc.log("melange: Seerr: %r" % error, xbmc.LOGWARNING)


def card_keys():
    """Every title a card can show: your library first, then the Seerr rows."""
    known = seerr.cached("ids") or {}
    keys = [scores.key(kind, known.get(number)) for (kind, _), number in library.jellyfin().items()]
    for name in discover.TITLES:
        keys += [scores.key(title["type"], title["id"]) for title in seerr.cached(name)]
    return list(dict.fromkeys(key for key in keys if key))


def fetch_ahead():
    """Get scores before a card is landed on. Waits while something is playing.
    True if it got any, so the rows can be loaded again with their backgrounds."""
    monitor, got = xbmc.Monitor(), False
    for key in card_keys():
        if scores.saved(key) is not None:
            continue
        while xbmc.getCondVisibility("Player.HasMedia"):
            if monitor.waitForAbort(10):
                return got
        if monitor.waitForAbort(0.2):
            return got
        try:
            scores.get(key)
            got = True
        except seerr.SignedOut:
            return got
        except Exception as error:  # one title without scores must not stop the rest
            xbmc.log("melange: scores for %s: %r" % (key, error), xbmc.LOGWARNING)
    return got


class Scores:
    """Puts the focused card's scores where the skin reads them."""

    seen, thread = "", None

    def tick(self):
        control = xbmc.getInfoLabel("System.CurrentControlID")
        key = xbmc.getInfoLabel("Container(%s).ListItem.Property(key)" % control) if control else ""
        settled, self.seen = key == self.seen, key
        if not key or key == HOME.getProperty("score.key"):
            return
        known = scores.saved(key)
        if known is not None:  # saved ones need no pause
            scores.show(HOME, key, known)
        elif settled and not (self.thread and self.thread.is_alive()):
            self.thread = threading.Thread(target=self.fetch, args=(key,), daemon=True)
            self.thread.start()

    def fetch(self, key):
        try:
            scores.show(HOME, key, scores.get(key))
        except seerr.SignedOut:
            pass
        except Exception as error:  # a score is not worth stopping the service for
            xbmc.log("melange: scores: %r" % error, xbmc.LOGWARNING)


def focus_first_row(monitor):
    """Nothing could take the focus while the rows were empty."""
    for _ in range(20):
        if xbmc.getCondVisibility("Integer.IsGreater(Container(5001).NumItems,0)") or monitor.waitForAbort(0.2):
            break
    xbmc.executebuiltin("SetFocus(5000)")
    xbmc.executebuiltin("SetFocus(5001)")


def main():
    player, monitor, fetcher, shown = Player(), Monitor(), Fetcher(), Scores()  # the player is kept for Kodi to call
    started = False
    while not monitor.waitForAbort(0.15):
        if xbmc.getCondVisibility("Window.IsActive(fullscreenvideo)"):
            continue  # not merely playing: a video backed out of plays on behind Home
        fetcher.tick()
        if seerr.ADDON.getSetting("url"):
            shown.tick()
        if not xbmc.getCondVisibility("Window.IsActive(home)"):
            continue
        if monitor.stale:
            monitor.stale = False
            if started:
                reload(monitor, "melange")
            else:
                # All rows in one pass: a second would start the Seerr rows' scripts twice.
                fetcher.changed = False
                reload(monitor, "melange", "melange_discover")
            if not started:
                focus_first_row(monitor)
                started = True
        elif fetcher.changed:
            fetcher.changed = False
            reload(monitor, "melange", "melange_discover")  # our cards carry Seerr's numbers


main()
