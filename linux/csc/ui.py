"""GTK4 interface. Layout and wording follow the macOS edition."""
from __future__ import annotations

import os
import threading
import time
from datetime import datetime
from typing import Callable, List, Optional

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
from gi.repository import Gdk, GdkPixbuf, GObject, Gio, GLib, Gtk  # noqa: E402

from . import APP_ID, __version__, database, exiftool, history as history_mod, update, usb  # noqa: E402
from .config import Config  # noqa: E402
from .models import Brand, Method, Report, clean_text, detect_brand  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, "assets")

TEXT, DIM, ACCENT = "#1c1f29", "#6b7080", "#e5432c"
GOOD, WARN, BAD = "#1fa463", "#e88a0d", "#d93a2f"
BRAND_FILL = {"nikon": "#000000", "sony": "#000000", "fujifilm": "#fb0020"}      # canon/pentax/ricoh carry their own colours
LOGO_BRANDS = {Brand.CANON: "canon", Brand.NIKON: "nikon", Brand.SONY: "sony", Brand.FUJIFILM: "fujifilm",
               Brand.PENTAX: "pentax", Brand.RICOH: "ricoh"}

_cache: dict = {}


# ----------------------------------------------------------------------------- rendering helpers
def _texture(svg: str, width: int, height: int) -> Gdk.Texture:
    stream = Gio.MemoryInputStream.new_from_bytes(GLib.Bytes.new(svg.encode("utf-8")))
    pixbuf = GdkPixbuf.Pixbuf.new_from_stream_at_scale(stream, width * 2, height * 2, True, None)
    return Gdk.Texture.new_for_pixbuf(pixbuf)


class SizedPaintable(GObject.Object, Gdk.Paintable):
    """Draws a high-resolution texture but reports the logical size, so layouts get the size we asked for."""

    def __init__(self, texture: Gdk.Texture, width: int, height: int):
        super().__init__()
        self._texture, self._w, self._h = texture, width, height

    def do_snapshot(self, snapshot, width, height):
        self._texture.snapshot(snapshot, width, height)

    def do_get_intrinsic_width(self):
        return self._w

    def do_get_intrinsic_height(self):
        return self._h

    def do_get_intrinsic_aspect_ratio(self):
        return 0.0  # fixed size only: a ratio would let a taller row stretch the requested width

    def do_get_flags(self):
        return Gdk.PaintableFlags.SIZE | Gdk.PaintableFlags.CONTENTS


def _picture(svg: str, width: int, height: int) -> Gtk.Picture:
    pic = Gtk.Picture.new_for_paintable(SizedPaintable(_texture(svg, width, height), width, height))
    pic.set_can_shrink(False)
    # FILL: the size is taken from the paintable as-is (already at the right aspect ratio), so the
    # row height cannot stretch the logo's requested width.
    pic.set_content_fit(Gtk.ContentFit.FILL)
    pic.set_halign(Gtk.Align.START)
    pic.set_valign(Gtk.Align.CENTER)
    return pic


def icon(name: str, size: int = 16, color: str = DIM) -> Gtk.Picture:
    key = ("icon", name, size, color)
    if key not in _cache:
        with open(os.path.join(ASSETS, "icons", name + ".svg"), encoding="utf-8") as f:
            _cache[key] = f.read().replace("currentColor", color)
    return _picture(_cache[key], size, size)


def brand_mark(brand: Brand, height: int = 18, max_width: int = 96) -> Gtk.Widget:
    name = LOGO_BRANDS.get(brand)
    if name is None:
        return icon("camera", height + 2)
    with open(os.path.join(ASSETS, "brands", name + ".svg"), encoding="utf-8") as f:
        svg = f.read()
    if name in BRAND_FILL:
        svg = svg.replace("<path ", f'<path fill="{BRAND_FILL[name]}" ')
    # Width follows the logo's own aspect ratio.
    import re
    vb = re.search(r'viewBox="([^"]+)"', svg)
    w, h = [float(v) for v in vb.group(1).split()[2:4]] if vb else (3.0, 1.0)
    width = max(int(height * w / h), 1)
    if width > max_width:                          # keep the aspect ratio, shrink to fit
        height = max(int(height * max_width / width), 1)
        width = max_width
    pic = _picture(svg, width, height)
    if brand == Brand.NIKON:                       # Nikon's usual look: black on yellow
        badge = Gtk.Box()
        badge.add_css_class("nikon-badge")
        badge.set_halign(Gtk.Align.START)
        badge.append(pic)
        return badge
    return pic


def lbl(text: str, *css: str, wrap: bool = False, xalign: float = 0.0, selectable: bool = False) -> Gtk.Label:
    label = Gtk.Label(label=text, xalign=xalign)
    for c in css:
        label.add_css_class(c)
    label.set_wrap(wrap)
    label.set_selectable(selectable)
    return label


def box(vertical: bool = True, spacing: int = 0, *css: str) -> Gtk.Box:
    b = Gtk.Box(orientation=Gtk.Orientation.VERTICAL if vertical else Gtk.Orientation.HORIZONTAL, spacing=spacing)
    for c in css:
        b.add_css_class(c)
    return b


def button(text: str = "", *css: str, icon_name: Optional[str] = None, on_click: Optional[Callable] = None,
           tooltip: str = "") -> Gtk.Button:
    b = Gtk.Button()
    if icon_name and not text:
        b.set_valign(Gtk.Align.CENTER)
        b.set_halign(Gtk.Align.CENTER)
    if icon_name and text:
        row = box(False, 6)
        row.append(icon(icon_name, 14, TEXT))
        row.append(Gtk.Label(label=text))
        b.set_child(row)
    elif icon_name:
        b.set_child(icon(icon_name, 14, DIM))
    else:
        b.set_label(text)
    for c in css:
        b.add_css_class(c)
    if on_click:
        b.connect("clicked", lambda *_: on_click())
    if tooltip:
        b.set_tooltip_text(tooltip)
    return b


def wear_color(fraction: float) -> str:
    return GOOD if fraction < 0.35 else (WARN if fraction < 0.70 else BAD)


def gauge_svg(fraction: float, color: str) -> str:
    f = max(0.012, min(fraction, 1.0))
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
            '<circle cx="50" cy="50" r="42" fill="none" stroke="#000" stroke-opacity="0.07" stroke-width="10"/>'
            f'<circle cx="50" cy="50" r="42" fill="none" stroke="{color}" stroke-width="10" stroke-linecap="round" '
            f'stroke-dasharray="{f * 263.9:.1f} 263.9" transform="rotate(-90 50 50)"/></svg>')


def spark_svg(values: List[float], color: str, width: int = 600, height: int = 64) -> str:
    lo, hi = min(values), max(max(values), min(values) + 1)
    pts = []
    for i, v in enumerate(values):
        x = width * i / (len(values) - 1) if len(values) > 1 else width / 2
        y = height - 6 - (height - 12) * (v - lo) / (hi - lo)
        pts.append((x, y))
    line = " ".join(f"{x:.1f},{y:.1f}" for x, y in pts)
    area = f"{pts[0][0]:.1f},{height} {line} {pts[-1][0]:.1f},{height}"
    dots = "".join(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="3.5" fill="{color}"/>' for x, y in pts)
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" preserveAspectRatio="none">'
            f'<polygon points="{area}" fill="{color}" fill-opacity="0.15"/>'
            f'<polyline points="{line}" fill="none" stroke="{color}" stroke-width="2.5" stroke-linejoin="round"/>{dots}</svg>')


def fmt(n: int) -> str:
    return f"{n:,}"


def strip_brand(name: str, brand: Brand) -> str:
    if brand not in LOGO_BRANDS:
        return name
    prefix = brand.value + " "
    return name[len(prefix):] if name.lower().startswith(prefix.lower()) else name


def error_text(err: "exiftool.ParseError", file_name: str) -> str:
    if err.kind == "unsupported_format":
        return f"「{file_name}」的格式（.{err.detail}）不支援。支援 CR3、CR2、NEF、ARW、RAF、DNG、JPG。"
    if err.kind == "exiftool_missing":
        return "尚未安裝 exiftool，請先依畫面上的說明安裝後再讀取照片。"
    if err.kind == "no_shutter_count":
        return f"「{file_name}」讀不到快門次數：{err.detail} 的檔案可能沒有記錄快門次數，部分機型只能用 USB 直連讀取。"
    if err.kind == "timed_out":
        return f"讀取「{file_name}」逾時，請稍後再試。"
    return f"「{file_name}」讀取失敗：{err.detail}"


# ----------------------------------------------------------------------------- window
class MainWindow(Gtk.ApplicationWindow):
    TABS = [("inspect", "快門檢測", "aperture"), ("database", "型號壽命庫", "camera"), ("history", "檢測紀錄", "history")]

    def __init__(self, app: Gtk.Application, history: Optional[history_mod.History] = None,
                 config: Optional[Config] = None, demo: bool = False):
        super().__init__(application=app, title="Camera Shutter Count")
        self.set_default_size(860, 860)
        self.history = history or history_mod.History()
        self.config = config or Config()
        self.demo = demo or os.environ.get("CSC_DEMO") == "1"

        self.tab = "inspect"
        self.report: Optional[Report] = None
        self.exiftool_path: Optional[str] = None
        self.exiftool_checked = False
        self.connected_camera: Optional[str] = None
        self._analysis_number = 0
        self.error: Optional[str] = None
        self.update_info: Optional[update.UpdateInfo] = None
        self.show_log = False
        self.logs: List[str] = []
        self.db_brand: Optional[Brand] = None
        self.hist_source = "all"
        self.confirm_clear = False
        self.copied = ""
        self._usb_busy = False

        self._build()
        self._warn_unsaved()                      # a damaged history may not have been saved again
        self.refresh()
        self._detect_exiftool()
        self.connect("notify::is-active", lambda *_: self.is_active() and self._detect_exiftool())
        if self.config.get("check_updates"):
            self._check_update(manual=False)
        if usb.available():
            GLib.timeout_add_seconds(4, self._poll_usb)
        self.log("相機通訊中樞已就緒。" + ("" if usb.available() else "（未安裝 python3-gphoto2，USB 直連停用）"))

    # ---- structure
    def _build(self) -> None:
        header = Gtk.HeaderBar()
        title = box(False, 10)
        app_icon = Gtk.Picture.new_for_filename(os.path.join(ASSETS, "app-icon.png"))
        app_icon.set_size_request(34, 34)
        app_icon.set_can_shrink(True)
        app_icon.add_css_class("app-icon")
        title.append(app_icon)
        names = box(True, 0)
        names.append(lbl("Camera Shutter Count", "bold"))
        names.append(lbl("專業相機快門檢測與壽命分析", "dim", "small"))
        title.append(names)
        header.pack_start(title)
        header.set_title_widget(Gtk.Label(label=""))
        self.status = lbl("未連線", "dim")
        header.pack_end(self.status)
        self.set_titlebar(header)

        root = box(True, 0, "csc-root")
        self.set_child(root)

        bar = box(False, 8)
        bar.set_margin_start(18); bar.set_margin_end(18); bar.set_margin_top(6); bar.set_margin_bottom(10)
        tabs = box(False, 2, "tabs")
        self.tab_buttons = {}
        for key, text, icon_name in self.TABS:
            b = button(text, icon_name=icon_name, on_click=lambda k=key: self.switch_tab(k))
            self.tab_buttons[key] = b
            tabs.append(b)
        bar.append(tabs)
        spacer = Gtk.Box(); spacer.set_hexpand(True); bar.append(spacer)
        self.pick_button = button("選取照片", icon_name="image", on_click=self.open_dialog)
        bar.append(self.pick_button)
        root.append(bar)

        self.error_revealer = Gtk.Revealer()
        err = box(False, 10, "error-banner")
        self.error_label = lbl("", wrap=True)
        self.error_label.set_hexpand(True)
        err.append(self.error_label)
        err.append(button("關閉", on_click=lambda: self.set_error(None)))
        self.error_revealer.set_child(err)
        root.append(self.error_revealer)

        self.stack = Gtk.Stack()
        self.stack.set_vexpand(True)
        self.inspect_box = box(True, 14)
        self.db_list = box(True, 8)
        self.hist_list = box(True, 8)
        self.stack.add_named(self._scroll(self.inspect_box), "inspect")
        self.stack.add_named(self._database_page(), "database")
        self.stack.add_named(self._history_page(), "history")
        root.append(self.stack)

        footer = box(False, 10, "footer")
        self.log_button = button("通訊日誌", "ghost", icon_name="terminal", on_click=self.toggle_log)
        footer.append(self.log_button)
        footer.append(lbl(f"版本 {__version__}", "dim", "small"))
        footer.append(button("檢查更新", "ghost", on_click=lambda: self._check_update(manual=True)))
        self.update_button = button("", "primary", on_click=self.open_update)
        self.update_button.set_visible(False)
        footer.append(self.update_button)
        spacer2 = Gtk.Box(); spacer2.set_hexpand(True); footer.append(spacer2)
        self.cert_button = button("匯出證明", on_click=self.export_certificate)
        self.copy_button = button("複製報告", on_click=self.copy_report)
        self.reread_button = button("重新讀取", "primary", on_click=self.reread)
        for b in (self.cert_button, self.copy_button, self.reread_button):
            footer.append(b)
        root.append(footer)

        drop = Gtk.DropTarget.new(Gio.File, Gdk.DragAction.COPY)
        drop.connect("drop", self._on_drop)
        root.add_controller(drop)

    @staticmethod
    def _scroll(child: Gtk.Widget) -> Gtk.ScrolledWindow:
        sw = Gtk.ScrolledWindow()
        sw.set_vexpand(True)
        sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        child.set_margin_start(18); child.set_margin_end(18); child.set_margin_bottom(18); child.set_margin_top(4)
        sw.set_child(child)
        return sw

    def _segmented(self, items, current, on_pick) -> Gtk.Box:
        seg = box(False, 2, "seg")
        seg.set_halign(Gtk.Align.CENTER)
        for key, text in items:
            b = button(text, on_click=lambda k=key: on_pick(k))
            if key == current:
                b.add_css_class("active")
            seg.append(b)
        return seg

    def _database_page(self) -> Gtk.Widget:
        page = box(True, 10)
        page.set_margin_start(18); page.set_margin_end(18)
        self.db_search = Gtk.Entry(placeholder_text="搜尋相機型號，如 5D4、Z8、A7、R5、X-T5")
        self.db_search.add_css_class("search")
        self.db_search.connect("changed", lambda *_: self.render_database())
        page.append(self.db_search)
        self.db_seg_holder = box(True, 0)
        page.append(self.db_seg_holder)
        sw = Gtk.ScrolledWindow(); sw.set_vexpand(True); sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sw.set_child(self.db_list)
        page.append(sw)
        return page

    def _history_page(self) -> Gtk.Widget:
        page = box(True, 10)
        page.set_margin_start(18); page.set_margin_end(18)
        self.hist_head = box(False, 8)
        page.append(self.hist_head)
        self.hist_search = Gtk.Entry(placeholder_text="搜尋型號、序號或檔名")
        self.hist_search.add_css_class("search")
        self.hist_search.connect("changed", lambda *_: self.render_history())
        page.append(self.hist_search)
        self.hist_seg_holder = box(True, 0)
        page.append(self.hist_seg_holder)
        sw = Gtk.ScrolledWindow(); sw.set_vexpand(True); sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sw.set_child(self.hist_list)
        page.append(sw)
        return page

    # ---- state
    def refresh(self) -> None:
        for key, b in self.tab_buttons.items():
            (b.add_css_class if key == self.tab else b.remove_css_class)("active")
        self.stack.set_visible_child_name(self.tab)
        has_tool = self.exiftool_path is not None
        self.pick_button.set_sensitive(has_tool)
        self.pick_button.set_tooltip_text("手動選擇 RAW 或 JPEG 照片進行快門檢測" if has_tool else "請先安裝 exiftool")
        self.cert_button.set_visible(self.report is not None)
        self.copy_button.set_visible(self.report is not None)
        self.reread_button.set_sensitive(self.connected_camera is not None)
        self.status.set_label("已連線" if self.connected_camera else "未連線")
        self.status.remove_css_class("good-text") if not self.connected_camera else self.status.add_css_class("good-text")
        self.log_button.set_child(self._log_button_content())
        if self.update_info:
            self.update_button.set_label(f"有新版本 {self.update_info.version}，前往下載")
            self.update_button.set_visible(True)
        self.render_inspect()
        self.render_database()
        self.render_history()

    def _log_button_content(self) -> Gtk.Widget:
        row = box(False, 6)
        row.append(icon("terminal", 14))
        row.append(lbl("隱藏通訊日誌" if self.show_log else "通訊日誌", "dim"))
        return row

    def switch_tab(self, key: str) -> None:
        self.tab = key
        self.refresh()

    def set_error(self, message: Optional[str]) -> None:
        self.error = message
        self.error_label.set_label(message or "")
        self.error_revealer.set_reveal_child(bool(message))

    def log(self, message: str) -> None:
        self.logs.append(f"[{datetime.now().strftime('%H:%M:%S')}] {message}")
        del self.logs[:-200]

    def toggle_log(self) -> None:
        self.show_log = not self.show_log
        self.refresh()

    def show_report(self, report: Report, record: bool = True) -> None:
        self.report = report
        self.set_error(None)
        if record:
            self.history.record(report)
            self._warn_unsaved()
        self.tab = "inspect"
        self.refresh()

    # ---- inspect page
    def render_inspect(self) -> None:
        b = self.inspect_box
        while (child := b.get_first_child()) is not None:
            b.remove(child)
        if self.report:
            b.append(self._report_card(self.report))
            trend = self._trend_card(self.report)
            if trend:
                b.append(trend)
            b.append(self._compact_drop())
        else:
            b.append(self._banner())
            b.append(self._brand_row())
            b.append(self._steps_card())
            if self.demo:
                b.append(self._demo_row())
        if self.exiftool_checked and self.exiftool_path is None:
            b.append(self._setup_card())
        if not self.report:
            b.append(self._drop_zone())
        if self.show_log:
            b.append(self._log_card())

    def _banner(self) -> Gtk.Widget:
        c = box(False, 12, "card")
        text = box(True, 3)
        text.set_hexpand(True)
        text.append(lbl("等待連接相機" if not self.connected_camera else f"已連線：{self.connected_camera}", "bold"))
        extra = "" if usb.available() else "（USB 直連需要安裝 python3-gphoto2，目前未安裝）"
        text.append(lbl("用 USB 線連接相機並開機，會自動辨識並讀取快門次數。USB 直連為實驗性功能，僅部分機型可用。" + extra, "dim", "small", wrap=True))
        c.append(text)
        c.append(lbl("只讀取，不寫入相機", "good-text", "bold", "small"))
        return c

    def _brand_row(self) -> Gtk.Widget:
        wrap = box(True, 8)
        wrap.append(lbl("支援品牌與通訊協定", "section-title"))
        row = box(False, 8)
        row.set_homogeneous(True)
        for brand, protocols in ((Brand.CANON, "PTP / CR3"), (Brand.NIKON, "PTP / NEF"), (Brand.SONY, "ARW / EXIF"),
                                 (Brand.FUJIFILM, "RAF / EXIF"), (Brand.PENTAX, "DNG / PEF")):
            c = box(True, 6, "card")
            c.set_margin_top(0)
            c.append(brand_mark(brand, 18, 90))
            c.append(lbl(protocols, "dim", "small"))
            row.append(c)
        wrap.append(row)
        return wrap

    def _steps_card(self) -> Gtk.Widget:
        c = box(True, 12, "card")
        head = box(False, 10)
        head.append(icon("usb", 22, ACCENT))
        t = box(True, 2)
        t.append(lbl("相機連線指南", "bold"))
        t.append(lbl("請先退出原廠管理軟體（如 digiKam、Shotwell 等會占用 USB 的程式）", "dim", "small", wrap=True))
        head.append(t)
        c.append(head)
        row = box(False, 8)
        row.set_homogeneous(True)
        for n, title, sub in ((1, "關閉 Wi-Fi", "釋放相機 USB 埠"), (2, "連接傳輸線", "使用高速 USB 線"), (3, "開啟相機電源", "切換開關至 ON")):
            s = box(False, 8, "inset")
            num = lbl(str(n), "step-number"); num.set_xalign(0.5); num.set_yalign(0.5)
            s.append(num)
            tt = box(True, 1)
            tt.append(lbl(title, "bold", "small"))
            tt.append(lbl(sub, "dim", "small"))
            s.append(tt)
            row.append(s)
        c.append(row)
        return c

    def _demo_row(self) -> Gtk.Widget:
        wrap = box(True, 8)
        wrap.append(lbl("模擬測試（開發用，CSC_DEMO=1）", "section-title"))
        row = box(False, 8)
        row.set_homogeneous(True)
        samples = [("Canon 5D4", "Canon EOS 5D Mark IV", Brand.CANON, 26374), ("Nikon Z8", "Nikon Z8", Brand.NIKON, 14820),
                   ("Sony A7 IV", "Sony Alpha 7 IV", Brand.SONY, 38910), ("Fuji X-T5", "Fujifilm X-T5", Brand.FUJIFILM, 18450),
                   ("Pentax K-1", "Pentax K-1 Mark II", Brand.PENTAX, 42100)]
        for text, name, brand, count in samples:
            def go(name=name, brand=brand, count=count):
                info = database.lookup(name)
                self.connected_camera = name
                self.show_report(Report(name, brand, "SN-DEMO-0001", count, info.rated_life, Method.USB, source_file=None))
            row.append(button(text, on_click=go))
        wrap.append(row)
        return wrap

    def _setup_card(self) -> Gtk.Widget:
        c = box(True, 14, "card")
        head = box(False, 12)
        head.append(icon("download", 22, ACCENT))
        t = box(True, 4)
        t.append(lbl("讀取照片檔案前，請先安裝 exiftool", "bold"))
        t.append(lbl("exiftool 是免費的獨立工具，本程式用它讀取照片裡的快門資料。用 USB 直連相機則不需要。", "dim", "small", wrap=True))
        head.append(t)
        c.append(head)
        c.append(lbl("方法一：在終端機貼上執行", "dim", "small", "bold"))
        row = box(False, 8)
        cmd = lbl(exiftool.INSTALL_COMMAND, "inset", "mono", selectable=True)
        cmd.set_hexpand(True)
        row.append(cmd)
        row.append(button("已複製" if self.copied == "cmd" else "複製指令", on_click=self._copy_command))
        c.append(row)
        c.append(lbl("方法二：到官網下載", "dim", "small", "bold"))
        c.append(self._left(button("前往 exiftool.org 下載", "primary", on_click=lambda: self.open_url(exiftool.DOWNLOAD_PAGE))))
        foot = box(False, 8)
        note = lbl("安裝完成後回到這個視窗會自動偵測。", "dim", "small")
        note.set_hexpand(True)
        foot.append(note)
        foot.append(button("手動指定位置", "ghost", on_click=self.choose_exiftool))
        foot.append(button("重新偵測", on_click=self._detect_exiftool))
        c.append(foot)
        return c

    @staticmethod
    def _left(widget: Gtk.Widget) -> Gtk.Widget:
        widget.set_halign(Gtk.Align.START)
        return widget

    def _drop_zone(self) -> Gtk.Widget:
        z = box(True, 8, "dropzone")
        if self.exiftool_path is None:
            z.add_css_class("disabled")
        z.set_halign(Gtk.Align.FILL)
        icon_w = icon("download", 28)
        icon_w.set_halign(Gtk.Align.CENTER)
        z.append(icon_w)
        z.append(lbl("免傳輸線？直接拖曳照片至此快速檢測", "bold", xalign=0.5))
        z.append(lbl("支援相機拍攝之原始照片，即時解析快門次數中繼資料", "dim", "small", xalign=0.5))
        pills = box(False, 6)
        pills.set_halign(Gtk.Align.CENTER)
        for text in ("CR3 / CR2", "NEF", "ARW", "RAF", "DNG", "JPG"):
            pills.append(lbl(text, "pill"))
        z.append(pills)
        pick = button("選取檔案", on_click=self.open_dialog)
        pick.set_halign(Gtk.Align.CENTER)
        pick.set_sensitive(self.exiftool_path is not None)
        z.append(pick)
        return z

    def _compact_drop(self) -> Gtk.Widget:
        z = box(False, 10, "dropzone")
        z.set_margin_top(0)
        z.append(icon("download", 16))
        t = lbl("拖曳其他照片至此快速切換檢測", "dim", "small")
        t.set_hexpand(True)
        z.append(t)
        browse = button("瀏覽檔案", "ghost", on_click=self.open_dialog)
        browse.set_sensitive(self.exiftool_path is not None)
        z.append(browse)
        return z

    def _report_card(self, r: Report) -> Gtk.Widget:
        known = r.has_rated_life
        color = wear_color(r.life_fraction) if known else DIM
        c = box(True, 16, "card")
        head = box(False, 10)
        left = box(True, 6)
        left.set_hexpand(True)
        title = box(False, 10)
        title.append(brand_mark(r.brand, 20, 90))
        name_label = Gtk.Label(xalign=0.0)
        name_label.set_markup(f'<span size="x-large" weight="bold">{GLib.markup_escape_text(strip_brand(r.camera_name, r.brand))}</span>')
        title.append(name_label)
        health = lbl(r.health, "bold", "small")
        health.set_markup(f'<span foreground="{color}" weight="bold">{GLib.markup_escape_text(r.health)}</span>')
        title.append(health)
        left.append(title)
        serial = box(False, 8)
        serial.append(lbl(f"序號 {r.serial}", "dim", "mono", "small", selectable=True))
        serial.append(button("", "icon", icon_name="check" if self.copied == "serial" else "copy", on_click=lambda: self._copy_serial(r.serial), tooltip="複製機身序號"))
        left.append(serial)
        if r.source_file:
            left.append(lbl(f"來源檔案 {r.source_file}", "dim", "small"))
        head.append(left)
        head.append(lbl("檔案解析" if r.is_file_based else "USB 直讀（實驗性）", "dim", "small"))
        c.append(head)

        hero = box(False, 24)
        if known:
            gauge = box(False, 0)
            overlay = Gtk.Overlay()
            overlay.set_child(_picture(gauge_svg(r.life_fraction, color), 96, 96))
            mid = box(True, 0)
            mid.set_halign(Gtk.Align.CENTER); mid.set_valign(Gtk.Align.CENTER)
            mid.append(lbl(f"{round(r.life_fraction * 100)}%", "bold", xalign=0.5))
            mid.append(lbl("已耗損", "dim", "small", xalign=0.5))
            overlay.add_overlay(mid)
            gauge.append(overlay)
            hero.append(gauge)
        numbers = box(True, 4)
        numbers.append(lbl("累計快門擊發次數", "dim"))
        numbers.append(lbl(fmt(r.shutter_count), "big-number"))
        hero.append(numbers)
        c.append(hero)

        if known:
            labels = box(False, 0)
            left_l = lbl(f"額定壽命（參考值）{fmt(r.rated_life)} 次", "dim", "small")
            left_l.set_hexpand(True)
            labels.append(left_l)
            right_l = lbl("", "small")
            right_l.set_markup(f'<span foreground="{color}" weight="bold">預估剩餘 {fmt(r.remaining)} 次</span>')
            labels.append(right_l)
            bar = Gtk.ProgressBar()
            bar.set_fraction(r.life_fraction)
            bar.add_css_class("bad" if r.life_fraction >= 0.7 else "warn" if r.life_fraction >= 0.35 else "good")
            c.append(box(True, 7))
            c.get_last_child().append(labels)
            c.get_last_child().append(bar)
        else:
            c.append(lbl("此機型尚未收錄額定壽命，無法計算耗損比例與預估剩餘。", "dim", wrap=True))

        tiles = box(False, 8)
        tiles.set_homogeneous(True)
        stamp = datetime.fromtimestamp(r.timestamp).strftime("%H:%M")
        for title, value in (("機械快門釋放", f"{fmt(r.shutter_count)} 次"), ("快門架構", "電子/機械"),
                             ("預估剩餘", f"{fmt(r.remaining)} 次" if known else "—"), ("檢測時間", stamp)):
            t = box(True, 3, "inset")
            t.append(lbl(title, "dim", "small", xalign=0.5))
            t.append(lbl(value, "bold", xalign=0.5))
            tiles.append(t)
        c.append(tiles)
        return c

    def _trend_card(self, r: Report) -> Optional[Gtk.Widget]:
        series = self.history.trend(r.serial)
        if len(series) < 2:
            return None
        c = box(True, 10, "card")
        head = box(False, 8)
        head.append(icon("trending-up", 16, ACCENT))
        t = lbl("同機身次數變化", "bold")
        t.set_hexpand(True)
        head.append(t)
        head.append(lbl(f"共 {len(series)} 次檢測", "dim", "small"))
        c.append(head)
        spark = _picture(spark_svg([float(s.shutter_count) for s in series], ACCENT), 600, 64)
        spark.set_hexpand(True)
        spark.set_content_fit(Gtk.ContentFit.FILL)
        spark.set_halign(Gtk.Align.FILL)
        c.append(spark)
        delta = series[-1].shutter_count - series[0].shutter_count
        foot = box(False, 0)
        a = lbl(datetime.fromtimestamp(series[0].timestamp).strftime("%Y-%m-%d"), "dim", "small"); a.set_hexpand(True)
        foot.append(a)
        foot.append(lbl(f"期間變化 {'+' if delta >= 0 else ''}{delta} 次", "small"))
        z = lbl(datetime.fromtimestamp(series[-1].timestamp).strftime("%Y-%m-%d"), "dim", "small", xalign=1.0); z.set_hexpand(True)
        foot.append(z)
        c.append(foot)
        return c

    def _log_card(self) -> Gtk.Widget:
        c = box(True, 8, "card")
        head = box(False, 8)
        t = lbl("底層通訊即時傳輸日誌", "bold", "small"); t.set_hexpand(True)
        head.append(t)
        head.append(button("清空", "ghost", on_click=self._clear_log))
        c.append(head)
        view = Gtk.TextView(editable=False, cursor_visible=False, wrap_mode=Gtk.WrapMode.WORD_CHAR)
        view.add_css_class("log")
        view.get_buffer().set_text("\n".join(self.logs))
        sw = Gtk.ScrolledWindow(); sw.set_min_content_height(100); sw.set_child(view)
        c.append(sw)
        return c

    def _clear_log(self) -> None:
        self.logs.clear()
        self.refresh()

    # ---- database page
    def render_database(self) -> None:
        holder = self.db_seg_holder
        while (child := holder.get_first_child()) is not None:
            holder.remove(child)
        items = [(None, "全部")] + [(b, b.value) for b in (Brand.CANON, Brand.NIKON, Brand.SONY, Brand.FUJIFILM, Brand.PENTAX, Brand.RICOH)]
        holder.append(self._segmented(items, self.db_brand, self._pick_db_brand))
        lst = self.db_list
        while (child := lst.get_first_child()) is not None:
            lst.remove(child)
        needle = self.db_search.get_text().strip().lower()
        shown = [m for m in database.all_models() if (self.db_brand is None or m.brand == self.db_brand) and (not needle or needle in m.name.lower())]
        for m in shown:
            row = box(False, 12, "card")
            mark = brand_mark(m.brand, 16, 56)
            slot = box(False, 0); slot.set_size_request(64, -1); slot.append(mark)
            row.append(slot)
            t = box(True, 3); t.set_hexpand(True)
            t.append(lbl(strip_brand(m.name, m.brand), "bold"))
            t.append(lbl(m.shutter_type, "dim", "small"))
            row.append(t)
            r = box(True, 2)
            r.append(lbl(f"{fmt(m.rated_life)} 次", "bold", xalign=1.0))
            r.append(lbl("額定壽命（參考值）", "dim", "small", xalign=1.0))
            row.append(r)
            lst.append(row)
        if not shown:
            lst.append(lbl("找不到符合的型號，試試縮短關鍵字或切換品牌。", "dim", xalign=0.5))

    def _pick_db_brand(self, brand: Optional[Brand]) -> None:
        self.db_brand = brand
        self.render_database()

    # ---- history page
    def render_history(self) -> None:
        head = self.hist_head
        while (child := head.get_first_child()) is not None:
            head.remove(child)
        count = lbl(f"共 {len(self.history.items)} 筆檢測紀錄", "dim", "bold")
        count.set_hexpand(True)
        head.append(count)
        if self.history.items:
            head.append(button("CSV", icon_name="upload", on_click=lambda: self.export_history(True)))
            head.append(button("JSON", icon_name="upload", on_click=lambda: self.export_history(False)))
            if self.confirm_clear:
                head.append(button("確定清除", "danger", on_click=self._do_clear))
                head.append(button("取消", "ghost", on_click=self._cancel_clear))
            else:
                head.append(button("清除", "danger", icon_name="trash-2", on_click=self._ask_clear))
        holder = self.hist_seg_holder
        while (child := holder.get_first_child()) is not None:
            holder.remove(child)
        holder.append(self._segmented([("all", "全部"), ("usb", "USB 直讀"), ("file", "檔案解析")], self.hist_source, self._pick_hist_source))
        holder.set_visible(bool(self.history.items))
        self.hist_search.set_visible(bool(self.history.items))

        lst = self.hist_list
        while (child := lst.get_first_child()) is not None:
            lst.remove(child)
        if not self.history.items:
            lst.append(lbl("目前尚無快門檢測紀錄。透過 USB 讀取或拖曳照片檢測後，紀錄會自動保存於此。", "dim", wrap=True, xalign=0.5))
            return
        needle = self.hist_search.get_text().strip().lower()
        shown = []
        for r in self.history.items:
            if self.hist_source == "usb" and r.is_file_based: continue
            if self.hist_source == "file" and not r.is_file_based: continue
            if needle and not any(needle in (v or "").lower() for v in (r.camera_name, r.serial, r.source_file)): continue
            shown.append(r)
        for r in shown:
            lst.append(self._history_row(r))
        if not shown:
            lst.append(lbl("沒有符合的紀錄，調整搜尋或來源篩選。", "dim", xalign=0.5))

    def _history_row(self, r: Report) -> Gtk.Widget:
        row = box(False, 12, "card")
        slot = box(False, 0); slot.set_size_request(64, -1); slot.append(brand_mark(r.brand, 16, 56))
        row.append(slot)
        t = box(True, 3); t.set_hexpand(True)
        top = box(False, 8)
        top.append(lbl(strip_brand(r.camera_name, r.brand), "bold"))
        top.append(lbl(r.health, "small", "dim"))
        t.append(top)
        when = datetime.fromtimestamp(r.timestamp).strftime("%Y-%m-%d %H:%M")
        t.append(lbl(f"序號 {r.serial} · {'檔案解析' if r.is_file_based else 'USB 直讀'} · {when}", "dim", "small"))
        if r.source_file:
            t.append(lbl(r.source_file, "dim", "small", "mono"))
        row.append(t)
        right = box(True, 2)
        right.append(lbl(f"{fmt(r.shutter_count)} 次", "bold", xalign=1.0))
        right.append(lbl(f"已耗損 {round(r.life_fraction * 100)}%" if r.has_rated_life else "額定壽命未收錄", "dim", "small", xalign=1.0))
        row.append(right)
        row.append(button("", "icon", icon_name="trash-2", on_click=lambda: self._delete(r.id), tooltip="刪除此筆紀錄"))
        row.append(button("", "icon", icon_name="chevron-right", on_click=lambda: self.show_report(r, record=False), tooltip="在快門檢測中檢視"))
        return row

    def _warn_unsaved(self) -> None:
        if not self.history.saved:
            self.set_error("檢測紀錄無法存檔，請確認磁碟空間與資料夾權限。關閉程式後這次的變更會消失。")

    def _pick_hist_source(self, key: str) -> None:
        self.hist_source = key
        self.render_history()

    def _delete(self, report_id: str) -> None:
        self.history.delete(report_id)
        self._warn_unsaved()
        self.render_history()

    def _ask_clear(self) -> None:
        self.confirm_clear = True
        self.render_history()

    def _cancel_clear(self) -> None:
        self.confirm_clear = False
        self.render_history()

    def _do_clear(self) -> None:
        self.history.clear()
        self._warn_unsaved()
        self.confirm_clear = False
        self.render_history()

    # ---- exiftool
    def _detect_exiftool(self) -> None:
        custom = self.config.get("exiftool_path") or None

        def work():
            found = exiftool.locate(custom)
            GLib.idle_add(self._set_exiftool, found)

        threading.Thread(target=work, daemon=True).start()

    def _set_exiftool(self, path: Optional[str]) -> bool:
        changed = (path != self.exiftool_path) or not self.exiftool_checked
        self.exiftool_path, self.exiftool_checked = path, True
        if changed:
            self.log(f"exiftool: {path or '未找到'}")
            self.refresh()
        return False

    def choose_exiftool(self) -> None:
        dialog = Gtk.FileDialog(title="請選擇 exiftool 執行檔")

        def done(d, result):
            try:
                f = d.open_finish(result)
            except GLib.Error:
                return
            path = f.get_path() or ""
            if os.path.basename(path) == "exiftool" and exiftool.verify_version(path):
                self.config.set("exiftool_path", path)
                self.set_error(None)
                self._detect_exiftool()
            else:
                self.set_error("選到的檔案不是可執行的 exiftool（檔名必須是 exiftool）。")

        dialog.open(self, None, done)

    # ---- file reading
    def open_dialog(self) -> None:
        if self.exiftool_path is None:
            return
        dialog = Gtk.FileDialog(title="選取照片")
        flt = Gtk.FileFilter(name="RAW / JPEG")
        for ext in sorted(exiftool.SUPPORTED_EXTENSIONS):
            flt.add_suffix(ext)
        store = Gio.ListStore.new(Gtk.FileFilter)
        store.append(flt)
        dialog.set_filters(store)

        def done(d, result):
            try:
                f = d.open_finish(result)
            except GLib.Error:
                return
            if f.get_path():
                self.analyze(f.get_path())

        dialog.open(self, None, done)

    def _on_drop(self, _target, value, _x, _y) -> bool:
        path = value.get_path() if isinstance(value, Gio.File) else None
        if path:
            self.analyze(path)
            return True
        return False

    def analyze(self, path: str) -> None:
        name = clean_text(os.path.basename(path), 255)   # GTK rejects names that are not UTF-8
        if self.exiftool_path is None:
            self.set_error("尚未安裝 exiftool，請先依畫面上的說明安裝後再讀取照片。")
            self.tab = "inspect"
            self.refresh()
            return
        tool = self.exiftool_path
        self._analysis_number += 1
        number = self._analysis_number

        def work():
            try:
                result = exiftool.read_file(path, tool)
            except Exception:                      # whatever happens, the user must see an answer
                result = exiftool.ParseError("tool_failed", "讀取時發生未預期的錯誤。")
            GLib.idle_add(self._analysis_done, result, name, number)

        self.log(f"讀取檔案：{name}")
        threading.Thread(target=work, daemon=True).start()

    def _analysis_done(self, result, name: str, number: int) -> bool:
        if number != self._analysis_number:        # a newer photo was chosen meanwhile
            if isinstance(result, Report):
                self.history.record(result)
                self._warn_unsaved()
            return False
        if isinstance(result, Report):
            self.show_report(result)
        else:
            self.set_error(error_text(result, name))
        return False

    # ---- USB (experimental)
    def _poll_usb(self) -> bool:
        if self._usb_busy:                         # a slow libgphoto2 call must not pile up threads
            return True
        self._usb_busy = True

        def work():
            try:
                cams = usb.detect_cameras()
            except Exception:
                cams = None
            GLib.idle_add(self._usb_detected, cams)

        threading.Thread(target=work, daemon=True).start()
        return True

    def _usb_detected(self, cams: Optional[List[str]]) -> bool:
        self._usb_busy = False
        camera = usb.next_camera(self.connected_camera, cams)
        if camera == self.connected_camera or (self.demo and not cams):   # demo cameras are never on the bus
            return False
        self.connected_camera = camera
        if camera:
            self.log(f"偵測到相機：{camera}")
            self.reread()
        else:
            self.log("相機已拔除。")
        self.refresh()
        return False

    def reread(self) -> None:
        name = self.connected_camera
        if not name:
            return

        def work():
            try:
                report = usb.read_counter(name)
            except Exception:
                report = None
            GLib.idle_add(self._usb_done, report, name)

        threading.Thread(target=work, daemon=True).start()

    def _usb_done(self, report: Optional[Report], name: str) -> bool:
        if report:
            self.show_report(report)
        else:
            self.set_error(f"{name} 沒有提供快門次數（USB 直連只支援部分機型），請改用拖曳照片檢測。")
            self.refresh()
        return False

    # ---- update / links
    def _check_update(self, manual: bool) -> None:
        def work():
            info = update.check_latest(__version__)
            GLib.idle_add(self._update_done, info, manual)

        threading.Thread(target=work, daemon=True).start()

    def _update_done(self, info: Optional[update.UpdateInfo], manual: bool) -> bool:
        self.update_info = info
        if info:
            self.refresh()
        elif manual:
            self.set_error("目前已是最新版本（或無法連線到 GitHub）。")
        return False

    def open_update(self) -> None:
        if self.update_info:
            self.open_url(self.update_info.url)

    def open_url(self, url: str) -> None:
        if url.startswith("https://"):
            Gtk.UriLauncher.new(url).launch(self, None, lambda *_: None)

    # ---- copy / export
    def _flash(self, key: str) -> None:
        self.copied = key
        self.refresh()
        GLib.timeout_add(1500, lambda: (setattr(self, "copied", ""), self.refresh(), False)[-1])

    def _copy_command(self) -> None:
        self.get_clipboard().set(exiftool.INSTALL_COMMAND)
        self._flash("cmd")

    def _copy_serial(self, serial: str) -> None:
        self.get_clipboard().set(serial)
        self._flash("serial")

    def _report_text(self, r: Report) -> str:
        life = f"{fmt(r.rated_life)} 次" if r.has_rated_life else "未收錄"
        wear = f"{r.life_fraction * 100:.1f}% ({r.health})" if r.has_rated_life else "無法計算"
        when = datetime.fromtimestamp(r.timestamp).strftime("%Y-%m-%d %H:%M:%S")
        safety = "檔案解析，未連接相機" if r.is_file_based else "僅送出讀取指令"
        return (f"【Camera Shutter Count 檢測證明】\n相機品牌: {r.brand.value}\n機身型號: {r.camera_name}\n機身序號: {r.serial}\n"
                f"快門次數: {fmt(r.shutter_count)} 次\n額定壽命（參考值）: {life}\n磨損比例: {wear}\n檢測途徑: {r.method.value}\n"
                f"檢測時間: {when}\n通訊安全: {safety}")

    def copy_report(self) -> None:
        if self.report:
            self.get_clipboard().set(self._report_text(self.report))

    def _save_text(self, title: str, suggested: str, content: str) -> None:
        dialog = Gtk.FileDialog(title=title, initial_name=suggested)

        def done(d, result):
            try:
                f = d.save_finish(result)
                path = f.get_path()
                if not path:
                    self.set_error("請選擇本機的資料夾儲存。")
                    return
                # Exports hold serial numbers and file names: owner-only unless the user changes it.
                fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
                with os.fdopen(fd, "w", encoding="utf-8") as out:
                    out.write(content)
            except GLib.Error:
                return
            except OSError as exc:
                self.set_error(f"儲存失敗：{exc.strerror or exc}")

        dialog.save(self, None, done)

    @staticmethod
    def _safe_part(text: str) -> str:
        return "".join(ch if ch.isalnum() or ch in "-_" else "_" for ch in text)[:60]

    def export_certificate(self) -> None:
        if self.report:
            r = self.report
            self._save_text("匯出檢測證明", f"ShutterReport_{self._safe_part(r.camera_name)}_{self._safe_part(r.serial)}.txt", self._report_text(r) + "\n")

    def export_history(self, as_csv: bool) -> None:
        if as_csv:
            self._save_text("匯出 CSV", "shutter_history.csv", "\ufeff" + history_mod.to_csv(self.history.items))   # Excel needs the BOM
        else:
            self._save_text("匯出 JSON", "shutter_history.json", history_mod.to_json(self.history.items))


class App(Gtk.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID, flags=Gio.ApplicationFlags.DEFAULT_FLAGS)
        self.window: Optional[MainWindow] = None

    def do_startup(self):
        Gtk.Application.do_startup(self)
        css = Gtk.CssProvider()
        css.load_from_path(os.path.join(HERE, "style.css"))
        Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        settings = Gtk.Settings.get_default()
        if settings:
            settings.set_property("gtk-application-prefer-dark-theme", False)

    def do_activate(self):
        if self.window is None:
            self.window = MainWindow(self)
        self.window.present()


def main() -> int:
    return App().run(None)
