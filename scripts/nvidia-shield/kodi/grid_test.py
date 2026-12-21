"""Run with: nix shell nixpkgs#python3 --command python3 -B grid_test.py

The paging of a grid of titles, against Kodi and Seerr stood in for."""
import sys, threading, time, types, unittest
toasts = []
def stub(name, **attrs):
    m = types.ModuleType(name); m.__dict__.update(attrs); sys.modules[name] = m; return m
class Addon:
    def __init__(self, *a): pass
    def getSetting(self, k): return "http://x"
    def getAddonInfo(self, k): return "/tmp"
class Window: pass
stub("xbmc", log=lambda *a: None, LOGERROR=4, LOGWARNING=2, Monitor=lambda: types.SimpleNamespace(waitForAbort=lambda t: True), getCondVisibility=lambda c: False, getInfoLabel=lambda l: "", executebuiltin=lambda c: None)
stub("xbmcaddon", Addon=Addon); stub("xbmcvfs", translatePath=lambda p: "/tmp")
stub("xbmcgui", WindowXMLDialog=Window, WindowXML=Window, Window=lambda i: types.SimpleNamespace(getProperty=lambda k: "", setProperty=lambda k, v: None, clearProperty=lambda k: None), ListItem=lambda *a, **k: types.SimpleNamespace(setArt=lambda a: None, setProperty=lambda k, v: None, getVideoInfoTag=lambda: types.SimpleNamespace(setPlot=lambda p: None)),
     Dialog=lambda: types.SimpleNamespace(notification=lambda *a: toasts.append(a[1])), NOTIFICATION_ERROR=1, NOTIFICATION_INFO=0)
import os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "plugin.video.homerows"))
import browse, seerr

class Control:
    def __init__(self): self.items = []
    def addItems(self, items): self.items += items
    def reset(self): self.items = []
class Fake(browse.Grid):
    def __init__(self, script):
        self.script, self.calls, self.control = script, [], Control()
        self.guard, self.flight, self.owned = threading.Lock(), threading.Lock(), {}
        self.begin()
    def getControl(self, i): return self.control
    def fetch(self, number):
        self.calls.append(number); time.sleep(0.05)
        what = self.script.pop(0) if self.script else "ok"
        if what != "ok": raise what
        return [{"type": "movie", "id": number * 10 + i, "title": "T", "poster": "", "plot": "", "status": 1, "date": "2024", "jellyfin": ""} for i in range(2)], 3
browse.cards.title_item = lambda t, dbid: t

class Paging(unittest.TestCase):
    def setUp(self): toasts.clear()
    def test_a_failure_is_said_once_and_asked_again_after_the_pause(self):
        page = Fake([OSError("down"), OSError("down")])
        self.assertFalse(page.grow(1)); self.assertEqual(1, len(toasts)); self.assertEqual(0, page.loaded)
        page.more(); self.assertEqual([1], page.calls, "still waiting out the pause")
        page.retry_at = 0
        self.assertFalse(page.grow(1)); self.assertEqual(1, len(toasts), "said once while it keeps failing")
        page.retry_at = 0
        self.assertTrue(page.grow(1)); self.assertEqual(1, page.loaded); self.assertFalse(page.failing)
    def test_one_failure_does_not_end_the_list(self):
        page = Fake([ValueError("html")]); page.grow(1)
        self.assertEqual(1, page.last and page.loaded + 1, "pages still to come")
        self.assertGreater(page.last, page.loaded)
    def test_signed_out_stops_the_asking(self):
        page = Fake([seerr.SignedOut()]); page.grow(1); self.assertEqual(page.loaded, page.last)
    def test_two_askers_do_not_count_a_page_twice(self):
        page = Fake([]); results = []
        threads = [threading.Thread(target=lambda: results.append(page.grow(5))) for _ in range(3)]
        [t.start() for t in threads]; [t.join() for t in threads]
        self.assertEqual(sorted(set(page.calls)), sorted(page.calls), "no page was fetched twice")
        self.assertEqual(list(range(1, page.loaded + 1)), page.calls[:page.loaded])
    def test_a_list_started_again_ignores_a_late_failure(self):
        page = Fake([OSError("slow")]); old = threading.Thread(target=page.grow, args=(1,)); old.start()
        time.sleep(0.01); page.begin(); old.join()
        self.assertFalse(page.failing); self.assertEqual(1, page.last)
    def test_a_late_page_for_an_old_list_is_dropped(self):
        page = Fake([]); old = threading.Thread(target=page.grow, args=(1,)); old.start()
        time.sleep(0.01); page.begin(); old.join()
        self.assertEqual([], page.control.items)
    def test_a_card_that_cannot_be_built_is_not_recorded(self):
        page = Fake([])
        real = browse.cards.title_item
        browse.cards.title_item = lambda t, d: 1 / 0
        try:
            self.assertFalse(page.grow(1))
        finally:
            browse.cards.title_item = real
        self.assertEqual((0, set()), (page.loaded, page.keys))
unittest.main(verbosity=1)
