"""Exercise Windows file activation with a real second process and a covering window.

Only the viewer path passed to the test is launched. No file associations change.
"""

import ctypes as ct
from ctypes import wintypes as w
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import time

helpers = runpy.run_path(str(Path(__file__).with_name("test-desktop.py")))
exe = Path(sys.argv[1]).resolve()
baseline = "--baseline" in sys.argv
user = ct.WinDLL("user32", use_last_error=True)
shell = ct.WinDLL("shell32", use_last_error=True)
user.CreateWindowExW.restype = w.HWND
user.CreateWindowExW.argtypes = [w.DWORD, w.LPCWSTR, w.LPCWSTR, w.DWORD, ct.c_int, ct.c_int,
                                ct.c_int, ct.c_int, w.HWND, w.HMENU, w.HINSTANCE, w.LPVOID]
user.GetForegroundWindow.restype = w.HWND
user.GetWindowThreadProcessId.argtypes = [w.HWND, ct.POINTER(w.DWORD)]
user.GetWindowTextW.argtypes = [w.HWND, w.LPWSTR, ct.c_int]
user.ShowWindowAsync.argtypes = [w.HWND, ct.c_int]
user.SetForegroundWindow.argtypes = [w.HWND]
user.IsIconic.argtypes = user.IsZoomed.argtypes = user.IsWindowVisible.argtypes = [w.HWND]
user.DestroyWindow.argtypes = [w.HWND]
user.SetWindowPos.argtypes = [w.HWND, w.HWND, ct.c_int, ct.c_int, ct.c_int, ct.c_int, w.UINT]
user.WindowFromPoint.argtypes = [w.POINT]
user.WindowFromPoint.restype = w.HWND
shell.ShellExecuteW.restype = ct.c_ssize_t
shell.ShellExecuteW.argtypes = [w.HWND, w.LPCWSTR, w.LPCWSTR, w.LPCWSTR, w.LPCWSTR, ct.c_int]


def wait(condition, seconds=7):
    end = time.monotonic() + seconds
    message = w.MSG()
    while time.monotonic() < end:
        while user.PeekMessageW(ct.byref(message), None, 0, 0, 1):
            user.TranslateMessage(ct.byref(message))
            user.DispatchMessageW(ct.byref(message))
        if condition():
            return True
        time.sleep(0.04)
    return False


def title(hwnd):
    value = ct.create_unicode_buffer(1024)
    user.GetWindowTextW(hwnd, value, len(value))
    return value.value


def hosts(proc):
    assert proc.poll() is None, "Viewer exited unexpectedly"
    result = []

    @ct.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
    def visit(hwnd, _):
        pid = w.DWORD()
        user.GetWindowThreadProcessId(hwnd, ct.byref(pid))
        if pid.value == proc.pid and user.IsWindowVisible(hwnd) and ".pdf" in title(hwnd):
            result.append(hwnd)
        return True

    user.EnumWindows(visit, 0)
    return result


def activate_caller(cover):
    user.ShowWindowAsync(cover, 5)
    assert wait(lambda: user.IsWindowVisible(cover))
    # Give the test reader a real click on an isolated hosted desktop.
    # Confirm the hit target before clicking and remove the z-order hint
    # before the open request. The viewer is never manipulated here.
    if os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted":
        flags = 0x13  # SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE
        assert user.SetWindowPos(cover, -1, 0, 0, 0, 0, flags)
        try:
            point = w.POINT(248, 157)
            assert wait(lambda: user.WindowFromPoint(point) == cover), "Wrong click target"
            assert user.SetCursorPos(point.x, point.y)
            assert user.WindowFromPoint(point) == cover
            user.mouse_event(2, 0, 0, 0, 0)
            user.mouse_event(4, 0, 0, 0, 0)
            assert wait(lambda: user.GetForegroundWindow() == cover), "Caller did not receive the click"
        finally:
            user.SetWindowPos(cover, -2, 0, 0, 0, 0, flags)
    user.SetForegroundWindow(cover)
    assert wait(lambda: user.GetForegroundWindow() == cover), "Caller must be in front before launch"


def exercise(proc, files, cover):
    assert wait(lambda: len(hosts(proc)) == 1, 35), "Expected a single PDF window"
    host, = hosts(proc)
    wait(lambda: False, 1.5)
    print("First PDF loaded, foreground =", user.GetForegroundWindow() == host, flush=True)
    misses = []
    for label, path, minimize, maximize, use_shell in [
        ("covered, new tab", files[1], False, False, True),
        ("covered, existing tab", files[0], False, False, False),
        ("minimized, new tab", files[2], True, False, True),
        ("minimized, existing tab", files[1], True, False, False),
        ("minimized, same file", files[1], True, False, True),
        ("maximized then minimized", files[0], True, True, True),
    ]:
        if user.IsIconic(host):
            user.ShowWindowAsync(host, 9)  # SW_RESTORE
            assert wait(lambda: not user.IsIconic(host))
        if maximize:
            user.ShowWindowAsync(host, 3)
            assert wait(lambda: user.IsZoomed(host))
        if minimize:
            user.ShowWindowAsync(host, 6)
            assert wait(lambda: user.IsIconic(host))
        activate_caller(cover)
        covered = user.GetForegroundWindow() == cover
        if use_shell:
            result = shell.ShellExecuteW(cover, "open", str(exe),
                                         subprocess.list2cmdline([str(path)]), None, 1)
            assert result > 32, f"Shell open failed: {result}"
        else:
            subprocess.run([exe, path], timeout=15, check=True)
        assert wait(lambda: path.name in title(host)), f"Wrong document: {label}"
        wait(lambda: not user.IsIconic(host) and user.GetForegroundWindow() == host, 3)
        wait(lambda: False, 0.4)
        restored = not user.IsIconic(host)
        front = user.GetForegroundWindow() == host
        preserved = not maximize or bool(user.IsZoomed(host))
        single = hosts(proc) == [host]
        print(f"{label}: caller_in_front={covered} restored={restored} foreground={front} "
              f"placement={preserved} one_host={single}", flush=True)
        if not (covered and restored and front and preserved and single):
            misses.append(label)
    if baseline:
        print("Baseline misses:", misses, flush=True)
    else:
        assert not misses, misses
        print("PASS Windows file activation", flush=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="Prev open ") as tmp:
        files = helpers["fixtures"](Path(tmp))
        cover = user.CreateWindowExW(0, "STATIC", "External document viewer", 0x00CF0100,
                                     40, 40, 700, 500, None, None, None, None)
        assert cover, ct.WinError(ct.get_last_error())
        with subprocess.Popen([exe, files[0]], env=dict(os.environ, ICED_BACKEND="tiny-skia")) as proc:
            try:
                exercise(proc, files, cover)
            finally:
                user.DestroyWindow(cover)
                proc.terminate()
                proc.wait(timeout=15)
