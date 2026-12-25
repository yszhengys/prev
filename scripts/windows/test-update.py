"""Drive the actual update dialogs on a fresh hosted Windows runner."""

import ctypes as ct
from ctypes import wintypes as w
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

import pefile


user = ct.WinDLL("user32", use_last_error=True)
user.FindWindowW.argtypes = [w.LPCWSTR, w.LPCWSTR]
user.FindWindowW.restype = w.HWND
user.IsWindowVisible.argtypes = [w.HWND]
user.GetWindowThreadProcessId.argtypes = [w.HWND, ct.POINTER(w.DWORD)]
user.SendMessageW.argtypes = [w.HWND, w.UINT, w.WPARAM, w.LPVOID]
user.PostMessageW.argtypes = [w.HWND, w.UINT, w.WPARAM, w.LPARAM]


def click_dialog(process, expected, button):
    until = time.monotonic() + 20
    last = []
    while time.monotonic() < until and process.poll() is None:
        handle = user.FindWindowW("#32770", "Preview Update")
        pid = w.DWORD()
        if handle:
            user.GetWindowThreadProcessId(handle, ct.byref(pid))
        if pid.value == process.pid and user.IsWindowVisible(handle):
            last = []
            controls = {}

            @ct.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
            def collect(hwnd, _):
                buf = ct.create_unicode_buffer(1024)
                user.SendMessageW(hwnd, 13, len(buf), buf)  # WM_GETTEXT
                last.append(buf.value)
                controls[buf.value.replace("&", "")] = hwnd
                return True

            user.EnumChildWindows(handle, collect, 0)
            control = controls.get({1: "OK", 2: "Cancel"}[button])
            if control and expected in " ".join(last):
                if not user.PostMessageW(control, 0xF5, 0, 0):  # BM_CLICK
                    raise ct.WinError(ct.get_last_error())
                return
        time.sleep(0.06)
    raise AssertionError((expected, last, process.poll()))


def run_update(dialogs, status):
    with subprocess.Popen([Path("packages/Preview-Update-x64.exe").resolve()]) as proc:
        try:
            for expected, button in dialogs:
                click_dialog(proc, expected, button)
            assert proc.wait(timeout=10) == status
        finally:
            if proc.poll() is None:
                proc.terminate()


def digest(path):
    return hashlib.sha256(path.read_bytes()).digest()


def inspect(path):
    with pefile.PE(str(path), fast_load=True) as image:
        image.parse_data_directories(directories=[pefile.DIRECTORY_ENTRY["IMAGE_DIRECTORY_ENTRY_RESOURCE"]])
        code = next(s.get_data() for s in image.sections if s.Name.rstrip(b"\x00") == b".text")
        icons = {}
        for category in image.DIRECTORY_ENTRY_RESOURCE.entries:
            if category.id not in (3, 14):
                continue
            for item in category.directory.entries:
                for lang in item.directory.entries:
                    entry = lang.data.struct
                    icons[category.id, item.id, lang.id] = image.get_data(entry.OffsetToData, entry.Size)
        assert icons
        return hashlib.sha256(code).digest(), icons


def main():
    if os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted":
        raise RuntimeError("Use a clean hosted Windows runner for this test")
    root = Path(os.environ["LOCALAPPDATA"]) / "Programs" / "Preview"
    root.mkdir(parents=True, exist_ok=False)
    target = root / "Preview.exe"
    run_update([("No existing Preview", 1)], 1)
    assert not target.exists()
    for dll in Path("old").glob("*.dll"):
        shutil.copyfile(dll, root / dll.name)
    shutil.copyfile(sys.argv[1], target)
    before = digest(target)
    original_icons = inspect(target)[1]
    source = Path("dist/Preview.exe")
    expected_code = inspect(source)[0]
    confirm = ("Update Preview to", 1)
    run_update([("Update Preview to", 2)], 2)
    assert digest(target) == before and not list(root.glob("*.bak"))
    print("PASS Missing installation and cancellation left the target untouched")

    with subprocess.Popen([target], env=dict(os.environ, ICED_BACKEND="tiny-skia")) as running:
        try:
            time.sleep(1.5)
            assert running.poll() is None
            run_update([("exit Preview", 1)], 1)
            assert running.poll() is None and digest(target) == before
        finally:
            running.terminate()
            running.wait(timeout=10)
    print("PASS An open viewer was left running with the old file intact")

    run_update([confirm, ("Preview was updated", 1)], 0)
    backup, = root.glob("*.bak")
    assert digest(backup) == before
    code, icons = inspect(target)
    assert code == expected_code
    assert all(icons.get(k) == v for k, v in original_icons.items())
    assert not list(root.glob("*.tmp"))
    print("PASS Installed the tested code, preserved the local icon and backed up the old viewer")
    run_update([confirm, ("already up to date", 1)], 0)
    assert list(root.glob("*.bak")) == [backup]
    print("PASS Repeating this update did not overwrite the backup")


if __name__ == "__main__":
    main()
