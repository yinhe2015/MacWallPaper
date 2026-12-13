"""Write the Finder layout on macOS runners without an interactive Finder session."""
from pathlib import Path
import subprocess
import sys

from ds_store import DSStore, store as ds_store
from mac_alias import Alias

volume = Path(sys.argv[1])
background = volume / ".background" / "background.tiff"
alias = Alias.for_file(str(background)).to_bytes()
# Finder needs a native file bookmark in addition to the legacy image alias.
# Store its bytes verbatim rather than re-encoding them through mac_alias.
bookmark = subprocess.check_output(["xcrun", "swift", "Packaging/Bookmark.swift", str(background)])
ds_store.codecs.pop(b"pBBk", None)
with DSStore.open(str(volume / ".DS_Store"), "w+") as store:
    store["."]["vSrn"] = ("long", 1)
    store["."]["pBBk"] = ("blob", bookmark)
    store["."]["bwsp"] = {
        "WindowBounds": "{{120, 352}, {680, 458}}",
        "ShowStatusBar": False,
        "ShowToolbar": False,
        "ShowTabView": False,
        "ShowSidebar": False,
        "ContainerShowSidebar": False,
        "ShowPathbar": False,
    }
    store["."]["icvp"] = {
        "viewOptionsVersion": 1,
        "backgroundType": 2,
        "backgroundColorRed": 1.0,
        "backgroundColorGreen": 1.0,
        "backgroundColorBlue": 1.0,
        "axTextSize": 13.0,
        "backgroundImageAlias": alias,
        "arrangeBy": "none",
        "iconSize": 112.0,
        "textSize": 13.0,
        "gridSpacing": 100.0,
        "gridOffsetX": 0.0,
        "gridOffsetY": 0.0,
        "labelOnBottom": True,
        "showIconPreview": True,
        "showItemInfo": False,
    }
    store["MacWallPaper.app"]["Iloc"] = (174, 235)
    store["Applications"]["Iloc"] = (506, 235)
    store[".background"]["Iloc"] = (1050, 640)
