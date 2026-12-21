"""Brings back the pages a video was started from, once you leave the video.

They have to close to let the picture through, which used to leave Home behind it.
"""
import contextlib

import xbmc
import xbmcgui

NOWPLAYING = 29  # the button that goes back to a video playing behind a page
FULL = "Window.IsActive(fullscreenvideo)"
FAILED = "melange_failed"  # set on the home window by whatever saw a video fail to start
STOPPED = "melange_stopped"  # set when a video stopped and nothing follows it: you pressed Stop, or the film ended

stack = []  # [show, arguments, window] of each page now open, the outermost first
left = []  # the (show, arguments) to reopen after a video
after = []  # a builtin for when the last page has closed: a window cannot be opened from under one


@contextlib.contextmanager
def opened(show, **arguments):
    stack.append([show, arguments, None])
    try:
        yield arguments  # a page notes here where to come back to
    finally:
        stack.pop()


def window(page):
    stack[-1][2] = page


def remember():
    """Note what is open, and close the pages underneath the one that is starting a video."""
    # Not the episode it was opened on: the next one may have played itself by the way back.
    left[:] = [(show, dict(arguments, episode=0) if "episode" in arguments else arguments) for show, arguments, _ in stack]
    xbmcgui.Window(10000).clearProperty(FAILED)
    xbmcgui.Window(10000).clearProperty(STOPPED)
    # Each has to be closed from here: one Kodi closes for us never returns from doModal,
    # so nothing after it would run.
    for _, _, page in reversed(stack[:-1]):
        page.close()


def playing_behind():
    return xbmc.getCondVisibility("Player.HasVideo + !Window.IsActive(fullscreenvideo)")


def pill(page, action, is_top, below):
    """Up from a page's top row reaches the Now Playing button, and Down from it returns.
    True if the key was used. Done here, as the skin's own links do not cross the nested lists."""
    what = action.getId()
    try:
        focus = page.getFocusId()
    except RuntimeError:  # nothing has the focus yet
        return False
    if what == xbmcgui.ACTION_MOVE_UP and playing_behind() and is_top(focus):
        page.setFocusId(NOWPLAYING)
        return True
    if what == xbmcgui.ACTION_MOVE_DOWN and focus == NOWPLAYING:
        page.setFocusId(below() if callable(below) else below)
        return True
    return False


def to_video():
    """From a page: close what is open, remembering it, and show the video. Backing out of it
    brings the pages back."""
    remember()
    xbmc.executebuiltin("Dialog.Close(all,true)")
    xbmc.executebuiltin("ActivateWindow(fullscreenvideo)")


def follow(then):
    """Called by a page that has filled itself: open the one that was on top of it."""
    if then:
        (show, arguments), rest = then[0], then[1:]
        show(then=rest, **arguments)


def run(show, **arguments):
    then = []
    while True:
        del left[:]
        show(then=then, **arguments)
        if after:
            xbmc.executebuiltin(after.pop())
            return
        if not left or not wait_until_left():
            return
        (show, arguments), then = left[0], left[1:]


def wait_until_left():
    """True once the video has been backed out of or has finished; False if Kodi is closing."""
    monitor = xbmc.Monitor()
    for _ in range(120):
        if xbmc.getCondVisibility(FULL):
            break
        if xbmcgui.Window(10000).getProperty(FAILED):
            return True
        if monitor.waitForAbort(0.5):
            return False
    else:  # it never started: come back unless something is asking a question
        return not xbmc.getCondVisibility("Player.HasMedia | System.HasActiveModalDialog")
    home = xbmcgui.Window(10000)
    home.clearProperty(STOPPED)  # one from before is of the video this replaced
    gone = 0
    while not monitor.waitForAbort(0.5):
        if xbmc.getCondVisibility(FULL):
            gone = 0
        elif xbmc.getCondVisibility("Player.HasVideo"):
            return True  # backed out: it plays on behind
        elif home.getProperty(STOPPED):
            return True  # stopped, with no next episode to wait for
        else:
            gone += 1
            if gone >= 8:  # long enough for the next episode to have started
                return True
    return False
