"""Open actual PDFs through the shell and exercise the caller's focus transitions.

The shell verb is private to this test. Neither the PDF association nor the
user's Open With preferences are touched.
"""

from contextlib import contextmanager
import ctypes as ct
from ctypes import wintypes as w
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import time
import winreg

api = runpy.run_path(str(Path(__file__).with_name("test-windows-open.py")))
user, shell, wait = api["user"], api["shell"], api["wait"]
hosts, title = api["hosts"], api["title"]
exe = api["exe"]
baseline = api["baseline"]


class ShellOpen(ct.Structure):
    _fields_ = [
        ("size", w.DWORD), ("mask", w.ULONG), ("hwnd", w.HWND),
        ("verb", w.LPCWSTR), ("file", w.LPCWSTR), ("args", w.LPCWSTR),
        ("directory", w.LPCWSTR), ("show", ct.c_int), ("instance", w.HINSTANCE),
        ("items", w.LPVOID), ("file_class", w.LPCWSTR), ("key", w.HKEY),
        ("hotkey", w.DWORD), ("icon", w.HANDLE), ("process", w.HANDLE),
    ]


@contextmanager
def open_verb():
    # SEE_MASK_CLASSKEY supplies a temporary open command directly to the shell.
    root = winreg.HKEY_CURRENT_USER
    name = rf"Software\PrevTabsTest-{os.getpid()}"
    try:
        with winreg.CreateKey(root, name + r"\shell\open\command") as command:
            winreg.SetValueEx(command, "", 0, winreg.REG_SZ, f'"{exe}" "%1"')
        with winreg.OpenKey(root, name) as key:
            yield int(key)
    finally:
        for suffix in [r"\shell\open\command", r"\shell\open", r"\shell", ""]:
            winreg.DeleteKey(root, name + suffix)


def open_pdf(cover, key, path):
    user.ShowWindowAsync(cover, 5)
    user.SetForegroundWindow(cover)
    assert wait(lambda: user.GetForegroundWindow() == cover), "Caller must be in front"
    request = ShellOpen(size=ct.sizeof(ShellOpen), mask=0x103, hwnd=cover,
                        verb="open", file=str(path), show=1, key=key)
    if not shell.ShellExecuteExW(ct.byref(request)):
        raise ct.WinError(ct.get_last_error())


@contextmanager
def viewer(binary, path):
    env = dict(os.environ, ICED_BACKEND="tiny-skia")
    with subprocess.Popen([binary, path], env=env) as process:
        try:
            assert wait(lambda: len(hosts(process)) == 1, 35), "Expected one PDF host"
            host, = hosts(process)
            assert wait(lambda: path.name in title(host))
            yield process, host
        finally:
            process.terminate()
            process.wait(timeout=15)


def exercise(cover, key, files, proc, host, other=None):
    wait(lambda: False, 0.8)
    if other:
        assert title(host).endswith(" — Preview"), title(host)
        assert "Prev Tabs" in title(other) and files[2].name in title(other)
        print("PASS Preview and the previous viewer own distinct PDF windows")

    # Imitate an external reader restoring its own window as it closes its menu.
    open_pdf(cover, key, files[1])
    assert wait(lambda: user.GetForegroundWindow() == host), "First activation failed"
    released = time.monotonic()
    wait(lambda: False, 0.045)
    user.SetForegroundWindow(cover)
    assert wait(lambda: user.GetForegroundWindow() == cover, 0.12), "No competing focus"
    elapsed = int((time.monotonic() - released) * 1000)
    assert wait(lambda: files[1].name in title(host)), title(host)
    wait(lambda: False, 0.7)
    recovered = user.GetForegroundWindow() == host
    print(f"Caller reclaimed focus after {elapsed} ms, viewer recovered = {recovered}")
    if not baseline:
        assert recovered, "The original reader kept the new PDF in the background"

    open_pdf(cover, key, files[0])
    assert wait(lambda: user.GetForegroundWindow() == host)
    user.ShowWindowAsync(host, 6)
    assert wait(lambda: user.IsIconic(host))
    user.SetForegroundWindow(cover)
    assert wait(lambda: files[0].name in title(host))
    wait(lambda: False, 0.7)
    assert user.IsIconic(host), "A later minimize must be respected"
    print("PASS The viewer stayed minimized after a later minimize")

    if other:
        open_pdf(cover, key, files[1])
        assert wait(lambda: user.GetForegroundWindow() == host and not user.IsIconic(host))
        user.SetForegroundWindow(other)
        assert wait(lambda: user.GetForegroundWindow() == other, 0.16)
        assert wait(lambda: files[1].name in title(host))
        wait(lambda: False, 0.7)
        assert user.GetForegroundWindow() == other, "Another application lost focus"
        assert files[2].name in title(other)
        assert hosts(proc) == [host]
        print("PASS Switching to a third application cancelled the retry")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="Open with ") as tmp, open_verb() as key:
        files = api["helpers"]["fixtures"](Path(tmp))
        files[1] = files[1].rename(Path(tmp) / "Algebra (week 1) + notes.pdf")
        cover = user.CreateWindowExW(0, "STATIC", "External document window", 0x00CF0000,
                                     40, 40, 700, 500, None, None, None, None)
        assert cover, ct.WinError(ct.get_last_error())
        try:
            if baseline:
                with viewer(exe, files[0]) as (proc, host):
                    exercise(cover, key, files, proc, host)
            else:
                with viewer(Path(sys.argv[2]).resolve(), files[2]) as (_, other):
                    with viewer(exe, files[0]) as (proc, host):
                        exercise(cover, key, files, proc, host, other)
        finally:
            user.DestroyWindow(cover)
