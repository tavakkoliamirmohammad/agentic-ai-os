# Draws the wallpaper and window frames, and writes the desktop's settings.
import glob, json, os, re, shutil, subprocess, urllib.parse, urllib.request, numpy as np
from PIL import Image, ImageDraw
C = "/home/guest/.config"; T = "/usr/share/themes"; X = C + "/xfce4/xfconf/xfce-perchannel-xml"
BAR, EDGE, TEXT, DIM = "#1c1c28", "#4a4a63", "#eef0fb", "#9a9eb8"

def wallpaper(path, w=3840, h=2160):
    y, x = np.mgrid[0:h, 0:w].astype(np.float32); x /= w; y /= h
    img = np.array([17, 16, 32], np.float32) + y[..., None] * np.array([14, 10, 34], np.float32)
    for cx, cy, r, color, a in [(.12, .02, .50, (58, 92, 214), .50), (.88, .10, .46, (126, 64, 214), .60), (.60, .62, .50, (34, 120, 190), .28)]:
        g = a * np.exp(-(((x - cx) * 1.6) ** 2 + (y - cy) ** 2) / r ** 2)[..., None]
        img = img * (1 - g) + np.array(color, np.float32) * g
    for base, amp, k, ph, color, a in [(.60, .085, 1.0, .3, (88, 76, 214), .42), (.70, .075, 1.25, 1.9, (150, 72, 205), .42),
                                       (.79, .06, 1.1, 3.5, (214, 84, 160), .36), (.88, .05, 1.4, 5.0, (28, 24, 58), .78)]:
        line = base + amp * np.sin(2 * np.pi * k * x + ph) + amp * .35 * np.sin(2 * np.pi * k * 2.1 * x + ph * 2)
        inside = np.clip((y - line) * h / 2, 0, 1)
        g = (inside * a * np.exp(-np.clip(y - line, 0, 1) * 2.2))[..., None]
        img = img * (1 - g) + np.array(color, np.float32) * g
    img += np.random.default_rng(1).uniform(-1.2, 1.2, (h, w, 1))      # avoids visible bands
    Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).save(path, quality=93)

def frames(name, s):  # window borders; s=2 for 4K screens
    d = f"{T}/{name}/xfwm4"; os.makedirs(d, exist_ok=True); H, R = 34 * s, 11 * s
    def save(im, *names):
        for n in names: im.save(f"{d}/{n}.png")
    for st in ("active", "inactive"):
        bar = Image.new("RGBA", (8 * s, H), BAR); ImageDraw.Draw(bar).rectangle([0, 0, 8 * s, s - 1], EDGE)
        save(bar, *[f"title-{i}-{st}" for i in range(1, 6)])
        big = Image.new("RGBA", (R * 8, H * 4)); g = ImageDraw.Draw(big)
        g.rounded_rectangle([0, 0, R * 16, H * 8], R * 4, EDGE); g.rounded_rectangle([4 * s, 4 * s, R * 16, H * 8], (R - s) * 4, BAR)
        left = big.resize((R * 2, H), Image.LANCZOS).crop((0, 0, R, H)); save(left, f"top-left-{st}"); save(left.transpose(Image.FLIP_LEFT_RIGHT), f"top-right-{st}")
        edge = Image.new("RGBA", (s, 8 * s), EDGE); save(edge, f"left-{st}", f"right-{st}", f"bottom-left-{st}", f"bottom-right-{st}")
        save(Image.new("RGBA", (8 * s, s), EDGE), f"bottom-{st}"); save(Image.new("RGBA", (s, s), EDGE), f"bottom-left-{st}", f"bottom-right-{st}")
    for b, color in (("close", "#ff6b6b"), ("maximize", "#4cd07d"), ("hide", "#ffc24b")):
        for st in ("active", "inactive", "prelight", "pressed"):
            im = Image.new("RGBA", (22 * s * 4, H * 4), BAR); g = ImageDraw.Draw(im); cx, cy, r = 11 * s * 4, H * 2 + 2 * s, 6.5 * s * 4
            g.rectangle([0, 0, 22 * s * 4, 4 * s - 1], EDGE)
            g.ellipse([cx - r, cy - r, cx + r, cy + r], "#44465a" if st == "inactive" else color)
            if st in ("prelight", "pressed"):
                q, w = 2.8 * s * 4, int(1.3 * s * 4)
                if b == "close": g.line([cx - q, cy - q, cx + q, cy + q], "#3a1010", w); g.line([cx - q, cy + q, cx + q, cy - q], "#3a1010", w)
                else: g.line([cx - q * 1.2, cy, cx + q * 1.2, cy], "#22301f", w)
                if b == "maximize": g.line([cx, cy - q * 1.2, cx, cy + q * 1.2], "#22301f", w)
            save(im.resize((22 * s, H), Image.LANCZOS), f"{b}-{st}")
            if b == "maximize": save(im.resize((22 * s, H), Image.LANCZOS), f"maximize-toggled-{st}")
    open(d + "/themerc", "w").write(f"""active_text_color={TEXT}
inactive_text_color={DIM}
title_shadow_active=false
title_shadow_inactive=false
full_width_title=true
button_offset={6 * s}
button_spacing=0
maximized_offset={6 * s}
title_horizontal_offset={4 * s}
shadow_delta_x=0
shadow_delta_y={-4 * s}
shadow_delta_width=0
shadow_delta_height=0
shadow_opacity=55
""")

def tag(v): return ("bool", str(v).lower()) if isinstance(v, bool) else ("int", v) if isinstance(v, int) else ("double", v) if isinstance(v, float) else ("string", v)
def xml(channel, settings):  # {"a/b": value} -> the desktop's own settings format
    tree = {}
    for k, v in settings.items():
        n = tree
        for p in k.split("/"): n = n.setdefault(p, {})
        n[""] = v
    def out(n, ind):
        r = ""
        for k, c in n.items():
            if k == "": continue
            v = c.get(""); kids = out(c, ind + " ")
            if isinstance(v, list): head = 'type="array"'; kids = "".join('%s <value type="%s" value="%s"/>\n' % (ind, *tag(i)) for i in v) + kids
            elif v is None: head = 'type="empty"'
            else: head = 'type="%s" value="%s"' % tag(v)
            r += f'{ind}<property name="{k}" {head}>\n{kids}{ind}</property>\n'
        return r
    open(f"{X}/{channel}.xml", "w").write(f'<?xml version="1.0" encoding="UTF-8"?>\n<channel name="{channel}" version="1.0">\n{out(tree, " ")}</channel>\n')

os.makedirs(X, exist_ok=True); os.makedirs(C + "/gtk-3.0", exist_ok=True); os.makedirs("/usr/share/backgrounds", exist_ok=True)
wallpaper("/usr/share/backgrounds/spark.jpg"); frames("Spark", 1); frames("Spark-2x", 2)
xml("xsettings", {"Net/ThemeName": "Orchis-Purple-Dark", "Net/IconThemeName": "Papirus-Dark", "Gtk/CursorThemeName": "Bibata-Modern-Ice", "Gtk/CursorThemeSize": 24,
    "Gtk/FontName": "Inter 10", "Gtk/MonospaceFontName": "JetBrains Mono 10", "Gtk/DecorationLayout": "menu:minimize,maximize,close", "Gdk/WindowScalingFactor": 1,
    "Xft/Antialias": 1, "Xft/Hinting": 1, "Xft/HintStyle": "hintslight", "Xft/RGBA": "none"})
xml("xfwm4", {"general/theme": "Spark", "general/title_font": "Inter Semi-Bold 10", "general/button_layout": "O|HMC", "general/title_alignment": "center", "general/use_compositing": False, "general/margin_bottom": 84,
    "general/show_frame_shadow": True, "general/show_popup_shadow": True, "general/show_dock_shadow": False, "general/workspace_count": 1, "general/placement_ratio": 100,
    "general/cycle_tabwin_mode": 0, "general/snap_to_border": True, "general/tile_on_move": True, "general/scroll_workspaces": False})
# Menu entries for the buttons that do not bring their own, and the apps for the bottom bar: each one with its own window.
def shown(f):     # the menu entry, if it opens a window
    e = open(f).read().split("[Desktop Entry]", 1)[-1].split("\n[", 1)[0]; e = dict(l.split("=", 1) for l in e.split("\n") if "=" in l and l[0] != "#")
    return e if e.get("Type") == "Application" and "true" not in (e.get("Terminal"), e.get("NoDisplay"), e.get("Hidden")) else None
pins = []
for app in open("/usr/local/share/spark/order").read().split():
    files = f"/usr/local/share/spark/apps/{app}/files"
    own = [f for f in open(files).read().split("\n") if re.fullmatch("/usr/share/applications/[^/]+[.]desktop", f)] if os.path.exists(files) else []
    windows = [f for f in own if shown(f)][:1]; pins += windows
    for line in open("/usr/local/share/spark/buttons"):
        _, name, about, command, kind, owner = [part.strip() for part in line.split("|")]
        if owner != app or (kind == "window" and windows) or (kind == "terminal" and own): continue
        icon = "utilities-terminal"
        if kind != "terminal": icon = "google-chrome" if kind == "web" else "application-x-executable"
        if kind == "web":     # the site's own icon
            try:
                site = urllib.parse.quote(urllib.parse.urlsplit(command).hostname)
                data = urllib.request.urlopen(f"https://www.google.com/s2/favicons?sz=128&domain={site}", timeout=20).read()
                if data[:4] == b"\x89PNG": icon = f"/usr/share/pixmaps/{site}.png"; open(icon, "wb").write(data)
            except OSError: pass
        f = f"/usr/share/applications/spark-{re.sub('[^a-z0-9]+', '-', name.lower())}.desktop"
        open(f, "w").write(f"[Desktop Entry]\nType=Application\nName={name}\nComment={about}\nExec={'google-chrome --app=' * (kind == 'web')}{command}\nIcon={icon}\n"
            f"Terminal={'true' if kind == 'terminal' else 'false'}\nCategories=Development;\n")
        if kind != "terminal": pins.append(f)

panel = {"configver": 2, "panels": [1, 2, 3, 4], "panels/dark-mode": True}
# The top bar is three pieces side by side, so the clock is in the middle of the screen whatever is next to it.
bar = {"size": 32, "icon-size": 18, "background-style": 1, "background-rgba": [.07, .07, .12, .30]}
for n, o in ((1, bar | {"position": "p=6;x=0;y=0", "length": 40, "plugin-ids": [1]}),
             (3, bar | {"position": "p=9;x=0;y=0", "length": 20, "plugin-ids": [2, 3, 7]}),
             (4, bar | {"position": "p=2;x=0;y=0", "length": 40, "plugin-ids": [8, 6, 4, 5]}),
             (2, {"position": "p=0;x=960;y=1038", "length": 1, "length-adjust": True, "size": 60, "icon-size": 44, "background-style": 1, "background-rgba": [.10, .10, .17, .38], "plugin-ids": [9, *range(20, 20 + len(pins)), 13, 14, 15, 16]})):
    panel |= {f"panels/panel-{n}/{k}": v for k, v in (o | {"position-locked": True}).items()}
panel |= {"plugins/plugin-1": "whiskermenu", "plugins/plugin-1/button-icon": "/usr/share/icons/spark.svg", "plugins/plugin-1/button-title": "Applications", "plugins/plugin-1/show-button-title": True,
    "plugins/plugin-1/menu-width": 480, "plugins/plugin-1/menu-height": 520, "plugins/plugin-1/menu-opacity": 95, "plugins/plugin-1/show-command-lockscreen": False,
    "plugins/plugin-1/favorites": [os.path.basename(f) for f in pins] + ["xfce4-terminal.desktop", "org.gnome.Nautilus.desktop"], "plugins/plugin-2": "separator", "plugins/plugin-2/expand": True, "plugins/plugin-2/style": 0,
    "plugins/plugin-3": "clock", "plugins/plugin-3/digital-layout": 3, "plugins/plugin-3/digital-time-format": "%a %e %b   %H:%M", "plugins/plugin-3/digital-time-font": "Inter Semi-Bold 10",
    "plugins/plugin-4": "separator", "plugins/plugin-4/style": 0, "plugins/plugin-5": "launcher", "plugins/plugin-5/items": ["logout.desktop"],
    "plugins/plugin-5/show-label": True, "plugins/plugin-6": "genmon", "plugins/plugin-7": "separator", "plugins/plugin-7/expand": True, "plugins/plugin-7/style": 0, "plugins/plugin-8": "separator", "plugins/plugin-8/expand": True, "plugins/plugin-8/style": 0,
    "plugins/plugin-15": "separator", "plugins/plugin-15/style": 1, "plugins/plugin-16": "tasklist", "plugins/plugin-16/show-labels": False,
    "plugins/plugin-16/grouping": 1, "plugins/plugin-16/flat-buttons": True, "plugins/plugin-16/show-handle": False}
def launcher(n, name, command, icon):
    d = f"{C}/xfce4/panel/launcher-{n}"; os.makedirs(d, exist_ok=True); f = name.lower().replace(" ", "") + ".desktop"
    open(f"{d}/{f}", "w").write(f"[Desktop Entry]\nType=Application\nName={name}\nExec={command}\nIcon={icon}\nStartupNotify=true\n")
    panel.update({f"plugins/plugin-{n}": "launcher", f"plugins/plugin-{n}/items": [f]})
launcher(9, "Welcome", "/usr/bin/python3.12 /usr/local/lib/welcome.py", "org.spark.Welcome")
for n, f in enumerate(pins, 20):     # each with the name, icon and command of its own menu entry
    d = f"{C}/xfce4/panel/launcher-{n}"; os.makedirs(d, exist_ok=True); shutil.copy(f, d)
    panel |= {f"plugins/plugin-{n}": "launcher", f"plugins/plugin-{n}/items": [os.path.basename(f)]}
launcher(13, "Terminal", "xfce4-terminal", "utilities-terminal"); launcher(14, "Files", "nautilus --new-window", "folder")
launcher(5, "Log Out", "xfce4-session-logout", "system-log-out"); xml("xfce4-panel", panel)
xml("xfce4-desktop", {f"desktop-icons/{k}": v for k, v in {"style": 2, "icon-size": 52, "file-icons/show-home": False, "file-icons/show-filesystem": False, "file-icons/show-trash": False, "file-icons/show-removable": False}.items()})
xml("xfce4-terminal", {"font-name": "JetBrains Mono 11", "font-use-system": False, "color-background": "#161626", "color-foreground": TEXT, "color-cursor": "#b69cff", "color-cursor-use-default": False,
    "background-mode": "TERMINAL_BACKGROUND_TRANSPARENT", "background-darkness": .46, "misc-menubar-default": False, "misc-default-geometry": "104x28", "misc-cursor-shape": "TERMINAL_CURSOR_SHAPE_IBEAM",
    "scrolling-bar": "TERMINAL_SCROLLBAR_NONE", "scrolling-lines": 10000,
    "color-palette": "#45475a;#f38ba8;#a6e3a1;#f9e2af;#89b4fa;#cba6f7;#94e2d5;#bac2de;#585b70;#f38ba8;#a6e3a1;#f9e2af;#89b4fa;#cba6f7;#94e2d5;#a6adc8"})
open("/usr/share/icons/spark.svg", "w").write('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M12 1c1 7 4 10 11 11-7 1-10 4-11 11-1-7-4-10-11-11 7-1 10-4 11-11z" fill="#b69cff"/></svg>\n')
open(C + "/gtk-3.0/gtk.css", "w").write("""
.xfce4-panel.background { color: #eef0fb; font-weight: 500; border: none; }
.xfce4-panel button { border-radius: 10px; padding: 2px 8px; }
.xfce4-panel button:hover { background-color: rgba(255, 255, 255, .10); }
window.background:not(.csd):not(.popup):not(.xfce4-panel), menubar, toolbar, .sidebar, .sidebar .view, statusbar { background-color: #1c1c28; }
window.background:not(.csd) .view:not(:selected), window.background:not(.csd) iconview:not(:selected) { background-color: #212130; }
.sidebar .view:not(:selected) { background-color: #1c1c28; }
#whiskermenu-window, #whiskermenu-window.background { background-color: rgba(24, 24, 40, .90); border: none; box-shadow: none; }
#whiskermenu-window > frame, #whiskermenu-window > frame > border, #whiskermenu-window box, #whiskermenu-window scrolledwindow, #whiskermenu-window viewport, #whiskermenu-window treeview:not(:selected), #whiskermenu-window iconview:not(:selected), #whiskermenu-window .view:not(:selected) { background-color: transparent; border: none; box-shadow: none; }
#whiskermenu-window entry { background-color: rgba(255, 255, 255, .08); }
#whiskermenu-window button:checked { background-color: rgba(182, 156, 255, .28); color: #ffffff; }
menu, .menu, .context-menu { background-color: #26263a; border: none; box-shadow: none; }
menu separator { background-color: rgba(255, 255, 255, .12); }
terminal, vte-terminal { padding: 14px; }
""")
# Nothing is saved, so the Log Out window does not offer it.
os.makedirs("/etc/xdg/xfce4/kiosk", exist_ok=True)
open("/etc/xdg/xfce4/kiosk/kioskrc", "w").write("[xfce4-session]\nSaveSession=NONE\n")
# Frosted glass: blurs whatever is behind see-through windows, on the GPU.
open(C + "/picom.conf", "w").write("""backend = "glx"; vsync = true; use-damage = true; unredir-if-possible = true;
blur-method = "dual_kawase"; blur-strength = 8;
blur-background-exclude = [ "window_type = 'desktop'", "window_type = 'tooltip'", "window_type = 'dnd'", "_GTK_FRAME_EXTENTS@ && class_g != 'org.gnome.Nautilus' && class_g != 'org.spark.Welcome'", "(class_g = 'org.gnome.Nautilus' || class_g = 'org.spark.Welcome') && window_type != 'normal'" ];
corner-radius = 14;
rounded-corners-exclude = [ "window_type = 'desktop'", "window_type = 'tooltip'", "window_type = 'dock' && y = 0", "_NET_WM_STATE@[*] = '_NET_WM_STATE_MAXIMIZED_VERT'", "_GTK_FRAME_EXTENTS@ && class_g != 'org.gnome.Nautilus' && class_g != 'org.spark.Welcome'", "(class_g = 'org.gnome.Nautilus' || class_g = 'org.spark.Welcome') && window_type != 'normal'" ];
frame-opacity = 0.68;
opacity-rule = [ "90:class_g = 'Xfce4-settings-manager'" ];
shadow = true; shadow-radius = 26; shadow-opacity = 0.42; shadow-offset-x = -26; shadow-offset-y = -16;
shadow-exclude = [ "window_type = 'desktop'", "window_type = 'tooltip'", "window_type = 'dock' && y = 0", "_GTK_FRAME_EXTENTS@ && class_g != 'org.gnome.Nautilus' && class_g != 'org.spark.Welcome'", "(class_g = 'org.gnome.Nautilus' || class_g = 'org.spark.Welcome') && window_type != 'normal'" ];
fading = true; fade-delta = 6; fade-in-step = 0.08; fade-out-step = 0.08;
animations = ( { triggers = [ "open", "show" ]; preset = "appear"; scale = 0.88; duration = 0.22; },
  { triggers = [ "close", "hide" ]; preset = "disappear"; scale = 0.90; duration = 0.16; },
  { triggers = [ "size" ]; preset = "geometry-change"; duration = 0.18; } );
""")
os.makedirs(C + "/autostart", exist_ok=True)
open(C + "/autostart/picom.desktop", "w").write("[Desktop Entry]\nType=Application\nName=Glass\nExec=sh /usr/local/lib/start-glass\n")
open("/usr/local/lib/start-glass", "w").write("""# The blur needs the real graphics card. Without it, the desktop's own plain see-through effect takes over.
# The bars have to be on the screen first, or the top one can stay invisible.
for i in $(seq 20); do
  dbus-send --session --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.NameHasOwner string:org.xfce.Panel 2>/dev/null | grep -q true && break
  sleep 0.5
done
sleep 2
(sleep 2; exec /usr/bin/python3.12 /usr/local/lib/welcome.py) &   # opens once the glass is up
if [ -n "$GLASS" ] || glxinfo -B 2>/dev/null | grep -q "OpenGL vendor string: NVIDIA"; then
  for i in 1 2 3; do picom --config ~/.config/picom.conf > /tmp/picom.log 2>&1; sleep 1; done
fi
xfconf-query -c xfwm4 -p /general/use_compositing -s true
""")
# The file manager is GNOME Files, in the same glass. Xfce's own one is hidden.
os.makedirs(C + "/gtk-4.0", exist_ok=True)
open(C + "/gtk-4.0/gtk.css", "w").write("""@define-color window_bg_color rgba(24, 24, 40, .50);
@define-color view_bg_color rgba(24, 24, 40, 0);
@define-color headerbar_bg_color rgba(255, 255, 255, 0);
@define-color headerbar_backdrop_color rgba(255, 255, 255, 0);
@define-color headerbar_shade_color rgba(255, 255, 255, 0);
@define-color sidebar_bg_color rgba(255, 255, 255, .05);
@define-color sidebar_backdrop_color rgba(255, 255, 255, .05);
@define-color secondary_sidebar_bg_color rgba(255, 255, 255, .03);
@define-color popover_bg_color #26263a;
@define-color dialog_bg_color #222234;
@define-color accent_bg_color #7d5fe6;
@define-color accent_color #b69cff;
window.csd { background-color: rgba(24, 24, 40, .42); box-shadow: 0 0 0 12px rgba(24, 24, 40, .42); outline: none; border-radius: 0; }
.sidebar-pane { border-radius: 12px; }
windowcontrols > button { min-width: 14px; min-height: 24px; padding: 0; margin: 0 4px; }
windowcontrols > button > image { -gtk-icon-size: 12px; min-width: 14px; min-height: 14px; margin: 5px 0; padding: 0; border-radius: 99px; color: transparent; }
windowcontrols > button.close > image { background-color: #ff6b6b; }
windowcontrols > button.maximize > image { background-color: #4cd07d; }
windowcontrols > button.minimize > image { background-color: #ffc24b; }
windowcontrols > button:hover > image { color: rgba(0, 0, 0, .65); }
window:backdrop windowcontrols > button > image { background-color: #55576e; }
""")
open("/usr/share/glib-2.0/schemas/99_spark.gschema.override", "w").write("""[org.gnome.desktop.interface]
color-scheme='prefer-dark'
icon-theme='Papirus-Dark'
font-name='Inter 10'
[org.gnome.desktop.wm.preferences]
button-layout=':minimize,maximize,close'
""")
subprocess.run(["glib-compile-schemas", "/usr/share/glib-2.0/schemas"], check=True)
browser = [os.path.basename(f) for f in pins if "x-scheme-handler/https" in shown(f).get("MimeType", "")][:1]     # links open in the first browser of the app list
open(C + "/mimeapps.list", "w").write("[Default Applications]\ninode/directory=org.gnome.Nautilus.desktop\n"
    + "".join(f"{t}={b}\n" for b in browser for t in ("text/html", "x-scheme-handler/http", "x-scheme-handler/https"))
    + "".join(f"image/{t}=org.gnome.eog.desktop\n" for t in ("png", "jpeg", "gif", "webp", "bmp", "tiff", "svg+xml")))
open(C + "/xfce4/helpers.rc", "w").write("FileManager=nautilus\n" + ("WebBrowser=google-chrome\n" if "google-chrome" in str(browser) else ""))
for f in glob.glob("/usr/share/applications/thunar*.desktop"):
    t = open(f).read(); open(f, "w").write(t.replace("[Desktop Entry]\n", "[Desktop Entry]\nNoDisplay=true\n", 1))
for f in glob.glob("/usr/share/icons/Papirus*/*/places/*-violet*.svg"):  # violet folders, to match
    name = f.replace("-violet", "")
    if os.path.islink(name): os.remove(name); os.symlink(os.path.basename(f), name)
for f in glob.glob("/usr/share/icons/Papirus*/*/apps/org.gnome.Nautilus.svg"):
    if os.path.exists(os.path.dirname(f) + "/../places/folder-violet.svg"): os.remove(f); os.symlink("../places/folder-violet.svg", f)
# The CPU, GPU and memory meter in the top bar. The Spark's GPU shares the machine's memory.
open("/usr/local/lib/spark-meter", "w").write("""g=$(nvidia-smi --query-gpu=utilization.gpu,temperature.gpu --format=csv,noheader,nounits 2>/dev/null)
last=$(cat /tmp/.meter 2>/dev/null); now=$(awk '/^cpu / {print $2+$3+$4+$7+$8+$9, $2+$3+$4+$5+$6+$7+$8+$9}' /proc/stat); echo "$now" > /tmp/.meter
awk -v g="$g" -v last="${last:-0 0}" -v now="$now" '/^MemTotal/ {t = $2 / 1048576} /^MemAvailable/ {a = $2 / 1048576} END {
  split(g, x, ", "); split(last, l, " "); split(now, n, " "); c = n[2] > l[2] ? 100 * (n[1] - l[1]) / (n[2] - l[2]) : 0; u = t - a; dim = "<span foreground=\\"#a9adc9\\">"
  gc = x[1] >= 80 ? "#b69cff" : "#eef0fb"; mc = u / t >= .85 ? "#ff8f70" : "#eef0fb"
  printf "<txt>" dim "CPU</span> <span foreground=\\"%s\\">%.0f%%</span>    ", (c >= 80 ? "#b69cff" : "#eef0fb"), c
  printf dim "GPU</span> <span foreground=\\"%s\\">%s</span>    " dim "Memory</span> <span foreground=\\"%s\\">%.0f of %.0f GB</span></txt>", gc, (g == "" ? "off" : x[1] "%"), mc, u, t
  printf "<tool>GPU temperature: %s °C\\nMemory is shared by the GPU and the programs.</tool>\\n", (g == "" ? "?" : x[2]) }' /proc/meminfo
""")
open(C + "/xfce4/panel/genmon-6.rc", "w").write("Command=sh /usr/local/lib/spark-meter\nUseLabel=0\nText=\nUpdatePeriod=3000\nFont=Inter Semi-Bold 10\n")

os.makedirs("/usr/share/icons/hicolor/scalable/apps", exist_ok=True)
open("/usr/share/icons/hicolor/scalable/apps/org.spark.Welcome.svg", "w").write(open("/usr/share/icons/spark.svg").read())
subprocess.run(["gtk-update-icon-cache", "-qf", "/usr/share/icons/hicolor"])
# The welcome window opens at the start (see start-glass) and from the Applications menu.
open("/usr/share/applications/org.spark.Welcome.desktop", "w").write("[Desktop Entry]\nType=Application\nName=Welcome\nComment=What is installed here\nExec=/usr/bin/python3.12 /usr/local/lib/welcome.py\nIcon=org.spark.Welcome\nCategories=Utility;\n")

# VS Code in the same colors.
BACK, SIDE, LIFT, LINE, ACCENT = "#1c1c28", "#181823", "#2a2a3c", "#2f2f42", "#7d5fe6"
colors = {"focusBorder": ACCENT, "button.background": ACCENT, "button.foreground": "#ffffff", "badge.background": ACCENT, "badge.foreground": "#ffffff", "progressBar.background": ACCENT,
    "textLink.foreground": "#b69cff", "editorCursor.foreground": "#b69cff", "activityBar.activeBorder": "#b69cff", "activityBarBadge.background": ACCENT, "tab.activeBorderTop": "#b69cff", "panelTitle.activeBorder": "#b69cff",
    "list.activeSelectionBackground": "#3b3360", "list.inactiveSelectionBackground": LIFT, "list.hoverBackground": LIFT, "editor.selectionBackground": "#4a3f7a", "editor.lineHighlightBackground": "#22222f"}
colors |= dict.fromkeys("editor.background editorGutter.background tab.activeBackground panel.background terminal.background breadcrumb.background welcomePage.background".split(), BACK)
colors |= dict.fromkeys("titleBar.activeBackground titleBar.inactiveBackground activityBar.background sideBar.background sideBarSectionHeader.background statusBar.background statusBar.noFolderBackground editorGroupHeader.tabsBackground tab.inactiveBackground".split(), SIDE)
colors |= dict.fromkeys("input.background dropdown.background menu.background quickInput.background editorWidget.background notifications.background commandCenter.background welcomePage.tileBackground".split(), LIFT)
colors |= dict.fromkeys("titleBar.border activityBar.border sideBar.border statusBar.border panel.border tab.border editorGroup.border editorGroupHeader.tabsBorder input.border dropdown.border widget.border".split(), LINE)
os.makedirs(C + "/Code/User", exist_ok=True)
json.dump({"workbench.colorTheme": "Default Dark Modern", "workbench.colorCustomizations": colors, "editor.fontFamily": "'JetBrains Mono', monospace"}, open(C + "/Code/User/settings.json", "w"), indent=2)

# The terminal prompt: folder, git branch, and an arrow that turns red after an error.
open("/home/guest/.bashrc", "a").write(r"""
. /usr/share/fzf/key-bindings.bash     # Ctrl+R searches your history, Ctrl+T finds a file
show_prompt() {
  arrow_color=$([ $? = 0 ] && echo 141 || echo 210)
  git_branch=$(git symbolic-ref --short HEAD 2>/dev/null || git rev-parse --short HEAD 2>/dev/null)
  python_env=${VIRTUAL_ENV##*/}; [ "$VIRTUAL_ENV" != /opt/venv ] || python_env=   # that one is always on
}
PROMPT_COMMAND=show_prompt
PS1='\n\[\e[1;38;5;111m\]\w\[\e[0m\]${git_branch:+  \[\e[38;5;183m\]on $git_branch\[\e[0m\]}${python_env:+  \[\e[38;5;115m\]$python_env\[\e[0m\]}\[\e]0;\w\a\]\n\[\e[1;38;5;${arrow_color}m\]❯\[\e[0m\] '
VIRTUAL_ENV_DISABLE_PROMPT=1
""")
