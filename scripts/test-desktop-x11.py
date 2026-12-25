"""Exercise the real window, widgets, shortcuts and PDF renderer under X11."""

import base64
from io import BytesIO
import os
from pathlib import Path
import re
import runpy
import subprocess
import sys
import tempfile
import time

from PIL import ImageChops, ImageGrab

helpers = runpy.run_path(str(Path(__file__).with_name("test-desktop.py")))
wait_for = helpers["wait_for"]
exe = Path(sys.argv[1]).resolve()
out = Path("desktop-check")
out.mkdir(exist_ok=True)


def x(*args):
    return subprocess.run(["xdotool", *map(str, args)], capture_output=True, text=True).stdout.strip()


def move(xpos, ypos):
    x("mousemove", "--window", win, xpos, ypos)
    time.sleep(1.0)


def click(xpos, ypos):
    move(xpos, ypos)
    x("click", 1)
    time.sleep(1.0)


def key(keys):
    # Hold each chord long enough for separate modifier events on a
    # software-rendered CI desktop, including Ctrl+Alt+G.
    x("key", "--clearmodifiers", "--delay", 80, keys)
    time.sleep(1.15)


def frame():
    info = subprocess.check_output(["xwininfo", "-id", win], text=True)
    left, top, width, height = [
        int(re.search(label + r":\s*(-?\d+)", info)[1])
        for label in ["Absolute upper-left X", "Absolute upper-left Y", "Width", "Height"]
    ]
    return ImageGrab.grab((left, top, left + width, top + height), xdisplay=os.environ["DISPLAY"])


def capture(label, log=True):
    img = frame()
    img.save(out / (label + ".png"))
    if log:
        preview = img.copy()
        preview.thumbnail((790, 570))
        buf = BytesIO()
        preview.save(buf, "JPEG", quality=83)
        enc = base64.b64encode(buf.getvalue()).decode()
        for i in range(0, len(enc), 3000):
            print(f"SCREEN-{label} " + enc[i:i + 3000], flush=True)
    return img


def shown(name):
    assert process.poll() is None, "Viewer stopped unexpectedly"
    return name in x("getwindowname", win)


def title(name):
    wait_for(lambda: shown(name), f"Selected {name}", 8)


def color_count(image, i):
    return sum(c[i] > 120 and c[i] - max(c[(i + 1) % 3], c[(i + 2) % 3]) > 48
               for c in image.convert("RGB").getdata())


def page_bounds(img):
    # The first page of Mechanics has a distinctive red banner. Measure
    # its extent rather than comparing antialiasing in preview and full tiles.
    red, green, _ = img.crop((0, 110, img.width, 410)).convert("RGB").split()
    return ImageChops.subtract(red, green).point(lambda c: 255 if c > 85 else 0).getbbox()


def analysis_marker():
    # The lower rectangle is unique on each page. On page eight at 100%
    # it measures 260 by 32 PDF points, or about 347 by 43 screen pixels.
    _, green, blue = frame().crop((80, 318, 1040, 752)).convert("RGB").split()
    bounds = ImageChops.subtract(blue, green).point(lambda c: 255 if c > 55 else 0).getbbox()
    if bounds and abs(bounds[2] - bounds[0] - 347) < 5 and abs(bounds[3] - bounds[1] - 43) < 4:
        return bounds
    return None


def start(side):
    global process, win
    config.write_text(f'language = "en"\npdf-tabs-left = {str(side).lower()}\nanimations = true\n')
    process = subprocess.Popen([exe, *files])
    def find_host():
        assert process.poll() is None, "Viewer exited at launch"
        return x("search", "--onlyvisible", "--name", "Prev Tabs")

    win = wait_for(find_host, "Window created")
    assert len(win.splitlines()) == 1, "Multiple PDF windows"
    x("windowactivate", "--sync", win)
    move(700, 440)
    title("Mechanics.pdf")
    wait_for(lambda: color_count(frame().crop((260, 90, 870, 410)), 0) > 3000, "Page drawn")
    time.sleep(3)


def stop():
    if process.poll() is None:
        process.terminate()
        process.wait(timeout=15)


with tempfile.TemporaryDirectory() as tmp:
    folder = Path(tmp)
    files = helpers["fixtures"](folder)
    config = folder / "prev-dev.toml"
    os.environ.update(XDG_CONFIG_HOME=tmp, XDG_DATA_HOME=tmp, XDG_RUNTIME_DIR=tmp, ICED_BACKEND="tiny-skia")
    manager = subprocess.Popen(["openbox"])
    time.sleep(1)
    try:
        start(False)
        first = capture("top")
        assert color_count(first, 0) > 3000, "Mechanics page not rendered"
        key("ctrl+Tab")
        title("Analysis.pdf")
        click(28, 27)
        wait_for(lambda: color_count(frame().crop((0, 125, 254, 740)), 2) > 500, "Thumbnails rendered", 18)
        time.sleep(2)
        thumbs = capture("thumbnails")
        assert color_count(thumbs.crop((0, 125, 270, 765)), 2) > 500
        key("ctrl+Tab")
        title("Algebra.pdf")
        wait_for(lambda: color_count(frame().crop((270, 110, 800, 500)), 1) > 3000, "Algebra page rendered", 18)
        second = capture("second", False)
        assert color_count(second, 1) > 3000
        key("ctrl+shift+Tab")
        title("Analysis.pdf")
        wait_for(lambda: color_count(frame().crop((0, 125, 254, 740)), 2) > 500, "Thumbnail state restored", 18)
        move(650, 430)
        assert color_count(capture("restored").crop((0, 125, 270, 765)), 2) > 500
        click(277, thumbs.height // 2 + 48)
        wait_for(lambda: color_count(frame().crop((28, 145, 62, 690)), 2) < 150, "Edge collapsed thumbnails", 12)
        click(7, thumbs.height // 2 + 48)
        wait_for(lambda: color_count(frame().crop((28, 145, 62, 690)), 2) > 500, "Edge reopened thumbnails", 12)
        key("ctrl+alt+2")
        key("ctrl+w")
        title("Algebra.pdf")
        subprocess.run([exe, files[2]], check=True, timeout=15)
        title("Mechanics.pdf")
        key("ctrl+w")
        title("Algebra.pdf")
        key("ctrl+w")
        wait_for(lambda: not shown(".pdf"), "Last tab returned to start")
        stop()
        start(True)
        collapsed = capture("left")
        original = page_bounds(collapsed)
        assert original and original[0] < 200
        move(22, 50)
        wait_for(lambda: (page_bounds(frame()) or (0,))[0] >= 260, "Rail fully expanded", 15)
        time.sleep(0.6)
        expanded = capture("expanded")
        visible = page_bounds(expanded)
        print("Banner bounds", original, visible, flush=True)
        assert visible and 260 <= visible[0] <= 270
        assert all(abs(a - b) <= 2 for a, b in zip(visible[1:], original[1:]))
        move(640, 470)
        wait_for(lambda: abs((page_bounds(frame()) or (0,))[0] - original[0]) <= 2, "Rail retracted", 15)
        time.sleep(0.6)
        restored = capture("retracted", False)
        assert all(abs(a - b) <= 2 for a, b in zip(page_bounds(restored), original))
        for state in (collapsed, expanded, restored):
            assert min(state.getpixel((740, 442))[:3]) >= 245, "Page darkened while hovering"
        print("PASS hover and retract without reflow or dimming")
        click(122, 26)
        capture("menu")
        key("Escape")
        move(22, 25)
        wait_for(lambda: (page_bounds(frame()) or (0,))[0] >= 260, "Rail reopened", 15)
        click(80, 25)
        title("Analysis.pdf")
        move(650, 420)
        wait_for(lambda: color_count(frame().crop((350, 100, 900, 410)), 2) > 3000,
                 "Mouse selection displayed the other PDF", 15)
        key("ctrl+0")
        key("ctrl+alt+g")
        key("8")
        key("Return")
        anchor = wait_for(analysis_marker, "Page eight at actual size", 14)
        capture("page-eight")
        key("ctrl+Tab")
        title("Algebra.pdf")
        wait_for(lambda: color_count(frame().crop((300, 100, 900, 410)), 1) > 3000, "Second page visible", 12)
        key("ctrl+shift+Tab")
        title("Analysis.pdf")
        match = wait_for(analysis_marker, "Restored page eight and zoom", 14)
        assert all(abs(a - b) <= 2 for a, b in zip(anchor, match))
        click(122, 26)
        click(110, 166)
        move(640, 395)
        wait_for(analysis_marker, "View menu moved tabs to top without losing the page", 12)
        capture("position-top")
        click(28, 27)
        move(680, 380)
        time.sleep(2)
        capture("reading")
        click(28, 27)
        move(680, 380)
        time.sleep(2)
        wait_for(analysis_marker, "Sidebar toggled on page eight", 12)
        click(292, 73)
        title("Algebra.pdf")
        click(86, 73)
        title("Analysis.pdf")
        # Deliver the press to the source tile before crossing into a
        # second tile. The software backend may coalesce input per frame.
        x("mousedown", 1)
        time.sleep(0.7)
        move(135, 73)
        move(308, 73)
        move(535, 73)
        x("mouseup", 1)
        time.sleep(1.5)
        capture("reordered")
        key("ctrl+Tab")
        title("Algebra.pdf")
        key("ctrl+shift+Tab")
        title("Analysis.pdf")
        click(68, 26)
        click(100, 200)
        move(635, 480)
        wait_for(lambda: "pdf-tabs-left = true" in config.read_text(), "Saved Left preference", 10)
        wait_for(analysis_marker, "Returned to left tabs with zoom intact", 14)
        move(26, 125)
        time.sleep(3)
        capture("rail-reading")
        move(650, 380)
        x("windowsize", "--sync", win, 650, 715)
        time.sleep(2)
        click(82, 26)
        move(550, 380)
        # At page eight and 100%, this region contains the thumbnail's
        # header but neither colored rectangle on the actual page.
        panel = (98, 250, 248, 502)
        wait_for(lambda: color_count(frame().crop(panel), 2) > 400, "Narrow overlay shown", 12)
        capture("narrow")
        key("Escape")
        wait_for(lambda: color_count(frame().crop(panel), 2) < 100, "Escape dismissed the overlay", 12)
        capture("narrow-closed")
        assert process.poll() is None
        print("PASS tab layout, navigation and drag checks")
    except Exception:
        if "win" in globals() and process.poll() is None:
            capture("failed")
        raise
    finally:
        if "process" in globals():
            stop()
        manager.terminate()
        manager.wait(timeout=10)
