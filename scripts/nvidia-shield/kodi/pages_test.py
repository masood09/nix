"""Run with: nix shell nixpkgs#python3 --command python3 -B pages_test.py

How long the pages wait to come back after a video, against Kodi stood in for."""
import os
import sys
import types
import unittest

state = {"visible": set(), "props": {}, "clock": 0.0, "aborted": False}


class Home:
    def getProperty(self, key): return state["props"].get(key, "")
    def setProperty(self, key, value): state["props"][key] = value
    def clearProperty(self, key): state["props"].pop(key, None)


class Monitor:
    def waitForAbort(self, seconds):
        state["clock"] += seconds
        for when, action in list(state.get("script", [])):
            if state["clock"] >= when:
                action(); state["script"].remove((when, action))
        return state["aborted"] or state["clock"] > 600


def stub(name, **attrs):
    module = types.ModuleType(name); module.__dict__.update(attrs); sys.modules[name] = module


stub("xbmc", Monitor=Monitor, getCondVisibility=lambda c: all(part.strip() in state["visible"] for part in c.split("+")) if "|" not in c else any(part.strip() in state["visible"] for part in c.split("|")), executebuiltin=lambda c: None)
stub("xbmcgui", Window=lambda i: Home(), ACTION_MOVE_UP=3, ACTION_MOVE_DOWN=4)
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "plugin.video.melange"))
import pages  # noqa: E402

FULL = pages.FULL


def run(script, visible):
    state.update(visible=set(visible), props={}, clock=0.0, aborted=False, script=script)
    return pages.wait_until_left(), state["clock"]


class Waiting(unittest.TestCase):
    def test_a_stop_brings_the_page_back_at_once(self):
        def stop():
            state["visible"].clear(); state["props"][pages.STOPPED] = "1"
        result, seconds = run([(3, stop)], [FULL])
        self.assertTrue(result)
        self.assertLessEqual(seconds, 4, "no wait for a next episode that is not coming")

    def test_the_end_of_an_episode_waits_for_the_next_to_start(self):
        def ends(): state["visible"].clear()
        def next_starts(): state["visible"].update({FULL, "Player.HasVideo"})
        def next_ends_for_good(): state["visible"].clear(); state["props"][pages.STOPPED] = "1"
        result, seconds = run([(3, ends), (5, next_starts), (9, next_ends_for_good)], [FULL])
        self.assertTrue(result)
        self.assertGreaterEqual(seconds, 9, "it kept waiting while the next episode played")

    def test_with_no_next_episode_it_gives_up_waiting_after_a_few_seconds(self):
        def ends(): state["visible"].clear()
        result, seconds = run([(3, ends)], [FULL])
        self.assertTrue(result)
        self.assertGreaterEqual(seconds, 6)

    def test_backing_out_while_it_plays_returns_at_once(self):
        def back_out(): state["visible"].discard(FULL)
        result, seconds = run([(3, back_out)], [FULL, "Player.HasVideo"])
        self.assertTrue(result)
        self.assertLessEqual(seconds, 4)

    def test_a_stop_from_before_does_not_count(self):
        # the video it replaced stopped just before the new one reached the screen
        def old_stop_arrives(): state["props"][pages.STOPPED] = "1"
        def new_one_up(): state["visible"].update({FULL, "Player.HasVideo"})
        def backs_out(): state["visible"].discard(FULL)
        state.update(visible=set(), props={}, clock=0.0, aborted=False, script=[(0.5, old_stop_arrives), (1.5, new_one_up), (6, backs_out)])
        result = pages.wait_until_left()
        self.assertTrue(result)
        self.assertGreaterEqual(state["clock"], 6, "it waited for the new video, not the old stop")


unittest.main()
