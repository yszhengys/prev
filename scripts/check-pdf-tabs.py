"""Exercise the layout study with local sample pages in headless Chrome."""

from pathlib import Path

from playwright.sync_api import expect, sync_playwright

ROOT = Path(__file__).resolve().parents[1]
STUDY = (ROOT / "docs" / "prev-tabs-study.html").as_uri()
SHOTS = ROOT / "target" / "tab-study"
SHOTS.mkdir(parents=True, exist_ok=True)


def check_desktop(browser):
    page = browser.new_page(viewport={"width": 1280, "height": 850})
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(STUDY)
    page.mouse.move(820, 470)
    rail = page.locator("#strip")
    paper = page.locator("#paper")
    viewport = page.locator("#viewport")
    expect(page.get_by_role("tab")).to_have_count(3)
    expect(page.locator("#top")).to_be_hidden()
    expect(page.locator("#left")).to_be_hidden()
    expect(rail).to_have_css("width", "54px")
    page.screenshot(path=SHOTS / "collapsed.png")
    page.mouse.wheel(0, 230)
    page.wait_for_function("document.querySelector('#viewport').scrollTop > 0")

    def bounds():
        return (
            paper.bounding_box(),
            viewport.bounding_box(),
            viewport.evaluate("element => element.scrollTop"),
            page.locator("#scale").inner_text(),
        )

    before = bounds()
    page.locator("#f0").hover()
    expect(rail).to_have_css("width", "264px")
    expect(page.locator("#f0 .label")).to_be_visible()
    page.get_by_role("button", name="Close Integral calculus.pdf").hover()
    expect(rail).to_have_css("width", "264px")
    assert before == bounds(), (before, bounds())
    page.screenshot(path=SHOTS / "expanded.png")
    page.mouse.move(820, 470)
    expect(rail).to_have_css("width", "54px")
    assert before == bounds(), (before, bounds())
    print("Unchanged paper bounds, scroll and zoom:", before)

    page.locator("#f1").hover()
    expect(rail).to_have_css("width", "264px")
    page.locator("#f1").click()
    expect(page.locator("#counter")).to_have_text("Page 2 of 3")
    expect(page.locator("#scale")).to_have_text("125%")
    page.mouse.move(820, 470)
    expect(rail).to_have_css("width", "54px")
    page.locator("#f0").hover()
    expect(rail).to_have_css("width", "264px")
    page.locator("#f0").click()
    assert before == bounds(), (before, bounds())
    page.keyboard.press("Escape")
    expect(rail).to_have_css("width", "54px")

    page.locator("#view").click()
    page.screenshot(path=SHOTS / "view.png")
    page.locator("#top").click()
    expect(page.locator("#tabs")).to_have_attribute("aria-orientation", "horizontal")
    page.screenshot(path=SHOTS / "top.png")
    page.reload()
    expect(page.locator("#tabs")).to_have_attribute("aria-orientation", "horizontal")
    page.locator("#f0").click(button="right")
    page.locator("#left").click()
    expect(rail).to_have_css("width", "54px")
    page.locator("#f0").hover()
    expect(rail).to_have_css("width", "264px")
    page.locator("#f0").drag_to(page.locator("#f2"))
    expect(page.get_by_role("tab").last).to_have_attribute("id", "f0")
    page.get_by_role("button", name="Close Worked solutions.pdf").click()
    expect(page.get_by_role("tab")).to_have_count(2)
    page.locator("#add").click()
    page.get_by_role("button", name="Probability.pdf").click()
    expect(page.locator("#title")).to_have_text("Probability.pdf")
    page.locator("#findBox").click()
    page.locator("#query").fill("independent")
    expect(page.locator("#paper mark").first).to_be_visible()
    page.keyboard.press("Escape")
    page.locator("#view").click()
    page.locator("#win").click()
    page.locator("#view").click()
    page.locator("#theme").click()
    page.screenshot(path=SHOTS / "windows-dark.png")
    assert not errors, errors
    page.close()


def check_thumbnail_controls(browser):
    page = browser.new_page(viewport={"width": 1280, "height": 850})
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(STUDY)
    rail = page.locator("#strip")
    toggle = page.locator("#thumbToggle")
    edge = page.locator("#thumbEdge")
    pane = page.locator("#pages")
    viewport = page.locator("#viewport")
    page.locator("#next").click()
    page.locator("#more").click()
    page.mouse.move(770, 445)
    page.mouse.wheel(0, 245)
    page.wait_for_function("document.querySelector('#viewport').scrollTop > 0")

    def reading_anchor():
        return page.evaluate("""() => {
            const page = document.querySelector('#paper').getBoundingClientRect()
            const view = document.querySelector('#viewport').getBoundingClientRect()
            return (view.top - page.top) / page.width
        }""")

    def check_controls(opened):
        state = "true" if opened else "false"
        expect(toggle).to_have_attribute("aria-expanded", state)
        expect(edge).to_have_attribute("aria-expanded", state)
        expect(page.locator("#thumbnails")).to_have_attribute("aria-pressed", state)
        expect(page.locator("#options")).to_be_hidden()
        if opened:
            expect(pane).to_be_visible()
            expect(pane.locator("[aria-current=true]")).to_have_attribute("aria-label", "Page 2")
        else:
            expect(pane).to_be_hidden()
        assert abs(edge.bounding_box()["x"] - viewport.bounding_box()["x"]) < 1
        assert abs(reading_anchor() - anchor) < 0.002
        expect(page.locator("#scale")).to_have_text("125%")
        expect(page.locator("#counter")).to_have_text("Page 2 of 3")

    anchor = reading_anchor()
    check_controls(True)
    original_width = viewport.bounding_box()["width"]
    toggle.click()
    check_controls(False)
    assert viewport.bounding_box()["width"] > original_width + 100
    expect(rail).to_have_css("width", "54px")
    page.screenshot(path=SHOTS / "thumbnails-hidden.png")
    edge.click()
    check_controls(True)
    page.keyboard.press("Control+Alt+2")
    check_controls(False)
    page.keyboard.press("Meta+Alt+2")
    check_controls(True)
    page.locator("#view").click()
    expect(pane).to_be_visible()
    page.locator("#top").click()
    check_controls(True)
    edge.click()
    check_controls(False)
    page.locator("#f1").click()
    expect(pane).to_be_hidden()
    toggle.click()
    expect(pane).to_be_visible()
    page.locator("#f0").click()
    check_controls(False)
    page.locator("#view").click()
    page.locator("#thumbnails").click()
    check_controls(True)
    expect(toggle).to_be_focused()
    page.set_viewport_size({"width": 860, "height": 570})
    viewport.evaluate("element => element.scrollTop = 170")
    anchor = reading_anchor()
    toggle.click()
    check_controls(False)
    toggle.click()
    check_controls(True)
    for file_id in [0, 1, 2]:
        page.locator("#f" + str(file_id)).locator("..").locator(".closeTab").click()
    expect(toggle).to_be_disabled()
    expect(edge).to_be_hidden()
    assert not errors, errors
    print("Thumbnail toolbar, edge, shortcuts, menu and per-file anchors passed.")
    page.close()


def check_keyboard_and_touch(browser):
    page = browser.new_page(reduced_motion="reduce")
    page.goto(STUDY)
    rail = page.locator("#strip")
    page.locator("#findBox").focus()
    page.keyboard.press("Tab")
    expect(page.locator("#f0")).to_be_focused()
    expect(rail).to_have_css("width", "264px")
    page.keyboard.press("ArrowDown")
    expect(page.locator("#f1")).to_be_focused()
    page.keyboard.press("Escape")
    expect(rail).to_have_css("width", "54px")
    page.close()

    page = browser.new_page(viewport={"width": 390, "height": 780}, has_touch=True)
    page.goto(STUDY)
    rail = page.locator("#strip")
    expect(rail).to_have_css("width", "47px")
    page.locator("#f1").tap()
    expect(rail).to_have_css("width", "264px")
    page.touchscreen.tap(355, 350)
    expect(rail).to_have_css("width", "47px")
    assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
    page.locator("#thumbToggle").tap()
    expect(page.locator("#pages")).to_be_visible()
    page.touchscreen.tap(350, 390)
    expect(page.locator("#pages")).to_be_hidden()
    page.locator("#thumbEdge").tap()
    page.get_by_role("button", name="Page 3", exact=True).tap()
    expect(page.locator("#pages")).to_be_hidden()
    expect(page.locator("#counter")).to_have_text("Page 3 of 3")
    page.locator("#thumbToggle").tap()
    page.keyboard.press("Escape")
    expect(page.locator("#pages")).to_be_hidden()
    page.screenshot(path=SHOTS / "narrow.png")
    page.close()


with sync_playwright() as playwright:
    browser = playwright.chromium.launch(channel="chrome")
    check_desktop(browser)
    check_thumbnail_controls(browser)
    check_keyboard_and_touch(browser)
    browser.close()
