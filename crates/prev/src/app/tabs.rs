//! Desktop PDF tabs. The OS owns the host ID. Every document has its
//! own never-reused ID, including the first tab. Only native events are
//! translated to the selected document. Worker replies already name it.

mod chrome;

use std::cell::Cell;
use std::collections::BTreeSet;
use std::time::{Duration, Instant};

use iced::keyboard::Modifiers;
use iced::widget::{Id, operation};
use iced::window;
use iced::{Rectangle, Task};

use super::{Action, Content, Message, PdfWindow, Prev, Window, tools};

const RAIL: f32 = 54.0;
const OPEN_RAIL: f32 = 264.0;
const ENTER: Duration = Duration::from_millis(90);
const LEAVE: Duration = Duration::from_millis(220);
const SLIDE: f32 = 0.165;

#[derive(Debug, Clone, Copy)]
pub enum Event {
    Press(window::Id),
    Over(window::Id),
    Out(window::Id),
    Close(window::Id),
    Hover(bool),
    View,
    Dismiss,
    Choose(Action),
}

#[derive(Debug, Default)]
struct Rail {
    inside: bool,
    pending: Option<(Instant, bool)>,
    open: bool,
    progress: f32,
    tick: Option<Instant>,
}

impl Rail {
    fn hover(&mut self, inside: bool, now: Instant) {
        self.inside = inside;
        let delay = if inside { ENTER } else { LEAVE };
        self.pending = (self.open != inside).then_some((now + delay, inside));
    }

    fn moving(&self) -> bool {
        self.pending.is_some() || self.progress != f32::from(u8::from(self.open))
    }

    fn advance(&mut self, now: Instant, hold: bool, animate: bool) {
        if let Some((time, open)) = self.pending
            && now >= time
            && (open || !hold)
        {
            self.pending = None;
            self.open = open;
            self.tick = Some(now);
        }
        let target = f32::from(u8::from(self.open));
        let dt = self
            .tick
            .replace(now)
            .map_or(0.0, |t| now.saturating_duration_since(t).as_secs_f32());
        let step = if animate { dt / SLIDE } else { 1.0 };
        self.progress += (target - self.progress).clamp(-step, step);
    }

    fn width(&self, available: f32) -> f32 {
        let t = self.progress;
        let full = (available - 90.0).clamp(RAIL, OPEN_RAIL);
        RAIL + (full - RAIL) * t * t * (3.0 - 2.0 * t)
    }
}

pub(super) struct Tabs {
    pub(super) host: window::Id,
    pub(super) active: window::Id,
    order: Vec<window::Id>,
    pub(super) scale: f32,
    pub(super) modifiers: Modifiers,
    rail: Rail,
    menu: bool,
    pub(super) picking: bool,
    pressed: Option<window::Id>,
    hover: Option<window::Id>,
    moved: bool,
    strip: Id,
    bounds: Cell<Rectangle>,
    closing: BTreeSet<window::Id>,
    close_host: bool,
    quit: bool,
}

impl Tabs {
    fn new(host: window::Id, first: window::Id) -> Self {
        Self {
            host,
            active: first,
            order: vec![first],
            scale: 1.0,
            modifiers: Modifiers::empty(),
            rail: Rail::default(),
            menu: false,
            picking: false,
            pressed: None,
            hover: None,
            moved: false,
            strip: Id::unique(),
            bounds: Cell::default(),
            closing: BTreeSet::new(),
            close_host: false,
            quit: false,
        }
    }

    pub(super) fn animating(&self) -> bool {
        self.rail.moving() && !(self.hold() && !self.rail.inside && self.rail.progress >= 1.0)
    }

    fn hold(&self) -> bool {
        self.pressed.is_some() || self.menu || self.picking
    }

    pub(super) fn frame(&mut self, now: Instant, animate: bool) {
        self.rail.advance(now, self.hold(), animate);
    }

    pub(super) fn contains_drop(&self, id: window::Id, x: f32, y: f32) -> bool {
        self.active == id && self.bounds.get().contains(iced::Point::new(x, y))
    }

    fn cycle(&self, back: bool) -> window::Id {
        let n = self.order.len();
        let i = self
            .order
            .iter()
            .position(|id| *id == self.active)
            .unwrap_or_default();
        self.order[(i + if back { n - 1 } else { 1 }) % n]
    }

    fn adjacent(&self, id: window::Id) -> Option<window::Id> {
        let i = self.order.iter().position(|other| *other == id)?;
        self.order
            .get(i + 1)
            .or_else(|| i.checked_sub(1).and_then(|j| self.order.get(j)))
            .copied()
    }

    fn reveal(&self, left: bool) -> Task<Message> {
        let i = self
            .order
            .iter()
            .position(|id| *id == self.active)
            .unwrap_or_default();
        let t = i as f32 / self.order.len().saturating_sub(1).max(1) as f32;
        operation::snap_to(
            self.strip.clone(),
            operation::RelativeOffset {
                x: Some(if left { 0.0 } else { t }),
                y: Some(if left { t } else { 0.0 }),
            },
        )
    }

    fn reorder(&mut self, from: window::Id, to: window::Id) {
        if let (Some(a), Some(b)) = (
            self.order.iter().position(|id| *id == from),
            self.order.iter().position(|id| *id == to),
        ) {
            self.order.remove(a);
            self.order.insert(b, from);
        }
    }

    fn cancel_close(&mut self, id: window::Id) {
        self.closing.remove(&id);
        self.close_host = false;
        self.quit = false;
    }
}

impl Window {
    pub(super) fn pdf(&self) -> Option<&PdfWindow> {
        match &self.content {
            Content::Document(document) => document.pdf.as_deref(),
            Content::Start => None,
        }
    }
}

impl Prev {
    pub(super) fn native_id(&self, id: window::Id) -> window::Id {
        self.tabs
            .as_ref()
            .filter(|tabs| tabs.order.contains(&id))
            .map_or(id, |tabs| tabs.host)
    }

    pub(super) fn active_id(&self, id: window::Id) -> window::Id {
        self.tabs
            .as_ref()
            .filter(|tabs| tabs.host == id)
            .map_or(id, |tabs| tabs.active)
    }

    pub(super) fn open_pdf_tab(&mut self, content: Content) -> (window::Id, Task<Message>) {
        let id = window::Id::unique();
        if let Some(tabs) = &mut self.tabs {
            let size = self.windows[&tabs.active].size;
            self.windows.insert(id, Window::new(content, size));
            tabs.order.push(id);
            tabs.close_host = false;
            tabs.quit = false;
            let host = tabs.host;
            let select = self.select_tab(id);
            #[cfg(windows)]
            let raise = super::activation::present(host);
            #[cfg(not(windows))]
            let raise = window::gain_focus(host);
            return (id, Task::batch([select, raise]));
        }
        let (host, window, opened) = Self::make_window(content);
        self.windows.insert(id, window);
        self.tabs = Some(Tabs::new(host, id));
        self.update_tab_width(id);
        #[cfg(windows)]
        let opened = opened.chain(super::activation::present(host));
        (id, opened)
    }

    pub(super) fn update_tab_width(&mut self, id: window::Id) {
        if let Some(window) = self.windows.get(&id) {
            let width = window.size.width
                - if self.settings.pdf_tabs_left {
                    RAIL
                } else {
                    0.0
                };
            if let Some(pdf) = self.pdf_mut(id) {
                pdf.set_tab_width(width.max(1.0));
            }
        }
    }

    pub(super) fn focus_document(&mut self, id: window::Id) -> Task<Message> {
        if let Some(tabs) = self.tabs.as_mut().filter(|tabs| tabs.order.contains(&id)) {
            tabs.cancel_close(id);
        }
        let host = self.native_id(id);
        #[cfg(windows)]
        if host != id {
            return Task::batch([self.select_tab(id), super::activation::present(host)]);
        }
        Task::batch([self.select_tab(id), tools::bring_forward(host)])
    }

    fn select_tab(&mut self, id: window::Id) -> Task<Message> {
        let Some(tabs) = self.tabs.as_mut().filter(|tabs| tabs.order.contains(&id)) else {
            return Task::none();
        };
        let old = tabs.active;
        tabs.menu = false;
        tabs.active = id;
        let reveal = tabs.reveal(self.settings.pdf_tabs_left);
        if old == id {
            return reveal;
        }
        let modifiers = tabs.modifiers;
        let scale = tabs.scale;
        let previous = self.windows.get_mut(&old).expect("selected PDF");
        let surface = previous.surface.take();
        let size = previous.size;
        let bar = previous.title_bar;
        let fullscreen = previous.fullscreen;
        previous.drag_hover = false;
        if let Some(pdf) = self.pdf_mut(old) {
            pdf.suspend_tab();
        }
        let window = self.windows.get_mut(&id).expect("open PDF");
        window.surface = surface;
        window.size = size;
        window.title_bar = bar;
        window.show_fullscreen(fullscreen);
        self.focused = Some(id);
        self.update_tab_width(id);
        let resume = self.with_pdf(id, |pdf| {
            pdf.set_modifiers(modifiers);
            pdf.set_pointer_inside(true);
            Task::batch([pdf.set_device_scale(scale), pdf.resume_tab()])
        });
        Task::batch([resume, reveal])
    }

    pub(super) fn tab_action(&mut self, id: window::Id, action: Action) -> Option<Task<Message>> {
        if action == Action::OpenTab {
            return Some(self.perform(id, Action::Open));
        }
        if action == Action::CloseHost {
            return Some(self.update_inner(Message::CloseRequested(self.native_id(id))));
        }
        let tabs = self.tabs.as_mut().filter(|tabs| tabs.active == id)?;
        match action {
            Action::NextTab | Action::PreviousTab => {
                let target = tabs.cycle(action == Action::PreviousTab);
                Some(self.select_tab(target))
            }
            Action::TabsTop | Action::TabsLeft => {
                self.settings.pdf_tabs_left = action == Action::TabsLeft;
                tabs.rail = Rail::default();
                tabs.menu = false;
                tabs.hover = None;
                let reveal = tabs.reveal(self.settings.pdf_tabs_left);
                self.update_tab_width(id);
                self.save_settings();
                #[cfg(target_os = "macos")]
                prev::menu_macos::set_position(self.settings.pdf_tabs_left);
                // Replacing the strip can remount the scrollables. Use the
                // same document offsets as when returning to a hidden tab.
                let restore = self.with_pdf(id, PdfWindow::resume_tab);
                Some(Task::batch([restore, reveal]))
            }
            Action::Escape if tabs.menu || tabs.rail.open || tabs.pressed.is_some() => {
                tabs.menu = false;
                tabs.pressed = None;
                tabs.rail = Rail::default();
                Some(Task::none())
            }
            _ => None,
        }
    }

    pub(super) fn tab_event(&mut self, event: Event) -> Task<Message> {
        let Some(tabs) = &mut self.tabs else {
            return Task::none();
        };
        let id = tabs.active;
        match event {
            Event::Press(target) => {
                tabs.pressed = Some(target);
                tabs.hover = Some(target);
                tabs.moved = false;
            }
            Event::Over(target) => {
                tabs.hover = Some(target);
                if tabs.pressed.is_some_and(|from| from != target) {
                    tabs.moved = true;
                }
            }
            Event::Out(target) => {
                if tabs.hover == Some(target) {
                    tabs.hover = None;
                }
            }
            Event::Close(target) => return self.close_pdf(target, false),
            Event::Hover(inside) => tabs.rail.hover(inside, Instant::now()),
            Event::View => tabs.menu = !tabs.menu,
            Event::Dismiss => tabs.menu = false,
            Event::Choose(action) => {
                tabs.menu = false;
                return self.shortcut(id, action);
            }
        }
        Task::none()
    }

    pub(super) fn finish_tab_drag(&mut self, id: window::Id) -> Option<Task<Message>> {
        let tabs = self.tabs.as_mut().filter(|tabs| tabs.active == id)?;
        let from = tabs.pressed.take()?;
        let Some(to) = tabs.hover else {
            return Some(Task::none());
        };
        if tabs.moved {
            tabs.reorder(from, to);
            return Some(tabs.reveal(self.settings.pdf_tabs_left));
        }
        Some(self.select_tab(from))
    }

    /// A close request never discards a live PDF. Keep its identity and
    /// writable handle until both the edit queue and save queue are empty.
    pub(super) fn close_pdf(&mut self, id: window::Id, quit: bool) -> Task<Message> {
        let Some(tabs) = &mut self.tabs else {
            return Task::none();
        };
        let ids = if tabs.host == id {
            tabs.close_host = true;
            tabs.quit |= quit;
            tabs.order.clone()
        } else if tabs.order.contains(&id) {
            vec![id]
        } else {
            return Task::none();
        };
        tabs.closing.extend(ids.iter().copied());
        let mut tasks = Vec::new();
        for id in ids {
            if let Some(pdf) = self.pdf_mut(id) {
                tasks.push(
                    pdf.prepare_tab_close()
                        .map(move |msg| Message::Pdf(id, msg)),
                );
            }
            tasks.push(self.continue_close(id, false));
        }
        Task::batch(tasks)
    }

    pub(super) fn continue_close(&mut self, id: window::Id, failed: bool) -> Task<Message> {
        let Some(tabs) = self.tabs.as_mut().filter(|tabs| tabs.closing.contains(&id)) else {
            return Task::none();
        };
        if failed {
            tabs.cancel_close(id);
            return self.focus_document(id);
        }
        let Some(pdf) = self.pdf_mut(id) else {
            return Task::none();
        };
        if pdf.pending_write() {
            return Task::none();
        }
        if let Some(save) = pdf.flush() {
            return save.map(move |msg| Message::Pdf(id, msg));
        }
        let tabs = self.tabs.as_ref().expect("closing tab");
        let select = if tabs.active == id
            && let Some(next) = tabs.adjacent(id)
        {
            self.select_tab(next)
        } else {
            Task::none()
        };
        self.window_gone(id);
        let mut window = self.windows.remove(&id).expect("closing document");
        let tabs = self.tabs.as_mut().expect("closing tab");
        tabs.closing.remove(&id);
        tabs.order.retain(|other| *other != id);
        if tabs.hover == Some(id) {
            tabs.hover = None;
        }
        if tabs.pressed == Some(id) {
            tabs.pressed = None;
        }
        if !tabs.order.is_empty() {
            return Task::batch([select, tabs.reveal(self.settings.pdf_tabs_left)]);
        }
        let tabs = self.tabs.take().expect("last tab");
        if tabs.quit {
            return self.quit_now();
        }
        if tabs.close_host {
            self.focused = None;
            return window::close(tabs.host);
        }
        // Closing the final tab leaves a start view in the same window.
        self.focused = Some(tabs.host);
        window.content = Content::Start;
        window.assistant = None;
        window.settings_open = false;
        window.notice = None;
        self.windows.insert(tabs.host, window);
        Task::none()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hover_ignores_crossings_and_reentry_cancels_collapse() {
        let mut rail = Rail::default();
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);
        rail.hover(true, start);
        rail.hover(false, at(40));
        rail.advance(at(99), false, false);
        assert_eq!(rail.width(800.0), RAIL);
        rail.hover(true, at(100));
        rail.advance(at(189), false, false);
        assert!(!rail.open);
        rail.advance(at(190), false, false);
        assert_eq!(rail.width(800.0), OPEN_RAIL);
        assert!(rail.width(300.0) <= 210.0);
        rail.hover(false, at(200));
        rail.hover(true, at(415));
        rail.advance(at(460), false, false);
        assert!(rail.open);
        rail.hover(false, at(500));
        rail.advance(at(740), true, false);
        assert!(rail.open);
        rail.advance(at(750), false, false);
        assert!(!rail.open);
    }

    #[test]
    fn reordering_keeps_selection_and_closing_prefers_the_right() {
        let [host, a, b, c] = std::array::from_fn(|_| window::Id::unique());
        let mut tabs = Tabs::new(host, a);
        tabs.order.extend([b, c]);
        assert_eq!(tabs.cycle(true), c);
        assert_eq!(tabs.cycle(false), b);
        tabs.reorder(c, a);
        assert_eq!(tabs.order, [c, a, b]);
        assert_eq!(tabs.active, a);
        assert_eq!(tabs.adjacent(a), Some(b));
        assert_eq!(tabs.adjacent(b), Some(a));
        tabs.closing.insert(a);
        tabs.close_host = true;
        tabs.quit = true;
        tabs.cancel_close(a);
        assert!(!tabs.close_host && !tabs.quit && !tabs.closing.contains(&a));
    }
}
