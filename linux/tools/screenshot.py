#!/usr/bin/env python3
"""Renders the main window to a PNG (for headless checks under Xvfb).

  GSK_RENDERER=cairo xvfb-run -a python3 tools/screenshot.py OUT.png [--tab database|history] [--demo] [--no-tool]
Uses a temporary data directory, so it never touches real history or settings.
"""
import argparse
import os
import sys
import tempfile
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
os.environ.setdefault("GSK_RENDERER", "cairo")

import gi  # noqa: E402
gi.require_version("Gtk", "4.0")
from gi.repository import GLib, Gtk  # noqa: E402

from csc import history as history_mod, ui  # noqa: E402
from csc.config import Config  # noqa: E402
from csc.models import Brand, Method, Report  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument("out")
ap.add_argument("--tab", default="inspect")
ap.add_argument("--report", action="store_true", help="show a fabricated report")
ap.add_argument("--no-tool", action="store_true", help="pretend exiftool is not installed")
ap.add_argument("--demo", action="store_true")
args = ap.parse_args()

tmp = tempfile.mkdtemp(prefix="csc-shot-")
hist = history_mod.History(os.path.join(tmp, "history.json"))
now = time.time()
for i, count in enumerate((24100, 25200, 26374)):          # fabricated sample data
    hist.record(Report("Canon EOS 5D Mark IV", Brand.CANON, "SN-DEMO-0001", count, 150000, Method.FILE,
                       timestamp=now - (3 - i) * 86400 * 30, source_file=f"IMG_{i + 1:04d}.CR3"))
hist.record(Report("Nikon Z8", Brand.NIKON, "SN-DEMO-0002", 14820, 400000, Method.USB, timestamp=now - 3600))
hist.record(Report("Acme Imaginary X1", Brand.GENERIC, "SN-DEMO-0003", 5000, 0, Method.FILE, timestamp=now - 7200, source_file="sample.JPG"))


class ShotApp(ui.App):
    def do_activate(self):
        win = ui.MainWindow(self, history=hist, config=Config(os.path.join(tmp, "config.json")), demo=args.demo)
        self.window = win
        win.present()

        def prepare():
            if args.no_tool:
                win._set_exiftool(None)
            else:
                win._set_exiftool("/usr/bin/exiftool")
            if args.report:
                win.show_report(next(r for r in hist.items if r.serial == "SN-DEMO-0001"), record=False)
            win.tab = args.tab
            win.refresh()
            return False

        def capture():
            paintable = Gtk.WidgetPaintable.new(win)
            snap = Gtk.Snapshot()
            paintable.snapshot(snap, win.get_width(), win.get_height())
            node = snap.to_node()
            texture = win.get_native().get_renderer().render_texture(node, None)
            texture.save_to_png(args.out)
            print("saved", args.out, win.get_width(), "x", win.get_height())
            self.quit()
            return False

        GLib.timeout_add(1500, prepare)       # after the background exiftool probe has answered
        GLib.timeout_add(3000, capture)


sys.exit(ShotApp().run(None))
