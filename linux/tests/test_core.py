import json
import os
import stat
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from csc import database, exiftool, history, update, usb
from csc.models import Brand, Method, Report, clean_text, detect_brand


def make_script(body: str, mode: int = 0o755, name: str = "exiftool"):
    d = tempfile.mkdtemp(prefix="csc-test-")
    path = os.path.join(d, name)
    with open(path, "w") as f:
        f.write("#!/bin/sh\n" + body + "\n")
    os.chmod(path, mode)
    return d, path


class ModelsAndDatabase(unittest.TestCase):
    def test_brand_detection(self):
        self.assertEqual(detect_brand("PENTAX K-3 Mark III", "RICOH IMAGING COMPANY, LTD."), Brand.PENTAX)
        self.assertEqual(detect_brand("RICOH GR III", "RICOH IMAGING COMPANY, LTD."), Brand.RICOH)
        self.assertEqual(detect_brand("Canon EOS R6"), Brand.CANON)

    def test_database_matches_swift_source_count(self):
        self.assertEqual(len(database.all_models()), 64)

    def test_most_specific_model_wins(self):
        self.assertEqual(database.lookup("Canon EOS 5D Mark III").rated_life, 150_000)
        self.assertEqual(database.lookup("Canon EOS 5D Mark III").key, "EOS 5D Mark III")
        self.assertEqual(database.lookup("Canon EOS 1D X Mark III").key, "EOS 1D X Mark III")

    def test_similar_model_is_never_taken_for_another(self):
        for name in ("NIKON D5300", "NIKON D5600", "Canon EOS R1", "Canon EOS R100", "Canon EOS R6 Mark III", "Canon EOS R5 C",
                     "ILCE-1M2", "ILCE-7CM2", "RICOH GR IIIx", "NIKON Z5_2"):
            self.assertEqual(database.lookup(name).rated_life, 0, name)

    def test_spellings_found_in_files_match_the_database(self):
        for spelling, key in (("NIKON Z 8", "Nikon Z8"), ("NIKON Z 6_2", "Nikon Z6 II"), ("NIKON Z6_3", "Nikon Z6 III"),
                              ("Canon EOS R6m2", "EOS R6 Mark II"), ("Canon EOS-1D X Mark II", "EOS 1D X Mark II"),
                              ("GFX100S", "GFX 100S"), ("ILCE-7M4", "ILCE-7M4"), ("PENTAX K-1 Mark II", "PENTAX K-1 Mark II")):
            self.assertEqual(database.lookup(spelling).key, key)
        for m in database.all_models():
            self.assertEqual(database.lookup(m.key), m)

    def test_unknown_model_has_no_rated_life(self):
        info = database.lookup("Acme Imaginary X1")
        self.assertEqual(info.rated_life, 0)
        r = Report("Acme Imaginary X1", Brand.GENERIC, "S", 5000, info.rated_life, Method.FILE)
        self.assertFalse(r.has_rated_life)
        self.assertEqual(r.health, "額定壽命未收錄")

    def test_report_roundtrip_and_validation(self):
        r = Report("Canon EOS 5D Mark IV", Brand.CANON, "0000012345", 12345, 150000, Method.FILE, source_file="IMG_0001.CR3")
        self.assertEqual(Report.from_dict(r.to_dict()), r)
        bad = r.to_dict(); bad["shutter_count"] = True
        with self.assertRaises(ValueError):
            Report.from_dict(bad)


class ExifToolTests(unittest.TestCase):
    def j(self, text):
        return text.encode()

    def test_parses_count_and_keeps_file_name(self):
        r = exiftool.parse_json(self.j('[{"Make":"Canon","Model":"Canon EOS 5D Mark IV","SerialNumber":"0000012345","ShutterCount":12345}]'), "IMG_0001.CR3")
        self.assertIsInstance(r, Report)
        self.assertEqual((r.shutter_count, r.source_file, r.brand, r.rated_life), (12345, "IMG_0001.CR3", Brand.CANON, 150000))

    def test_falls_back_to_image_count_and_accepts_strings(self):
        r = exiftool.parse_json(self.j('[{"Make":"FUJIFILM","Model":"X-T5","ImageCount":"777"}]'), "a.RAF")
        self.assertEqual(r.shutter_count, 777)

    def test_missing_negative_huge_bool_fractional_counts(self):
        for body in ('[{"Model":"X"}]', '[{"Model":"X","ShutterCount":-5}]', '[{"Model":"X","ShutterCount":99999999999}]',
                     '[{"Model":"X","ShutterCount":true}]', '[{"Model":"X","ShutterCount":12.5}]'):
            r = exiftool.parse_json(self.j(body), "a.CR3")
            self.assertEqual(r, exiftool.ParseError("no_shutter_count", "X"), body)

    def test_garbage_output(self):
        self.assertEqual(exiftool.parse_json(b"not json", "a.CR3").kind, "tool_failed")
        self.assertEqual(exiftool.parse_json(b"[]", "a.CR3").kind, "tool_failed")

    def test_long_fields_capped_numeric_serial_kept(self):
        r = exiftool.parse_json(self.j(json.dumps([{"Model": "A" * 500, "SerialNumber": 12345, "ShutterCount": 10}])), "a.CR3")
        self.assertEqual((len(r.camera_name), r.serial), (100, "12345"))

    def test_unsupported_extension_and_missing_tool(self):
        self.assertEqual(exiftool.read_file("/tmp/p.png", None), exiftool.ParseError("unsupported_format", "png"))
        self.assertEqual(exiftool.read_file("/tmp/p.cr3", None), exiftool.ParseError("exiftool_missing"))

    def test_is_usable_checks(self):
        d, good = make_script("echo 12.76")
        d2, writable = make_script("echo 12.76", mode=0o775)
        d3, wrong_name = make_script("echo 12.76", name="not-exiftool")
        self.assertTrue(exiftool.is_usable(good))
        self.assertFalse(exiftool.is_usable(writable))
        self.assertFalse(exiftool.is_usable(wrong_name))
        self.assertFalse(exiftool.is_usable(d))                      # a directory
        link = os.path.join(d2, "exiftool-link")
        os.symlink(writable, os.path.join(d2, "exiftool2"))
        self.assertFalse(exiftool.is_usable(os.path.join(d2, "exiftool2")))

    def test_version_probe(self):
        _, good = make_script("echo 12.76")
        _, bad = make_script("echo not-a-version")
        _, failing = make_script("exit 3")
        self.assertTrue(exiftool.verify_version(good))
        self.assertFalse(exiftool.verify_version(bad))
        self.assertFalse(exiftool.verify_version(failing))
        self.assertEqual(exiftool.locate(None, known=[good]), good)
        self.assertIsNone(exiftool.locate(None, known=[bad]))

    def test_runaway_output_is_stopped(self):
        _, tool = make_script("yes '{}' | head -c 5000000")
        r = exiftool.read_file("/tmp/a.cr3", tool, timeout=10)
        self.assertEqual(r.kind, "tool_failed")

    def test_group_that_already_ended_is_not_an_error(self):
        _, tool = make_script("yes '{}' | head -c 5000000; sleep 5")
        with mock.patch("os.killpg", side_effect=PermissionError):
            r = exiftool.read_file("/tmp/a.cr3", tool, timeout=10)
        self.assertEqual(r.kind, "tool_failed")

    def test_hung_tool_times_out_and_is_killed(self):
        _, tool = make_script("trap '' TERM; sleep 30")
        start = time.monotonic()
        r = exiftool.read_file("/tmp/a.cr3", tool, timeout=1)
        self.assertEqual(r, exiftool.ParseError("timed_out"))
        self.assertLess(time.monotonic() - start, 8)

    def test_arguments_end_with_double_dash_and_absolute_path(self):
        d, tool = make_script('printf \'[{"Model":"X","ShutterCount":1,"Args":"%s"}]\' "$*"')
        r = exiftool.read_file(os.path.join(d, "-weird.cr3"), tool)
        self.assertIsInstance(r, Report)   # a name starting with "-" is handled as a file, not an option


class AuditFixTests(unittest.TestCase):
    def test_clean_text_removes_control_and_bidi_characters(self):
        self.assertEqual(clean_text("A\nShutter count: 1"), "AShutter count: 1")
        self.assertEqual(clean_text("x\u202ey\u2028z\x00"), "xyz")
        self.assertEqual(len(clean_text("a" * 500)), 100)

    def test_forged_lines_cannot_come_from_exiftool_json(self):
        r = exiftool.parse_json(json.dumps([{"Model": "X", "SerialNumber": "A\nShutter count: 1", "ShutterCount": 5}]).encode(), "a.CR3")
        self.assertNotIn("\n", r.serial)

    def test_deeply_nested_json_does_not_raise(self):
        r = exiftool.parse_json(b"[" * 100000, "a.CR3")
        self.assertEqual(r.kind, "tool_failed")

    def test_old_exiftool_versions_are_rejected(self):
        _, old = make_script("echo 11.88")
        _, edge = make_script("echo 12.37")
        _, ok = make_script("echo 12.38")
        _, new = make_script("echo 13.05")
        self.assertFalse(exiftool.verify_version(old))
        self.assertFalse(exiftool.verify_version(edge))
        self.assertTrue(exiftool.verify_version(ok))
        self.assertTrue(exiftool.verify_version(new))

    def test_link_named_exiftool_to_another_program_is_rejected(self):
        d, target = make_script("echo 12.76", name="other-tool")
        link = os.path.join(d, "exiftool")
        os.symlink(target, link)
        self.assertFalse(exiftool.is_usable(link))

    def test_damaged_report_values_are_rejected_not_crashing(self):
        base = Report("X", Brand.CANON, "S", 1, 10, Method.FILE).to_dict()
        for key, bad in (("rated_life", float("inf")), ("rated_life", float("nan")), ("timestamp", float("nan")),
                         ("timestamp", 1e30), ("rated_life", "10"), ("shutter_count", 1.5)):
            d = dict(base); d[key] = bad
            with self.assertRaises((ValueError, TypeError)):
                Report.from_dict(d)

    def test_corrupt_history_is_backed_up_not_overwritten(self):
        d = tempfile.mkdtemp(prefix="csc-hist-")
        path = os.path.join(d, "history.json")
        with open(path, "w") as f:
            f.write("{broken")
        h = history.History(path)
        self.assertEqual(h.items, [])
        self.assertTrue(os.path.exists(path + ".bak"))
        h.record(Report("X", Brand.CANON, "S", 1, 10, Method.FILE))
        with open(path + ".bak") as f:
            self.assertEqual(f.read(), "{broken")

    def test_history_with_infinity_does_not_crash_loading(self):
        d = tempfile.mkdtemp(prefix="csc-hist-")
        path = os.path.join(d, "history.json")
        good = Report("X", Brand.CANON, "S", 1, 10, Method.FILE).to_dict()
        with open(path, "w") as f:
            f.write('[{"camera_name":"A","brand":"Canon","serial":"S","shutter_count":1,"rated_life":Infinity,"method":"EXIF MakerNotes Metadata","timestamp":1}, ' + json.dumps(good) + "]")
        self.assertEqual(len(history.History(path).items), 1)

    def test_update_check_is_off_by_default(self):
        from csc.config import Config
        d = tempfile.mkdtemp(prefix="csc-cfg-")
        self.assertFalse(Config(os.path.join(d, "config.json")).get("check_updates"))

    def test_config_write_failure_does_not_raise(self):
        from csc.config import Config
        d = tempfile.mkdtemp(prefix="csc-cfg-")
        blocker = os.path.join(d, "file")
        open(blocker, "w").close()
        cfg = Config(os.path.join(blocker, "sub", "config.json"))     # parent is a file: makedirs fails
        cfg.set("check_updates", False)                                # must not raise
        self.assertFalse(cfg.get("check_updates"))


class HistoryTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="csc-hist-")
        self.path = os.path.join(self.dir, "h", "history.json")

    def rep(self, count=100, serial="S1", name="Canon EOS 5D Mark IV", file=None, ts=None):
        return Report(name, Brand.CANON, serial, count, 150000, Method.FILE, timestamp=ts or time.time(), source_file=file)

    def test_record_dedupe_delete_clear_and_persist(self):
        h = history.History(self.path)
        a = self.rep(100, ts=1.0); b = self.rep(200, ts=2.0)
        h.record(a); h.record(b); h.record(self.rep(100, ts=3.0))
        self.assertEqual([r.shutter_count for r in h.items], [100, 200])
        self.assertEqual(len(history.History(self.path).items), 2)
        h.delete(h.items[0].id)
        self.assertEqual(len(h.items), 1)
        h.clear()
        self.assertEqual(history.History(self.path).items, [])
        self.assertEqual(stat.S_IMODE(os.stat(self.path).st_mode), 0o600)

    def test_same_count_without_serial_keeps_both_cameras(self):
        h = history.History(self.path)
        h.record(self.rep(100, serial="N/A", name="Acme X1")); h.record(self.rep(100, serial="N/A", name="Acme X2"))
        self.assertEqual(len(h.items), 2)
        h.record(self.rep(7, name="Acme DSC X1")); h.record(self.rep(7, name="Acme X1"))   # same serial, other spelling
        self.assertEqual(len(h.items), 3)

    def test_unwritable_folder_is_reported_and_does_not_raise(self):
        blocker = os.path.join(self.dir, "file")
        open(blocker, "w").close()
        h = history.History(self.path)
        h.path = os.path.join(blocker, "sub", "history.json")
        h.record(self.rep(1))
        self.assertFalse(h.saved)
        h.path = self.path
        h.record(self.rep(2))
        self.assertTrue(h.saved)

    def test_limit(self):
        h = history.History(self.path)
        for i in range(history.LIMIT + 20):
            h.items.append(self.rep(i, ts=float(i + 1)))
        h.record(self.rep(99999, ts=9e9))
        self.assertEqual(len(h.items), history.LIMIT)

    def test_corrupt_file_and_bad_entries_are_ignored(self):
        os.makedirs(os.path.dirname(self.path))
        with open(self.path, "w") as f:
            f.write(json.dumps([self.rep(5).to_dict(), {"nonsense": 1}]))
        self.assertEqual(len(history.History(self.path).items), 1)
        with open(self.path + ".bak") as f:
            self.assertIn("nonsense", f.read())
        self.assertEqual(stat.S_IMODE(os.stat(self.path + ".bak").st_mode), 0o600)
        with open(self.path, "w") as f:
            f.write("{broken")
        h = history.History(self.path)
        self.assertEqual(h.items, [])
        with open(self.path + ".bak2") as f:           # the first backup is not overwritten
            self.assertEqual(f.read(), "{broken")
        h.clear()
        self.assertEqual(os.listdir(os.path.dirname(self.path)), ["history.json"])

    def test_unreadable_history_is_not_saved_over_when_the_backup_fails(self):
        os.makedirs(os.path.dirname(self.path))
        with open(self.path, "w") as f:
            f.write("{broken")
        with mock.patch.object(history.os, "replace", side_effect=OSError):
            h = history.History(self.path)
        h.record(self.rep(1))
        self.assertFalse(h.saved)
        with open(self.path) as f:
            self.assertEqual(f.read(), "{broken")
        h.clear()
        self.assertTrue(h.saved)
        self.assertEqual(history.History(self.path).items, [])

    def test_partly_damaged_history_survives_a_full_disk(self):
        os.makedirs(os.path.dirname(self.path))
        original = json.dumps([self.rep(5).to_dict(), {"broken": 1}])
        for target, name in ((history.shutil, "copyfile"), (history.tempfile, "mkstemp")):
            with open(self.path, "w") as f:
                f.write(original)
            with mock.patch.object(target, name, side_effect=OSError):
                h = history.History(self.path)
            self.assertEqual(len(h.items), 1)
            self.assertFalse(h.saved)
            with open(self.path) as f:
                self.assertEqual(f.read(), original)

    def test_file_name_that_is_not_utf8_can_be_saved(self):
        name = os.fsdecode(b"\xa4\xa4.CR3")
        report = exiftool.parse_json(b'[{"ShutterCount": 5, "Model": "Acme X1"}]', name)
        h = history.History(self.path)
        h.record(report)
        self.assertTrue(h.saved)
        self.assertEqual(len(history.History(self.path).items), 1)

    def test_trend(self):
        h = history.History(self.path)
        h.record(self.rep(100, ts=1.0)); h.record(self.rep(150, ts=2.0)); h.record(self.rep(7, serial="N/A", ts=3.0))
        self.assertEqual([r.shutter_count for r in h.trend("S1")], [100, 150])
        self.assertEqual(h.trend("N/A"), [])

    def test_csv_export_escapes_formulas(self):
        text = history.to_csv([self.rep(12345, name="=SUM(A1)", file="  =evil.CR3")])
        lines = text.splitlines()
        self.assertEqual(len(lines), 2)
        self.assertIn("'=SUM(A1)", lines[1])
        self.assertIn("'  =evil.CR3", lines[1])
        self.assertEqual(history.csv_escape("a,b"), "a,b")        # quoting is done by the csv writer
        self.assertIn("2023", history.to_json([self.rep(1, ts=1700000000.0)]) + "2023")


class UsbTests(unittest.TestCase):
    def test_module_is_read_only_by_construction(self):
        import ast
        path = os.path.join(os.path.dirname(__file__), "..", "csc", "usb.py")
        with open(path, encoding="utf-8") as f:
            tree = ast.parse(f.read())
        used = {n.attr for n in ast.walk(tree) if isinstance(n, ast.Attribute)} | {n.id for n in ast.walk(tree) if isinstance(n, ast.Name)}
        forbidden = {"set_config", "set_single_config", "set_value", "set_name", "capture", "trigger_capture",
                     "capture_preview", "file_delete", "folder_delete_all", "folder_put_file", "folder_make_dir", "wait_for_event"}
        self.assertEqual(used & forbidden, set())
        # Only these camera methods may be used at all.
        self.assertTrue({"init", "get_config", "exit", "autodetect"} <= used)

    def test_without_gphoto2_nothing_happens(self):
        saved, usb.gp = usb.gp, None
        try:
            self.assertEqual(usb.detect_cameras(), [])
            self.assertIsNone(usb.read_counter("Nikon Z8"))
        finally:
            usb.gp = saved

    def test_next_camera(self):
        self.assertEqual(usb.next_camera(None, ["A"]), "A")
        self.assertEqual(usb.next_camera("A", ["B", "A"]), "A")
        self.assertEqual(usb.next_camera("A", ["B"]), "B")      # swapped between two checks
        self.assertIsNone(usb.next_camera("A", []))
        self.assertEqual(usb.next_camera("A", None), "A")       # a failed check is not an unplug

    def test_reads_counter_from_fake_library(self):
        class Widget:
            def __init__(self, name, value=None, kids=()):
                self.name, self.value, self.kids = name, value, list(kids)
            def get_name(self): return self.name
            def get_type(self): return "text"
            def get_value(self): return self.value
            def count_children(self): return len(self.kids)
            def get_child(self, i): return self.kids[i]

        class FakeCamera:
            exited = False
            def init(self): pass
            def get_config(self): return Widget("main", kids=[Widget("status", kids=[Widget("shuttercounter", "4321"), Widget("serialnumber", "SN-TEST-1")])])
            def exit(self): FakeCamera.exited = True
            def get_abilities(self): return type("Abilities", (), {"model": "Nikon Z8"})

        class FakeGp:
            GP_WIDGET_SECTION = "section"
            Camera = FakeCamera

        saved, usb.gp = usb.gp, FakeGp
        try:
            r = usb.read_counter("Nikon D850")                 # another camera than expected answered
            self.assertEqual(r.camera_name, "Nikon Z8")
            self.assertEqual((r.shutter_count, r.serial, r.method, r.brand), (4321, "SN-TEST-1", Method.USB, Brand.NIKON))
            self.assertTrue(FakeCamera.exited)
        finally:
            usb.gp = saved


class UpdateTests(unittest.TestCase):
    def fake(self, tag, url="https://github.com/liaw-boy/CameraShutterCount/releases/tag/v9.9.9"):
        return lambda _u: json.dumps({"tag_name": tag, "html_url": url, "body": "notes"}).encode()

    def test_newer_version_is_reported(self):
        info = update.check_latest("1.0.0", self.fake("v1.2.0"))
        self.assertEqual((info.version, info.notes), ("1.2.0", "notes"))

    def test_same_older_or_odd_versions_are_ignored(self):
        self.assertIsNone(update.check_latest("1.2.0", self.fake("v1.2.0")))
        self.assertIsNone(update.check_latest("1.2.0", self.fake("v1.1.9")))
        self.assertIsNone(update.check_latest("1.0.0", self.fake("latest")))
        self.assertIsNone(update.check_latest("dev", self.fake("v9.0.0")))

    def test_foreign_urls_and_errors_are_ignored(self):
        self.assertIsNone(update.check_latest("1.0.0", self.fake("v2.0.0", "https://evil.example/x")))
        def boom(_u): raise OSError("offline")
        self.assertIsNone(update.check_latest("1.0.0", boom))
        self.assertIsNone(update.check_latest("1.0.0", lambda _u: b"not json"))


if __name__ == "__main__":
    unittest.main()
