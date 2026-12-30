# Layout of the disk image window, read by dmgbuild.
app = defines["app"]  # noqa: F821
files = [app]
symlinks = {"Applications": "/Applications"}
icon_locations = {"Lichtpult.app": (180, 140), "Applications": (480, 140)}
background = defines["background"]  # noqa: F821
window_rect = ((200, 160), (660, 300 if defines.get("plain") else 500))  # noqa: F821
default_view = "icon-view"
icon_size = 112
text_size = 13
format = "UDZO"
