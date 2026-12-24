"""Launch the packaged viewer with disposable, distinct multi-page PDFs."""

import os
from pathlib import Path
import platform
import subprocess
import sys
import tempfile
import time


def pdf(path, label, rgb):
    pages = 12
    kids = " ".join(f"{4 + i * 2} 0 R" for i in range(pages))
    objects = [
        "<< /Type /Catalog /Pages 2 0 R >>",
        f"<< /Type /Pages /Count {pages} /Kids [{kids}] >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    for i in range(pages):
        objects.append(
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 500 700] "
            f"/Resources << /Font << /F1 3 0 R >> >> /Contents {5 + 2*i} 0 R >>"
        )
        stream = (
            f"{rgb} rg 30 602 440 58 re f 1 1 1 rg "
            f"BT /F1 24 Tf 46 624 Td ({label}    /    {i+1}) Tj ET "
            "0.12 0.17 0.23 rg BT /F1 15 Tf 36 548 Td "
            f"(Exercises   -   Chapter {i+1}) Tj ET "
            f"{rgb} rg 38 {410 - i * 14} {92 + i * 24} 32 re f\n"
        )
        objects.append(f"<< /Length {len(stream)} >>\nstream\n{stream}endstream")
    data = bytearray(b"%PDF-1.5\n")
    offsets = []
    for index, obj in enumerate(objects, 1):
        offsets.append(len(data))
        data.extend(f"{index} 0 obj\n{obj}\nendobj\n".encode())
    xref = len(data)
    data.extend(f"xref\n0 {len(objects)+1}\n0000000000 65535 f \n".encode())
    for offset in offsets:
        data.extend(f"{offset:010} 00000 n \n".encode())
    data.extend(f"trailer\n<< /Root 1 0 R /Size {len(objects)+1} >>\nstartxref\n{xref}\n%%EOF\n".encode())
    path.write_bytes(data)


def fixtures(folder):
    files = [folder / f"{name}.pdf" for name in ("Analysis", "Algebra", "Mechanics")]
    for path, color in zip(files, ["0.10 0.36 0.68", "0.08 0.55 0.34", "0.82 0.25 0.15"]):
        pdf(path, path.stem, color)
    return files


def wait_for(test, label, seconds=30):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        result = test()
        if result:
            print(f"PASS {label}", flush=True)
            return result
        time.sleep(0.25)
    raise AssertionError(label)


def windows_title(process, expected):
    import ctypes
    from ctypes import wintypes
    api = ctypes.windll.user32
    titles = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def collect(hwnd, _):
        pid = wintypes.DWORD()
        api.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        if pid.value == process.pid and api.IsWindowVisible(hwnd):
            title = ctypes.create_unicode_buffer(1024)
            api.GetWindowTextW(hwnd, title, len(title))
            if "Prev Tabs" in title.value:
                titles.append(title.value)
        return True

    api.EnumWindows(collect, 0)
    return len(titles) == 1 and expected in titles[0]


def main():
    exe = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory() as tmp:
        files = fixtures(Path(tmp))
        env = dict(os.environ, ICED_BACKEND="tiny-skia")
        with subprocess.Popen([exe, *files], env=env) as process:
            try:
                if platform.system() == "Windows":
                    wait_for(lambda: windows_title(process, files[-1].name), "Three PDFs in one Windows host")
                else:
                    time.sleep(5)
                    assert process.poll() is None, "macOS viewer exited at launch"
                subprocess.run([exe, files[0]], check=True, timeout=25, env=env)
                if platform.system() == "Windows":
                    wait_for(lambda: windows_title(process, files[0].name), "Second launch selected existing tab")
                time.sleep(2)
                assert process.poll() is None
                print("PASS packaged application accepted a second file-open request")
            finally:
                process.terminate()
                process.wait(timeout=15)


if __name__ == "__main__":
    main()
