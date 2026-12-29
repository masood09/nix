"""Asking what to look for. What Seerr has is listed by the grid page."""
from urllib.parse import quote

import xbmcgui


def ask():
    """(path, heading) of the results for a name typed in, or None."""
    text = xbmcgui.Dialog().input("Search Seerr").strip()
    if not text:
        return None
    # Encoded here, with %20 for a space: Seerr refuses the "+" that urlencode writes.
    return "search?query=" + quote(text, safe=""), "Results for " + text
