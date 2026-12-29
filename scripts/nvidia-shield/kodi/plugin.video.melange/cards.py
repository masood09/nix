"""A title from Seerr as a card, for the grids and for the rows of Home."""
import xbmcgui

import rules
import scores


def title_item(title, dbid):
    kind = title["type"]
    here, state = rules.availability(title, dbid)
    item = xbmcgui.ListItem(title["title"], offscreen=True)
    item.setArt({"poster": rules.picture(title["poster"], "w342"), "backdrop": rules.picture(title.get("backdrop"), "w1280")})
    item.setProperty("facts", rules.short_facts(title, state))
    item.setProperty("plot", title["plot"])
    item.getVideoInfoTag().setPlot(title["plot"])
    item.setProperty("key", scores.key(kind, title["id"]))
    item.setProperty("detailed", "1")
    item.setProperty("badge", rules.badge(here, state))
    item.setProperty("open", "%d:%s:%d" % (title["id"], kind, dbid))
    return item
