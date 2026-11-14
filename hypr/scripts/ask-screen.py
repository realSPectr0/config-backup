#!/usr/bin/python3
"""
ask-screen: grab part of the screen, ask a local vision model about it,
and show the answer in a floating, always-on-top overlay.

Usage:
    ask-screen.py          # select a region with slurp
    ask-screen.py --full   # use the whole (focused) monitor

Env:
    ASKSCREEN_MODEL    ollama model      (default: qwen3.5:9b)
    ASKSCREEN_PROMPT   instruction       (default: solve what's on screen)
    ASKSCREEN_TIMEOUT  seconds           (default: 600)
    OLLAMA_HOST        server URL        (default: http://127.0.0.1:11434)
"""

import base64
import hashlib
import json
import os
import queue
import re
import shutil
import subprocess
import sys
import tempfile
import threading

import requests
import tkinter as tk
from tkinter import font as tkfont

from PIL import Image, ImageTk

MODEL = os.environ.get("ASKSCREEN_MODEL", "qwen3.5:4b")
OLLAMA_HOST = os.environ.get("OLLAMA_HOST", "http://127.0.0.1:11434").rstrip("/")
TIMEOUT = float(os.environ.get("ASKSCREEN_TIMEOUT", "600"))
FULL = "--full" in sys.argv[1:]


def _arg_value(flag):
    args = sys.argv[1:]
    if flag in args:
        i = args.index(flag)
        if i + 1 < len(args):
            return args[i + 1]
    return None


IMAGE = _arg_value("--image")
TEXT = _arg_value("--text")

PROMPT = os.environ.get(
    "ASKSCREEN_PROMPT",
    "Look at this screenshot. Find the problem or question in it and answer it. "
    "If it is code, give the corrected or completed code. If it is a math or "
    "science problem, show the final answer first. Double-check your arithmetic "
    "and logic before answering. Then add at most a few lines of explanation. "
    "Do not repeat the question, and do not show your working unless it helps. "
    "Write every mathematical expression in LaTeX: inline math as $...$ and "
    "display equations as $$...$$. Be concise and correct.",
)


# ---------------------------------------------------------------------- latex
CACHE_DIR = os.path.expanduser("~/.cache/ask-screen/math")
TECTONIC = shutil.which("tectonic") or os.path.expanduser("~/.local/bin/tectonic")
PDFTOCAIRO = shutil.which("pdftocairo") or "/usr/bin/pdftocairo"


def render_latex(latex, display=False):
    """Render a LaTeX snippet to a transparent PNG. Returns path or None."""
    latex = latex.strip()
    if not latex:
        return None

    key = hashlib.sha1(
        (("D" if display else "I") + "\0" + latex).encode()
    ).hexdigest()
    cached = os.path.join(CACHE_DIR, key + ".png")
    if os.path.exists(cached):
        return cached

    body = latex
    if display:
        candidates = ["\\[" + body + "\\]"]
        if "\\begin{" in body:
            candidates.append(body)
    else:
        candidates = ["$" + body + "$"]

    os.makedirs(CACHE_DIR, exist_ok=True)
    for math in candidates:
        doc = (
            "\\documentclass[11pt]{article}\n"
            "\\usepackage[margin=1pt,paperwidth=14in,paperheight=10in]{geometry}\n"
            "\\usepackage{amsmath,amssymb}\n"
            "\\pagestyle{empty}\n"
            "\\begin{document}\n" + math + "\n\\end{document}\n"
        )
        im = None
        with tempfile.TemporaryDirectory(prefix="askscreen-math-") as tmp:
            tex = os.path.join(tmp, "m.tex")
            with open(tex, "w", encoding="utf-8") as fh:
                fh.write(doc)
            try:
                built = subprocess.run(
                    [TECTONIC, "--outdir", tmp, tex],
                    capture_output=True, timeout=90,
                )
                pdf = os.path.join(tmp, "m.pdf")
                if built.returncode != 0 or not os.path.exists(pdf):
                    continue
                png = os.path.join(tmp, "m.png")
                conv = subprocess.run(
                    [PDFTOCAIRO, "-png", "-transp", "-r", "300",
                     "-singlefile", pdf, os.path.join(tmp, "m")],
                    capture_output=True, timeout=30,
                )
                if conv.returncode != 0 or not os.path.exists(png):
                    continue
                im = Image.open(png).convert("RGBA")
            except Exception:
                continue

        if im is None:
            continue
        bbox = im.getbbox()
        if bbox:
            pad = 4
            bbox = (
                max(0, bbox[0] - pad), max(0, bbox[1] - pad),
                min(im.width, bbox[2] + pad), min(im.height, bbox[3] + pad),
            )
            im = im.crop(bbox)
        im.save(cached)
        return cached
    return None


# ---------------------------------------------------------------- screenshot
def take_screenshot():
    """Return PNG bytes, or None if the user cancelled the region select."""
    if FULL:
        sel = None
    else:
        sel = subprocess.run(["slurp"], capture_output=True, text=True)
        if sel.returncode != 0 or not sel.stdout.strip():
            return None

    cmd = ["grim", "-"] if sel is None else ["grim", "-g", sel.stdout.strip(), "-"]
    shot = subprocess.run(cmd, capture_output=True)
    if shot.returncode != 0:
        raise RuntimeError(shot.stderr.decode(errors="replace").strip() or "grim failed")
    return shot.stdout


# -------------------------------------------------------------------- ollama
def strip_thinking(text):
    # Remove common reasoning-model scratchpads.
    text = re.sub(r"<think\b[^>]*>.*?<｜end▁of▁thinking｜>", "", text, flags=re.S)
    text = re.sub(r"<think\b[^>]*>.*$", "", text, flags=re.S)
    text = re.sub(r"</?think\b[^>]*>", "", text)
    return text.strip()


def ask_model(png_bytes):
    payload = {
        "model": MODEL,
        "prompt": PROMPT,
        "images": [base64.b64encode(png_bytes).decode()],
        "stream": False,
        "think": False,
        "options": {"temperature": 0.2, "num_ctx": 8192, "num_predict": 1024},
    }
    resp = requests.post(
        f"{OLLAMA_HOST}/api/generate", json=payload, timeout=(10, TIMEOUT)
    )
    resp.raise_for_status()
    text = strip_thinking(resp.json().get("response", ""))
    return text or "(the model returned an empty answer)"


# ------------------------------------------------------------------- overlay
class Overlay:
    BG = "#0f1115"
    PANEL = "#171c26"
    FG = "#e6e9ef"
    DIM = "#8b93a1"
    ACCENT = "#7aa2f7"
    CODE_BG = "#1c2434"
    ERR = "#f7768e"

    def __init__(self, root, png_bytes, answer=None):
        self.root = root
        self.queue = queue.Queue()
        self.dots = 0
        self.waiting = True
        self._drag_offset = None
        self._raw = ""
        self._images = []
        self._math_cache = {}

        root.title("Screen Answer")
        root.configure(bg=self.BG)
        root.overrideredirect(True)
        try:
            root.attributes("-topmost", True)
        except tk.TclError:
            pass

        self._place_on_focused_monitor()
        self._build()

        if answer is not None:
            self.waiting = False
            self._render_answer(answer)
        else:
            self._start_loading_animation()
            threading.Thread(
                target=self._worker, args=(png_bytes,), daemon=True
            ).start()
            root.after(80, self._poll)

    # -- layout ------------------------------------------------------------
    def _monitor_rect(self):
        try:
            out = subprocess.run(
                ["hyprctl", "monitors", "-j"], capture_output=True, text=True, timeout=2
            )
            mons = json.loads(out.stdout)
            m = next((x for x in mons if x.get("focused")), mons[0])
            scale = m.get("scale") or 1
            return (
                m["x"],
                m["y"],
                int(m["width"] / scale),
                int(m["height"] / scale),
            )
        except Exception:
            return 0, 0, self.root.winfo_screenwidth(), self.root.winfo_screenheight()

    def _place_on_focused_monitor(self):
        mx, my, mw, mh = self._monitor_rect()
        self.w = min(780, mw - 60)
        self.h = min(540, mh - 100)
        x = mx + (mw - self.w) // 2
        y = my + (mh - self.h) // 2
        self.root.geometry(f"{self.w}x{self.h}+{x}+{y}")

    def _build(self):
        header = tk.Frame(self.root, bg=self.PANEL, height=44)
        header.pack(fill="x")
        header.pack_propagate(False)

        title = tk.Label(
            header, text="●  Screen Answer", bg=self.PANEL, fg=self.ACCENT,
            font=("Sans", 11, "bold"), padx=16,
        )
        title.pack(side="left")

        close = tk.Label(
            header, text="✕", bg=self.PANEL, fg=self.DIM,
            font=("Sans", 13), padx=14, cursor="hand2",
        )
        close.pack(side="right")
        close.bind("<Button-1>", lambda e: self.close())

        copy = tk.Label(
            header, text="Copy", bg=self.PANEL, fg=self.DIM,
            font=("Sans", 10), padx=12, cursor="hand2",
        )
        copy.pack(side="right")
        copy.bind("<Button-1>", self.copy_all)

        body = tk.Frame(self.root, bg=self.BG)
        body.pack(fill="both", expand=True)

        scroll = tk.Scrollbar(body, bg=self.PANEL, troughcolor=self.BG,
                              activebackground=self.DIM, relief="flat", bd=0)
        scroll.pack(side="right", fill="y")

        self.text = tk.Text(
            body, wrap="word", bg=self.BG, fg=self.FG, relief="flat", bd=0,
            font=("Sans", 12), padx=18, pady=14, spacing1=2, spacing3=4,
            selectbackground="#2a3550", selectforeground=self.FG,
            yscrollcommand=scroll.set, cursor="arrow", highlightthickness=0,
        )
        self.text.pack(side="left", fill="both", expand=True)
        scroll.config(command=self.text.yview)
        self.text.tag_configure(
            "code", font=("Monospace", 11), background=self.CODE_BG,
            lmargin1=14, lmargin2=14, rmargin=14, spacing1=4, spacing3=4,
        )
        self.text.tag_configure("error", foreground=self.ERR)
        self.text.tag_configure("bold", font=("Sans", 12, "bold"))
        self.text.configure(state="disabled")

        footer = tk.Frame(self.root, bg=self.PANEL, height=30)
        footer.pack(fill="x")
        footer.pack_propagate(False)
        self.hint = tk.Label(
            footer, text="Esc close   ·   Ctrl+C copy   ·   drag header to move",
            bg=self.PANEL, fg=self.DIM, font=("Sans", 9), padx=16,
        )
        self.hint.pack(side="left")

        # dragging (no window manager decorations)
        header.bind("<Button-1>", self._drag_start)
        header.bind("<B1-Motion>", self._drag_move)
        title.bind("<Button-1>", self._drag_start)
        title.bind("<B1-Motion>", self._drag_move)

        self.root.bind("<Escape>", lambda e: self.close())
        self.root.bind("<Control-c>", self.copy_all)
        self.root.bind("<Control-q>", lambda e: self.close())
        self.root.update_idletasks()
        try:
            self.root.focus_force()
        except tk.TclError:
            pass
        # XWayland/Hyprland may ignore the X focus request; ask Hyprland directly
        # once the window is mapped so Esc works immediately (but does NOT stick).
        self.root.after(250, self._focus_self)

    def _focus_self(self):
        try:
            subprocess.run(
                ["hyprctl", "dispatch", "focuswindow", "class:Askscreen"],
                capture_output=True, timeout=2,
            )
        except Exception:
            pass

    # -- draggable ---------------------------------------------------------
    def _drag_start(self, event):
        self._drag_offset = (
            event.x_root - self.root.winfo_x(),
            event.y_root - self.root.winfo_y(),
        )

    def _drag_move(self, event):
        if self._drag_offset is None:
            return
        dx, dy = self._drag_offset
        self.root.geometry(f"+{event.x_root - dx}+{event.y_root - dy}")

    # -- content -----------------------------------------------------------
    MATH_RE = re.compile(
        r"\$\$(.+?)\$\$"      # $$...$$
        r"|\\\[(.+?)\\\]"      # \[...\]
        r"|\\\((.+?)\\\)"      # \(...\)
        r"|\$(.+?)\$",         # $...$
        re.S,
    )

    def _set_text(self, value, tag=None):
        self._raw = value
        self.text.configure(state="normal")
        self.text.delete("1.0", "end")
        self.text.insert("1.0", value, tag or ())
        self.text.configure(state="disabled")
        self.text.yview_moveto(0)

    @staticmethod
    def _looks_like_math(snippet):
        # avoid treating prices such as $80 or $12.50 as formulas
        return bool(re.search(r"[\\^_{}=<>+\-*/]|[A-Za-z]", snippet))

    def _math_photo(self, latex, display):
        key = (latex, display)
        if key in self._math_cache:
            return self._math_cache[key]

        path = render_latex(latex, display)
        photo = None
        if path:
            try:
                im = Image.open(path).convert("RGBA")
                # TeX glyphs are black; repaint them in the panel foreground.
                alpha = im.getchannel("A")
                fg = tuple(int(self.FG[i:i + 2], 16) for i in (1, 3, 5)) + (255,)
                im = Image.new("RGBA", im.size, fg)
                im.putalpha(alpha)
                dpi = self.root.winfo_fpixels("1i") or 96
                scale = dpi / 300.0
                if display:
                    max_w = max(180, self.text.winfo_width() - 70)
                    if im.width * scale > max_w:
                        scale = max_w / im.width
                size = (max(1, int(im.width * scale)), max(1, int(im.height * scale)))
                im = im.resize(size, Image.LANCZOS)
                photo = ImageTk.PhotoImage(im)
                self._images.append(photo)
            except Exception:
                photo = None
        self._math_cache[key] = photo
        return photo

    def _insert_math(self, latex, display):
        photo = self._math_photo(latex, display)
        if photo is None:  # TeX failed - keep the source visible
            self.text.insert("end", latex if display else f"${latex}$")
            return
        if display:
            self.text.insert("end", "\n")
            try:
                space = max(1, tkfont.Font(font=self.text.cget("font")).measure(" "))
                avail = max(0, self.text.winfo_width() - photo.width() - 40)
                self.text.insert("end", " " * max(0, (avail // space) // 2))
            except Exception:
                pass
            self.text.image_create("end", image=photo, align="center", padx=4, pady=6)
            self.text.insert("end", "\n")
        else:
            self.text.image_create("end", image=photo, align="baseline", padx=2)

    def _insert_plain(self, text):
        pos = 0
        for m in re.finditer(r"\*\*(.+?)\*\*", text, flags=re.S):
            if m.start() > pos:
                self.text.insert("end", text[pos:m.start()])
            self.text.insert("end", m.group(1), "bold")
            pos = m.end()
        if pos < len(text):
            self.text.insert("end", text[pos:])

    def _insert_rich(self, text):
        pos = 0
        for m in self.MATH_RE.finditer(text):
            self._insert_plain(text[pos:m.start()])
            display = m.group(1) is not None or m.group(2) is not None
            latex = next(g for g in m.groups() if g is not None)
            if display or self._looks_like_math(latex):
                self._insert_math(latex, display)
            else:
                self.text.insert("end", m.group(0))
            pos = m.end()
        if pos < len(text):
            self._insert_plain(text[pos:])

    def _render_answer(self, value):
        self._raw = value
        self.text.configure(state="normal")
        self.text.delete("1.0", "end")
        parts = re.split(r"```[^\n]*\n?", value)
        for i, part in enumerate(parts):
            if not part:
                continue
            if i % 2 == 1:  # inside a code fence
                self.text.insert("end", part.strip("\n") + "\n", "code")
            else:
                self._insert_rich(part)
        self.text.configure(state="disabled")
        self.text.yview_moveto(0)

    def _start_loading_animation(self):
        self._set_text("Reading the screen")

        def tick():
            if not self.waiting:
                return
            self.dots = (self.dots + 1) % 4
            self._set_text("Reading the screen" + "." * self.dots)
            self.root.after(400, tick)

        self.root.after(400, tick)

    def _worker(self, png_bytes):
        try:
            self.queue.put(("ok", ask_model(png_bytes)))
        except Exception as exc:  # noqa: BLE001 - surface anything to the user
            self.queue.put(("err", str(exc)))

    def _poll(self):
        try:
            kind, value = self.queue.get_nowait()
        except queue.Empty:
            self.root.after(80, self._poll)
            return
        self.waiting = False
        if kind == "ok":
            self._render_answer(value)
        else:
            self._set_text(f"Could not get an answer:\n\n{value}\n\n"
                           f"Is ollama running and is '{MODEL}' pulled?", "error")
        self._poll_idle_done = True

    # -- actions -----------------------------------------------------------
    def copy_all(self, event=None):
        data = self._raw or self.text.get("1.0", "end-1c")
        try:
            subprocess.run(["wl-copy"], input=data.encode(), check=False, timeout=3)
            self.hint.config(text="Copied to clipboard")
            self.root.after(1200, lambda: self.hint.config(
                text="Esc close   ·   Ctrl+C copy   ·   drag header to move"))
        except Exception:
            pass
        return "break"

    def close(self):
        self.waiting = False
        self.root.destroy()


def close_other_instances():
    """Close any answer panel left open by a previous run."""
    try:
        out = subprocess.run(
            ["hyprctl", "clients", "-j"], capture_output=True, text=True, timeout=2
        )
        for client in json.loads(out.stdout):
            if (client.get("class") or "").lower() != "askscreen":
                continue
            pid = client.get("pid")
            if pid and pid != os.getpid():
                try:
                    os.kill(pid, 15)
                except OSError:
                    pass
    except Exception:
        pass


def main():
    close_other_instances()
    if TEXT is not None:
        root = tk.Tk(className="askscreen")
        Overlay(root, b"", answer=TEXT)
        root.mainloop()
        return
    if IMAGE:
        try:
            with open(IMAGE, "rb") as fh:
                png = fh.read()
        except OSError as exc:
            subprocess.run(["notify-send", "ask-screen", str(exc)], check=False)
            return
    else:
        try:
            png = take_screenshot()
        except Exception as exc:  # noqa: BLE001
            subprocess.run(["notify-send", "ask-screen", str(exc)], check=False)
            return
        if png is None:  # region select cancelled
            return

    root = tk.Tk(className="askscreen")
    Overlay(root, png)
    root.mainloop()


if __name__ == "__main__":
    main()
