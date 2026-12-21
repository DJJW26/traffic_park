"""Exercise an APK on a single connected Android emulator using adb."""

import argparse
import re
import subprocess
import time
import xml.etree.ElementTree as ET


def adb(*args):
    return subprocess.check_output(["adb", *args], timeout=45, text=True)


def find_label(label):
    deadline = time.monotonic() + 40
    visible = set()
    while time.monotonic() < deadline:
        time.sleep(0.6)
        path = "/sdcard/park-smart-window.xml"
        adb("shell", "rm", "-f", path)
        output = adb("shell", "uiautomator", "dump", path)
        if "dumped" not in output.lower():
            continue
        root = ET.fromstring(adb("exec-out", "cat", path))
        visible = set()
        for node in root.iter("node"):
            labels = {node.get("content-desc", ""), node.get("text", "")}
            visible.update(labels)
            if label in labels:
                print("Found", label, flush=True)
                return node
    raise AssertionError(f"Missing {label!r}. Visible labels: {visible}")


def tap(label):
    bounds = find_label(label).get("bounds")
    x1, y1, x2, y2 = map(int, re.findall(r"-?\d+", bounds))
    adb("shell", "input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "apk", nargs="?", default="build/app/outputs/flutter-apk/app-debug.apk"
    )
    args = parser.parse_args()
    package = "io.github.djjw26.parksmart"
    print(adb("install", "-r", args.apk))
    adb("shell", "am", "start", "-W", "-n", f"{package}/.MainActivity")
    tap("Explore demo")
    tap("Choose a space")
    tap("Space 7")
    find_label("Parking estimate")
    find_label("Space 7")
    adb("shell", "input", "keyevent", "BACK")
    find_label("Choose a space")
    adb("shell", "input", "keyevent", "BACK")
    tap("Traffic guide")
    find_label("Sample schedule")
    adb("shell", "input", "keyevent", "BACK")
    find_label("Demo lot")


if __name__ == "__main__":
    main()
