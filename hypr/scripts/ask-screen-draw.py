#!/usr/bin/python3
"""
ask-screen-draw: like ask-screen, but instead of opening a window it draws a
transparent, click-through HUD directly on the compositor with wlr-layer-shell.

Usage:
    ask-screen-draw.py          # select a region with slurp
    ask-screen-draw.py --full   # whole focused monitor

It highlights the captured area, renders the answer (LaTeX included) in a
borderless card next to it, and hides itself after a while.
"""

import os
import sys

# gtk4-layer-shell must be loaded before libwayland, otherwise the layer
# surface silently fails. Re-exec ourselves with LD_PRELOAD to guarantee it.
_LAYER_LIB = "/usr/lib/libgtk4-layer-shell.so"
if __name__ == "__main__" and os.path.exists(_LAYER_LIB) \
        and "libgtk4-layer-shell.so" not in os.environ.get("LD_PRELOAD", ""):
    _env = dict(os.environ)
    _env["LD_PRELOAD"] = (_env.get("LD_PRELOAD", "") + " " + _LAYER_LIB).strip()
    _env["ASKSCREEN_PRELOADED"] = "1"
    os.execve(sys.executable, [sys.executable] + sys.argv, _env)

# The preload is only for this process; don't leak it into grim / TeX children.
if os.environ.get("ASKSCREEN_PRELOADED"):
    os.environ.pop("LD_PRELOAD", None)

import importlib.util
import json
import re
import subprocess
import threading
import time

import cairo
import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("Gtk4LayerShell", "1.0")
from gi.repository import Gdk, Gio, GLib, Gtk, Gtk4LayerShell as LayerShell, Pango

from PIL import Image

# Reuse the model + LaTeX renderer from the popup version.
_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "askscreen", os.path.join(_HERE, "ask-screen.py")
)
askscreen = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(askscreen)

FG = (0xE6, 0xE9, 0xEF, 0xFF)
ACCENT = (0.478, 0.635, 0.969)
DISMISS_SECONDS = int(os.environ.get("ASKSCREEN_DRAW_SECONDS", "30"))
MAX_LOAD_SECONDS = 180
RUNTIME = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
PIDFILE = os.path.join(RUNTIME, "askscreen-draw.pid")


# ------------------------------------------------------------------ helpers
def hypr_monitors():
    try:
        out = subprocess.run(
            ["hyprctl", "monitors", "-j"], capture_output=True, text=True, timeout=2
        )
        return json.loads(out.stdout)
    except Exception:
        return []


def logical_rect(m):
    scale = m.get("scale") or 1
    return (m["x"], m["y"], int(m["width"] / scale), int(m["height"] / scale))


def focused_monitor():
    mons = hypr_monitors()
    if not mons:
        return None
    return next((m for m in mons if m.get("focused")), mons[0])


def monitor_at(x, y):
    for m in hypr_monitors():
        mx, my, mw, mh = logical_rect(m)
        if mx <= x < mx + mw and my <= y < my + mh:
            return m
    return focused_monitor()


def capture(full):
    """Return (png_bytes, (x, y, w, h)) or None if cancelled."""
    if full:
        m = focused_monitor()
        if not m:
            return None
        rect = logical_rect(m)
        geom = f"{rect[0]},{rect[1]} {rect[2]}x{rect[3]}"
        shot = subprocess.run(["grim", "-g", geom, "-"], capture_output=True)
        if shot.returncode != 0:
            raise RuntimeError(shot.stderr.decode(errors="replace"))
        return shot.stdout, rect

    sel = subprocess.run(["slurp"], capture_output=True, text=True)
    if sel.returncode != 0 or not sel.stdout.strip():
        return None
    geom = sel.stdout.strip()
    m = re.match(r"(-?\d+),(-?\d+)\s+(\d+)x(\d+)", geom)
    if not m:
        return None
    rect = tuple(int(v) for v in m.groups())
    shot = subprocess.run(["grim", "-g", geom, "-"], capture_output=True)
    if shot.returncode != 0:
        raise RuntimeError(shot.stderr.decode(errors="replace"))
    return shot.stdout, rect


def claim_session():
    """Kill a previous draw HUD / popup and record our pid."""
    try:
        if os.path.exists(PIDFILE):
            old = int(open(PIDFILE).read().strip())
            if old != os.getpid():
                os.kill(old, 15)
    except Exception:
        pass
    try:
        open(PIDFILE, "w").write(str(os.getpid()))
    except Exception:
        pass
    # also close any Tk popup left open
    try:
        out = subprocess.run(
            ["hyprctl", "clients", "-j"], capture_output=True, text=True, timeout=2
        )
        for c in json.loads(out.stdout):
            if (c.get("class") or "").lower() == "askscreen" and c.get("pid") != os.getpid():
                try:
                    os.kill(c["pid"], 15)
                except Exception:
                    pass
    except Exception:
        pass


def release_session():
    try:
        if int(open(PIDFILE).read().strip()) == os.getpid():
            os.unlink(PIDFILE)
    except Exception:
        pass


def math_picture(path, display, max_w):
    im = Image.open(path).convert("RGBA")
    alpha = im.getchannel("A")
    im = Image.new("RGBA", im.size, FG)
    im.putalpha(alpha)

    scale = 0.38 if display else 0.34
    if im.width * scale > max_w:
        scale = max_w / im.width
    w = max(1, int(im.width * scale))
    h = max(1, int(im.height * scale))
    im = im.resize((w, h), Image.LANCZOS)

    data = im.tobytes()
    texture = Gdk.MemoryTexture.new(
        w, h, Gdk.MemoryFormat.R8G8B8A8, GLib.Bytes.new(data), w * 4
    )
    pic = Gtk.Picture.new_for_paintable(texture)
    pic.set_size_request(w, h)
    pic.set_can_shrink(False)
    return pic


MATH_RE = askscreen.Overlay.MATH_RE


def looks_like_math(snippet):
    return bool(re.search(r"[\\^_{}=<>+\-*/]|[A-Za-z]", snippet))


class DrawHud:
    def __init__(self, app, png, rect, mon, answer=None):
        self.app = app
        self.png = png
        self.rect = rect
        self.mon = mon
        self.dismiss_timer = None
        self.closed = False

        mx, my, mw, mh = logical_rect(mon)
        self.mon_origin = (mx, my)
        self.mon_size = (mw, mh)
        self.local_rect = (rect[0] - mx, rect[1] - my, rect[2], rect[3])

        self.card_w = min(620, mw - 80)
        self.max_h = min(560, mh - 110)
        self.card_x, self.card_y = self._card_position()
        if os.environ.get("ASKSCREEN_DEBUG"):
            print("monitor", mon.get("name"), "rect", rect, "local", self.local_rect,
                  "card", (self.card_x, self.card_y, self.card_w, self.max_h),
                  flush=True)

        self.win = Gtk.Window(application=app)
        self.win.set_decorated(False)
        LayerShell.init_for_window(self.win)
        LayerShell.set_namespace(self.win, "askscreen-draw")
        LayerShell.set_layer(self.win, LayerShell.Layer.OVERLAY)
        LayerShell.set_monitor(self.win, self._gdk_monitor())
        for edge in (LayerShell.Edge.TOP, LayerShell.Edge.LEFT,
                     LayerShell.Edge.BOTTOM, LayerShell.Edge.RIGHT):
            LayerShell.set_anchor(self.win, edge, True)
        LayerShell.set_exclusive_zone(self.win, -1)
        LayerShell.set_keyboard_mode(self.win, LayerShell.KeyboardMode.ON_DEMAND)

        self._install_css()
        self._build()

        key = Gtk.EventControllerKey()
        key.connect("key-pressed", self._on_key)
        self.win.add_controller(key)

        self.win.present()
        GLib.timeout_add(60, self._update_input_region)
        GLib.timeout_add_seconds(MAX_LOAD_SECONDS, self._safety_close)

        if answer is not None:
            GLib.idle_add(self._show_answer, answer)
        else:
            threading.Thread(target=self._worker, daemon=True).start()

    # -- geometry ----------------------------------------------------------
    def _gdk_monitor(self):
        disp = Gdk.Display.get_default()
        mx, my, mw, mh = logical_rect(self.mon)
        cx, cy = mx + mw // 2, my + mh // 2
        mons = disp.get_monitors()
        for i in range(mons.get_n_items()):
            mon = mons.get_item(i)
            g = mon.get_geometry()
            if g.x <= cx < g.x + g.width and g.y <= cy < g.y + g.height:
                return mon
        return mons.get_item(0)

    def _card_position(self):
        mx, my, mw, mh = logical_rect(self.mon)
        lx, ly, lw, lh = self.local_rect
        cw, ch = self.card_w, self.max_h

        if lw >= mw - 80:  # captured the whole monitor
            return (mw - cw) // 2, max(40, (mh - ch) // 2)

        if lx + lw + 24 + cw <= mw - 20:
            x = lx + lw + 24
        elif lx - cw - 24 >= 20:
            x = lx - cw - 24
        else:
            x = max(20, min(lx, mw - cw - 20))
        y = max(20, min(ly, mh - ch - 20))
        return x, y

    # -- ui ----------------------------------------------------------------
    def _install_css(self):
        css = b"""
        window { background: transparent; }
        .card {
            background: rgba(15, 17, 21, 0.95);
            border: 1px solid rgba(122, 162, 247, 0.5);
            border-radius: 14px;
            padding: 14px;
        }
        textview { background: transparent; color: #e6e9ef; font-size: 12pt; }
        textview text { background: transparent; color: #e6e9ef; }
        textview selection { background: #2a3550; color: #ffffff; }
        scrolledwindow { background: transparent; border: none; }
        scrollbar { background: transparent; }
        scrollbar slider {
            background: rgba(139, 147, 161, 0.55);
            border-radius: 4px; min-width: 6px; min-height: 20px;
        }
        """
        provider = Gtk.CssProvider()
        provider.load_from_data(css)
        Gtk.StyleContext.add_provider_for_display(
            Gdk.Display.get_default(), provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

    def _build(self):
        self.area = Gtk.DrawingArea()
        self.area.set_draw_func(self._draw_highlight, self.local_rect)
        self.area.set_hexpand(True)
        self.area.set_vexpand(True)

        self.fixed = Gtk.Fixed()
        self.fixed.set_hexpand(True)
        self.fixed.set_vexpand(True)
        self.fixed.set_halign(Gtk.Align.FILL)
        self.fixed.set_valign(Gtk.Align.FILL)

        self.card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.card.add_css_class("card")
        self.card.set_size_request(self.card_w, -1)

        self.sw = Gtk.ScrolledWindow()
        self.sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.sw.set_propagate_natural_height(True)
        self.sw.set_max_content_height(self.max_h)
        self.sw.set_min_content_height(60)
        self.sw.set_has_frame(False)
        self.sw.set_child(self._make_textview())
        self.card.append(self.sw)

        self.fixed.put(self.card, self.card_x, self.card_y)

        overlay = Gtk.Overlay()
        overlay.set_child(self.area)
        overlay.add_overlay(self.fixed)
        self.win.set_child(overlay)

    def _make_textview(self):
        self.tv = Gtk.TextView()
        self.tv.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self.tv.set_editable(False)
        self.tv.set_cursor_visible(False)
        self.tv.set_left_margin(18)
        self.tv.set_right_margin(18)
        self.tv.set_top_margin(6)
        self.tv.set_bottom_margin(6)
        buf = self.tv.get_buffer()
        buf.create_tag("code", family="monospace", background="#1c2434",
                       pixels_below_lines=2, pixels_above_lines=2)
        buf.create_tag("bold", weight=Pango.Weight.BOLD)
        buf.create_tag("dim", foreground="#8b93a1")
        buf.set_text("Reading the screen…", )
        # apply dim to the loading text
        buf.apply_tag_by_name("dim", buf.get_start_iter(), buf.get_end_iter())
        return self.tv

    # -- drawing -----------------------------------------------------------
    def _draw_highlight(self, area, cr, w, h, rect):
        x, y, rw, rh = rect
        if rw <= 0 or rh <= 0:
            return
        mw, mh = self.mon_size
        if rw >= mw - 2 and rh >= mh - 2:
            return  # whole-monitor capture: a border around everything is noise
        # translucent wash + border with corner ticks
        cr.set_source_rgba(*ACCENT, 0.14)
        cr.rectangle(x, y, rw, rh)
        cr.fill()
        cr.set_source_rgba(*ACCENT, 1.0)
        cr.set_line_width(3.0)
        cr.rectangle(x + 1.5, y + 1.5, max(0, rw - 3), max(0, rh - 3))
        cr.stroke()

        tick = min(22, rw / 3, rh / 3)
        cr.set_line_width(5.0)
        for sx, sy, dx, dy in (
            (x, y, 1, 1), (x + rw, y, -1, 1),
            (x, y + rh, 1, -1), (x + rw, y + rh, -1, -1),
        ):
            cr.move_to(sx + dx * tick, sy)
            cr.line_to(sx, sy)
            cr.line_to(sx, sy + dy * tick)
            cr.stroke()

    # -- answer rendering --------------------------------------------------
    def _worker(self):
        try:
            text = askscreen.ask_model(self.png)
        except Exception as exc:  # noqa: BLE001
            text = f"Could not get an answer:\n\n{exc}"
        GLib.idle_add(self._show_answer, text)

    def _show_answer(self, text):
        if self.closed:
            return False
        buf = self.tv.get_buffer()
        buf.set_text("")
        self._insert_rich(buf, text, self.card_w - 40)
        if os.environ.get("ASKSCREEN_DEBUG"):
            print("answer rendered, chars", len(text), flush=True)
        GLib.timeout_add(120, self._fit_height)
        if self.dismiss_timer is None:
            self.dismiss_timer = GLib.timeout_add_seconds(
                DISMISS_SECONDS, self._auto_close
            )
        GLib.timeout_add(180, self._update_input_region)
        return False

    def _fit_height(self):
        if self.closed:
            return False
        try:
            _, natural = self.tv.get_preferred_size()
            needed = min(max(80, natural.height + 20), self.max_h)
            self.sw.set_min_content_height(needed)
        except Exception:
            pass
        GLib.timeout_add(90, self._update_input_region)
        return False

    def _insert_rich(self, buf, text, max_w):
        parts = re.split(r"```[^\n]*\n?", text)
        for i, part in enumerate(parts):
            if not part:
                continue
            if i % 2 == 1:
                self._insert_text(buf, part.strip("\n") + "\n", "code")
            else:
                self._insert_segment(buf, part, max_w)

    def _insert_segment(self, buf, text, max_w):
        pos = 0
        for m in MATH_RE.finditer(text):
            self._insert_plain(buf, text[pos:m.start()])
            display = m.group(1) is not None or m.group(2) is not None
            latex = next(g for g in m.groups() if g is not None)
            if display or looks_like_math(latex):
                self._insert_math(buf, latex, display, max_w)
            else:
                self._insert_text(buf, m.group(0))
            pos = m.end()
        if pos < len(text):
            self._insert_plain(buf, text[pos:])

    def _insert_text(self, buf, text, tag=None):
        end = buf.get_end_iter()
        if tag:
            buf.insert_with_tags_by_name(end, text, tag)
        else:
            buf.insert(end, text)

    def _insert_plain(self, buf, text):
        pos = 0
        for m in re.finditer(r"\*\*(.+?)\*\*", text, flags=re.S):
            if m.start() > pos:
                self._insert_text(buf, text[pos:m.start()])
            self._insert_text(buf, m.group(1), "bold")
            pos = m.end()
        if pos < len(text):
            self._insert_text(buf, text[pos:])

    def _insert_math(self, buf, latex, display, max_w):
        path = askscreen.render_latex(latex, display)
        if not path:
            self._insert_text(buf, latex if display else f"${latex}$")
            return
        if display:
            self._insert_text(buf, "\n")
        end = buf.get_end_iter()
        anchor = buf.create_child_anchor(end)
        pic = math_picture(path, display, max_w)
        self.tv.add_child_at_anchor(pic, anchor)
        if display:
            self._insert_text(buf, "\n")

    # -- lifecycle ---------------------------------------------------------
    def _update_input_region(self):
        if self.closed:
            return False
        surface = self.win.get_surface()
        if surface is None:
            return True
        w = self.card.get_width()
        h = self.card.get_height()
        if w <= 1 or h <= 1:
            return True
        x, y = self.card_x, self.card_y
        surface.set_input_region(cairo.Region(cairo.RectangleInt(x, y, w, h)))
        return False

    def _on_key(self, controller, keyval, keycode, state):
        if keyval == Gdk.KEY_Escape:
            self.app.quit()
            return True
        return False

    def _auto_close(self):
        self.app.quit()
        return False

    def _safety_close(self):
        self.app.quit()
        return False


def main():
    args = sys.argv[1:]
    full = "--full" in args

    def arg_value(flag):
        if flag in args:
            i = args.index(flag)
            if i + 1 < len(args):
                return args[i + 1]
        return None

    image_path = arg_value("--image")
    text_override = arg_value("--text")

    claim_session()

    if image_path:
        try:
            with open(image_path, "rb") as fh:
                png = fh.read()
        except OSError as exc:
            subprocess.run(["notify-send", "ask-screen", str(exc)], check=False)
            release_session()
            return
        mon = focused_monitor()
        if mon is None:
            release_session()
            return
        rect = logical_rect(mon)
        # show a plausible selection box in the middle for visual testing
        mx, my, mw, mh = rect
        rect = (mx + mw // 6, my + mh // 4, mw // 3, mh // 3)
    elif text_override is not None:
        png = b""
        mon = focused_monitor()
        if mon is None:
            release_session()
            return
        rect = logical_rect(mon)
    else:
        try:
            result = capture(full)
        except Exception as exc:  # noqa: BLE001
            subprocess.run(["notify-send", "ask-screen", str(exc)], check=False)
            release_session()
            return
        if result is None:
            release_session()
            return
        png, rect = result
        mon = monitor_at(rect[0] + rect[2] // 2, rect[1] + rect[3] // 2)

    if mon is None:
        release_session()
        return

    app = Gtk.Application(
        application_id=f"dev.askscreen.draw.p{os.getpid()}",
        flags=Gio.ApplicationFlags.NON_UNIQUE,
    )

    def activate(application):
        DrawHud(application, png, rect, mon, answer=text_override)

    app.connect("activate", activate)
    app.connect("shutdown", lambda a: release_session())
    app.run([sys.argv[0]])


if __name__ == "__main__":
    main()
