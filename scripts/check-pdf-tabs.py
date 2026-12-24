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
    page.screenshot(path=SHOTS / "narrow.png")
    page.close()


with sync_playwright() as playwright:
    browser = playwright.chromium.launch(channel="chrome")
    check_desktop(browser)
    check_keyboard_and_touch(browser)
    browser.close()
