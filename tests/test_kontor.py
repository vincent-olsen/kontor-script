"""Unit tests for the Python embedded in kontor.

Run with:  /usr/bin/python3 -I tests/test_kontor.py

The functions are loaded out of kontor's heredocs, so the tests run the code
kontor runs. Nothing here moves windows, reads displays or asks for
permissions: System Events and system_profiler are never called.
"""

import ast
import json
import os
import subprocess
import sys
import tempfile
import types
import unittest

KONTOR = os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir, "kontor")


def heredoc(mark):
    """Body of the `python3 << 'MARK'` heredoc in kontor."""
    with open(KONTOR) as fh:
        lines = fh.read().split("\n")
    for i, line in enumerate(lines):
        if f"<< '{mark}'" in line:
            end = lines.index(mark, i + 1)
            return "\n".join(lines[i + 1:end]) + "\n"
    raise AssertionError(f"no heredoc {mark} in kontor")


def load(mark, *names):
    """The heredoc's imports and the named functions, without its top-level
    code (which reads the environment and talks to macOS)."""
    tree = ast.parse(heredoc(mark))
    keep = [n for n in tree.body
            if isinstance(n, (ast.Import, ast.ImportFrom))
            or (isinstance(n, ast.FunctionDef) and n.name in names)]
    ns = {}
    exec(compile(ast.Module(body=keep, type_ignores=[]), f"kontor:{mark}", "exec"), ns)
    missing = set(names) - set(ns)
    if missing:
        raise AssertionError(f"{mark} has no function {', '.join(sorted(missing))}")
    return ns


def run_heredoc(mark, **env):
    """Run a whole heredoc the way kontor does, with these environment values."""
    return subprocess.run([sys.executable, "-I", "-c", heredoc(mark)],
                          env={**os.environ, **env}, capture_output=True, text=True)


RESTORE = load("PYRESTORE", "norm", "match", "resolve_pids", "_parse_live",
               "keep_visible")


def live(idx, title, w=1000, h=800, pid=1):
    return {"pid": pid, "idx": idx, "title": title, "w": w, "h": h}


def slot(title, w=1000, h=800):
    return {"title": title, "w": w, "h": h}


def pairs(assignments):
    return [(l["title"], s["title"]) for l, s in assignments]


class Match(unittest.TestCase):
    match = staticmethod(RESTORE["match"])

    def test_exact_title(self):
        a = self.match([slot("Inbox")], [live(1, "Drafts"), live(2, "Inbox")])
        self.assertEqual(pairs(a), [("Inbox", "Inbox")])

    def test_exact_match_wins_over_another_slots_partial_match(self):
        saved = [slot("kontor"), slot("kontor - README")]
        a = self.match(saved, [live(1, "kontor - README"), live(2, "kontor")])
        self.assertEqual(sorted(pairs(a)), [("kontor", "kontor"),
                                            ("kontor - README", "kontor - README")])

    def test_fallback_prefers_closest_size_over_front_window(self):
        # A Settings window in front must not take the browser window's tile.
        saved = [slot("kontor on GitHub", 1400, 1300)]
        a = self.match(saved, [live(1, "General", 700, 500), live(2, "Apple", 1380, 1280)])
        self.assertEqual(pairs(a), [("Apple", "kontor on GitHub")])

    def test_fallback_prefers_titled_window(self):
        # Arc's window 1 is an untitled helper; the real window is #2.
        saved = [slot("kontor on GitHub", 1400, 1300)]
        a = self.match(saved, [live(1, "", 1400, 1300), live(2, "Space", 800, 600)])
        self.assertEqual(pairs(a), [("Space", "kontor on GitHub")])

    def test_extra_live_windows_stay_unassigned(self):
        a = self.match([slot("Main")], [live(1, "Main"), live(2, "Inspector")])
        self.assertEqual(pairs(a), [("Main", "Main")])

    def test_slot_without_live_window_is_marked_missing(self):
        saved = [slot("One"), slot("Two")]
        a = self.match(saved, [live(1, "One")])
        self.assertEqual(pairs(a), [("One", "One")])
        self.assertTrue(saved[1].get("_missing"))

    def test_title_whitespace_and_case_are_ignored(self):
        a = self.match([slot("My  Doc")], [live(1, "other"), live(2, "my doc ")])
        self.assertEqual(pairs(a), [("my doc ", "My  Doc")])


def proc(pid, path, name="Slack"):
    return {"pid": pid, "name": name, "lname": name, "path": path}


class ResolvePids(unittest.TestCase):
    resolve = staticmethod(RESTORE["resolve_pids"])
    table = [proc(10, "/Applications/Slack.app"), proc(11, "/Applications/Slack.app"),
             proc(12, "/Users/me/Apps/Slack.app")]

    def test_every_process_at_the_path(self):
        self.assertEqual(self.resolve("Slack", "/Applications/Slack.app", self.table), [10, 11])

    def test_claimed_pids_stay_with_their_group(self):
        self.assertEqual(self.resolve("Slack", "/Applications/Slack.app", self.table,
                                      claimed={11}), [10])
        self.assertEqual(self.resolve("Slack", "/Applications/Slack.app", self.table,
                                      claimed={10, 11}), [])

    def test_no_path_spreads_over_unclaimed_instances(self):
        self.assertEqual(self.resolve("Slack", "", self.table, claimed={10}), [11, 12])

    def test_moved_app_is_found_when_it_is_the_only_copy(self):
        table = [proc(10, "/Applications/Slack.app")]
        self.assertEqual(self.resolve("Slack", "/Users/me/Downloads/Slack.app", table), [10])

    def test_missing_copy_does_not_take_a_siblings_process(self):
        table = [proc(10, "/Applications/Slack.app")]
        self.assertEqual(self.resolve("Slack", "/Work/Slack.app", table,
                                      sibling_paths={"/Applications/Slack.app"}), [])

    def test_app_not_running(self):
        self.assertEqual(self.resolve("Mail", "/System/Applications/Mail.app", self.table), [])

    def test_moved_app_is_found_next_to_its_helpers(self):
        # Dia's helper processes report the localized name "Dia".
        helper = "/Users/me/Apps/Dia.app/Contents/Frameworks/ArcCore.framework/Helpers/Browser Helper.app"
        table = [proc(10, "/Users/me/Apps/Dia.app", "Dia"),
                 {"pid": 11, "name": "Browser Helper", "lname": "Dia", "path": helper}]
        self.assertEqual(self.resolve("Dia", "/Applications/Dia.app", table), [10])

    def test_moved_app_is_not_guessed_between_two_copies(self):
        table = [proc(10, "/Work/Slack.app"), proc(11, "/Personal/Slack.app")]
        self.assertEqual(self.resolve("Slack", "/Applications/Slack.app", table), [])


def regular(pid, path, name="Claude"):
    return {"pid": pid, "name": name, "lname": name, "path": path}


class KeepVisible(unittest.TestCase):
    keep = staticmethod(RESTORE["keep_visible"])
    work = regular(20, "/Applications/Claude-t.app")

    def test_copy_at_another_path_is_hidden(self):
        self.assertFalse(self.keep(self.work, {10}, {"/Applications/Claude-p.app"}, set()))

    def test_copy_at_a_saved_path_stays(self):
        self.assertTrue(self.keep(self.work, set(), {"/Applications/Claude-t.app"}, set()))

    def test_process_restore_placed_stays(self):
        # A moved app runs from a path the profile doesn't have.
        self.assertTrue(self.keep(self.work, {20}, {"/Applications/Claude.app"}, set()))

    def test_names_saved_without_telling_copies_apart_stay(self):
        # Saved without a path, or through the app's own scripting.
        self.assertTrue(self.keep(self.work, set(), {"/Applications/Claude-p.app"}, {"Claude"}))

    def test_localized_name_counts(self):
        code = {"pid": 30, "name": "Electron", "lname": "Code", "path": "/Applications/VS Code.app"}
        self.assertTrue(self.keep(code, set(), set(), {"Code"}))

    def test_unrelated_app_is_hidden(self):
        self.assertFalse(self.keep(regular(40, "/System/Applications/Mail.app", "Mail"),
                                   {10}, {"/Applications/Claude-p.app"}, {"Claude"}))


class ParseLive(unittest.TestCase):
    def test_sizes_titles_and_small_windows(self):
        out = "1\t1400,5\t900\tMain window\n2\t40\t40\thelper\n3\t800\t600\nbad line\n"
        count, ws = RESTORE["_parse_live"](out, 50)
        self.assertEqual(count, 3)
        self.assertEqual(ws, [(1, "Main window", 1400.5, 900.0), (3, "", 800.0, 600.0)])


BUILT_IN = {"_name": "Color LCD", "spdisplays_connection_type": "spdisplays_internal",
            "spdisplays_display_type": "spdisplays_built-in-liquid-retina-xdr",
            "_spdisplays_resolution": "1800 x 1169 @ 120.00Hz",
            "spdisplays_main": "spdisplays_yes"}
EXTERNAL = {"_name": "DELL U2723QE", "_spdisplays_display-serial-number": "ABC123",
            "_spdisplays_display-product-id": "a0b1",
            "_spdisplays_resolution": "3840 x 2160 @ 60.00Hz",
            "spdisplays_online": "spdisplays_yes"}


class DisplayDetails(unittest.TestCase):
    def details(self, value, *displays, fail=False):
        ns = load("PYCHECK", "in_display_details")

        def fake_run(*args, **kwargs):
            if fail:
                raise OSError("system_profiler missing")
            data = {"SPDisplaysDataType": [{"spdisplays_ndrvs": list(displays)}]}
            return types.SimpleNamespace(stdout=json.dumps(data))

        ns["subprocess"] = types.SimpleNamespace(run=fake_run,
                                                 SubprocessError=subprocess.SubprocessError)
        return ns["in_display_details"](value)

    def test_built_in_panel_never_matches(self):
        for value in ("XDR", "Display", "Yes", "Color LCD", "1800"):
            self.assertFalse(self.details(value, BUILT_IN), value)

    def test_external_display_fields_match(self):
        for value in ("abc123", "A0B1", "3840"):
            self.assertTrue(self.details(value, BUILT_IN, EXTERNAL), value)

    def test_flags_and_built_in_values_do_not_match_with_external_connected(self):
        for value in ("yes", "XDR", "1800"):
            self.assertFalse(self.details(value, BUILT_IN, EXTERNAL), value)

    def test_system_profiler_failure(self):
        self.assertFalse(self.details("abc123", fail=True))


class ProfileFiles(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)

    def profile(self, name, text):
        path = os.path.join(self.dir.name, name + ".json")
        with open(path, "w") as fh:
            fh.write(text)
        return path

    def test_restore_accepts_a_valid_profile(self):
        path = self.profile("ok", json.dumps({"windows": [], "displays": ["DELL"]}))
        r = run_heredoc("PYVALID", _KONTOR_INFILE=path)
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_restore_refuses_broken_profiles(self):
        cases = {
            "syntax": '{"windows": [',
            "array": "[]",
            "nowindows": '{"windows": {}}',
            "displays": '{"windows": [], "displays": ["DELL", 3]}',
            "display": '{"windows": [], "display": 5}',
        }
        for name, text in cases.items():
            r = run_heredoc("PYVALID", _KONTOR_INFILE=self.profile(name, text))
            self.assertEqual(r.returncode, 1, name)
            self.assertIn("can't be read", r.stdout, name)

    def test_list_shows_a_broken_profile_and_carries_on(self):
        r = run_heredoc("PYLIST", _KONTOR_FILE=self.profile("beta", '{"profile": '))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("beta", r.stdout)
        self.assertIn("can't be read", r.stdout)

    def test_list_handles_fields_of_another_type(self):
        text = json.dumps({"profile": "delta", "savedAt": 5, "apps": "Safari",
                           "display": "DELL"})
        r = run_heredoc("PYLIST", _KONTOR_FILE=self.profile("delta", text))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("Safari", r.stdout)
        self.assertIn("DELL", r.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
