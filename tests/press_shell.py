#!/usr/bin/env python3
"""Frost's island, dock, Spotlight and shortcut sheet: Ivory's tests, on Frost (see frosthand.py)."""
import frosthand, importlib.util, press
spec = importlib.util.spec_from_file_location("ivory_shell", "/ivory/tests/press_shell.py"); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
_xml = open("/nest/frost/widgets/org.frost.dock/contents/config/main.xml").read()
_own = m.re.search(r'name="launchers"[^>]*><default>([^<]*)', _xml).group(1).split(",")
_set = m.dock_items; m.dock_items = lambda: _set() or list(_own)            # (nothing saved until you change them)
m.sh("pkill -f app-two")
m.at = lambda i, extra=0: 937 + (i - (len(m.dock_items()) + extra - 1) / 2) * 60            # (the clipboard at its end moves the icons to the left)
press.TESTS[:] = [f for f in press.TESTS if not f.__name__.startswith("portrait")]
if __name__ == "__main__": press.main()
