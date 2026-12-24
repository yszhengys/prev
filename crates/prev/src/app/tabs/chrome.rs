//! The rail occupies 54 logical pixels. Its wide state is an overlay
//! on a fixed viewport, so hovering never resizes a fitted page.

use iced::widget::scrollable::Direction;
use iced::widget::{
    button, column, container, keyed_column, mouse_area, opaque, row, scrollable, space, stack,
    text,
};
use iced::{Center, Color, Element, Fill, Shadow, Theme, Vector, border, mouse, window};
use prev::pdf::window::{self as pdf, PdfWindow, Sidebar};
use prev::ui::{self, Icon, component, icon, style};

use super::super::{Action, Content, Message, Prev};
use super::{Event, RAIL, Tabs};

fn tab(event: Event) -> Message {
    Message::Tab(event)
}

fn surface(theme: &Theme) -> container::Style {
    let p = theme.extended_palette();
    container::Style {
        background: Some(p.background.base.color.into()),
        text_color: Some(p.background.base.text),
        border: border::color(p.background.strong.color)
            .width(1)
            .rounded(12),
        shadow: Shadow {
            offset: Vector::new(0.0, 5.0),
            blur_radius: 18.0,
            color: Color::BLACK.scale_alpha(0.16),
        },
        ..Default::default()
    }
}

fn compact(name: &str, limit: usize) -> String {
    use unicode_segmentation::UnicodeSegmentation;
    let parts: Vec<_> = name.graphemes(true).collect();
    if parts.len() <= limit {
        return name.to_owned();
    }
    let tail = 5.min(limit / 3);
    format!(
        "{}…{}",
        parts[..limit - tail - 1].concat(),
        parts[parts.len() - tail..].concat()
    )
}

fn choice(label: &str, checked: bool, action: Action) -> Element<'_, Message> {
    button(
        row![
            text(if checked { "✓" } else { "" }).width(18),
            text(label).size(14),
        ]
        .align_y(Center)
        .spacing(4),
    )
    .width(Fill)
    .padding([7, 10])
    .style(button::text)
    .on_press(tab(Event::Choose(action)))
    .into()
}

impl Prev {
    pub(in crate::app) fn tabbed_view<'a>(
        &'a self,
        id: window::Id,
        pdf: &'a PdfWindow,
        side: Option<Element<'a, pdf::Message>>,
    ) -> Element<'a, Message> {
        let Some(tabs) = self
            .tabs
            .as_ref()
            .filter(|tabs| tabs.active == id && !pdf.in_slideshow())
        else {
            return pdf.view_with(side).map(move |msg| Message::Pdf(id, msg));
        };
        let left = self.settings.pdf_tabs_left;
        let top = (!left).then(|| {
            self.tab_strip(tabs, false)
                .map(|msg| pdf::Message::Side(ui::Outside::new(msg)))
        });
        let document = pdf
            .view_tabbed(side, top)
            .map(move |msg| Message::Pdf(id, msg));
        let doc = keyed_column([(id, document)]).width(Fill).height(Fill);
        let base = row![space().width(if left { RAIL } else { 0.0 }), doc].height(Fill);
        let mut body = stack![base];
        if left {
            body = body.push(self.tab_strip(tabs, true));
        }
        if tabs.menu {
            let list = column![
                choice(
                    "Thumbnails",
                    pdf.sidebar() == Some(Sidebar::Thumbnails),
                    Action::Thumbnails
                ),
                choice("Hide Sidebar", pdf.sidebar().is_none(), Action::HideSidebar),
                iced::widget::rule::horizontal(1),
                container(
                    text("Tab Position")
                        .size(12)
                        .style(style::on_surface_variant)
                )
                .padding([5, 10]),
                choice("Top", !left, Action::TabsTop),
                choice("Left", left, Action::TabsLeft),
                iced::widget::rule::horizontal(1),
                choice("Open PDFs…", false, Action::OpenTab)
            ]
            .spacing(2)
            .padding(6)
            .width(215);
            let dismiss =
                mouse_area(space().width(Fill).height(Fill)).on_press(tab(Event::Dismiss));
            let popup = container(opaque(container(list).style(surface))).padding(
                iced::Padding::new(0.0)
                    .left(if left { RAIL + 8.0 } else { 8.0 })
                    .top(46.0),
            );
            body = body.push(opaque(dismiss)).push(popup);
        }
        body.into()
    }

    fn tab_strip<'a>(&'a self, tabs: &'a Tabs, left: bool) -> Element<'a, Message> {
        let size = self.windows[&tabs.active].size;
        let width = tabs.rail.width(size.width);
        let names: Vec<_> = tabs.order.iter().map(|id| self.base_title(*id)).collect();
        let add = button(text("+").size(22).align_x(Center).width(26))
            .on_press(tab(Event::Choose(Action::OpenTab)))
            .style(button::text)
            .padding([0, 3]);
        let add = component::tip(add, "Open PDFs…".to_owned());
        let mut rows = iced::widget::Column::new().spacing(3);
        let mut strip = iced::widget::Row::new().spacing(4).align_y(Center);
        let top_width = ((size.width - 60.0) / names.len() as f32 - 4.0).clamp(136.0, 218.0);
        for (index, &id) in tabs.order.iter().enumerate() {
            let Content::Document(document) = &self.windows[&id].content else {
                continue;
            };
            let Some(pdf) = document.pdf.as_deref() else {
                continue;
            };
            let active = tabs.active == id;
            let hovered = tabs.hover == Some(id);
            let name = &names[index];
            let duplicate = names.iter().filter(|other| *other == name).nth(1).is_some();
            let folder = document.path.parent().and_then(|path| path.file_name());
            let stem = document
                .path
                .file_stem()
                .unwrap_or_default()
                .to_string_lossy();
            let label = if duplicate && let Some(folder) = folder {
                format!("{} / {stem}", folder.to_string_lossy())
            } else {
                stem.to_string()
            };
            let status = if tabs.closing.contains(&id) {
                "Saving…".to_owned()
            } else if let (Some((page, count)), Some(zoom)) = (pdf.tab_page(), pdf.zoom()) {
                format!("Page {page} of {count}   ·   {:.0}%", zoom * 100.0)
            } else {
                name.clone()
            };
            let item_width = if left { width - 10.0 } else { top_width };
            let show_title = !left || width > 140.0;
            let height = if left { 46.0 } else { 31.0 };
            let badge: Element<'a, Message> = if left {
                let number = if pdf.modified() {
                    "•".to_owned()
                } else {
                    (index + 1).to_string()
                };
                let page = container(text(number).size(11).align_x(Center))
                    .width(21)
                    .height(26)
                    .align_y(Center)
                    .style(move |theme: &Theme| {
                        let p = theme.extended_palette();
                        container::Style {
                            border: border::rounded(4).width(1).color(if active {
                                p.primary.base.color
                            } else {
                                p.background.strong.color
                            }),
                            background: Some(
                                if active {
                                    p.primary.base.color
                                } else {
                                    p.background.base.color
                                }
                                .into(),
                            ),
                            text_color: Some(if active {
                                p.primary.base.text
                            } else {
                                p.background.base.text
                            }),
                            ..Default::default()
                        }
                    });
                container(page)
                    .width(42)
                    .height(height)
                    .align_x(Center)
                    .align_y(Center)
                    .into()
            } else if pdf.modified() {
                container(text("•").align_x(Center)).width(24).into()
            } else {
                container(icon::icon(Icon::Draft, 15))
                    .width(24)
                    .align_x(Center)
                    .into()
            };
            let mut title = row![badge].width(Fill).height(height).align_y(Center);
            if show_title {
                let limit = ((item_width - if left { 76.0 } else { 57.0 }) / 7.5).max(6.0) as usize;
                let mut info = column![
                    text(compact(&label, limit))
                        .size(13)
                        .wrapping(text::Wrapping::None)
                ]
                .spacing(2)
                .width(Fill);
                if left {
                    info = info.push(
                        text(status)
                            .size(11)
                            .style(style::on_surface_variant)
                            .wrapping(text::Wrapping::None),
                    );
                }
                title = title.push(container(info).width(Fill).clip(true));
            }
            let target = mouse_area(container(title).width(Fill).height(height))
                .interaction(mouse::Interaction::Pointer)
                .on_press(tab(Event::Press(id)));
            let mut item = row![target]
                .align_y(Center)
                .width(item_width)
                .height(height);
            if show_title {
                let close = button(icon::icon(Icon::Close, 14))
                    .padding(4)
                    .style(button::text)
                    .on_press(tab(Event::Close(id)));
                item = item
                    .push(component::tip(close, "Close Tab".to_owned()))
                    .push(space().width(3));
            }
            let tile = container(item).style(move |theme: &Theme| {
                let p = theme.extended_palette();
                let bg = if active {
                    p.background.base.color
                } else if hovered {
                    p.primary.weak.color.scale_alpha(0.42)
                } else {
                    Color::TRANSPARENT
                };
                let dragged = hovered && tabs.pressed.is_some() && tabs.moved;
                container::Style {
                    background: Some(bg.into()),
                    border: border::rounded(8).width(1).color(if dragged {
                        p.primary.base.color
                    } else if active {
                        p.primary.base.color.scale_alpha(0.35)
                    } else {
                        Color::TRANSPARENT
                    }),
                    ..Default::default()
                }
            });
            let tile = mouse_area(tile)
                .on_middle_press(tab(Event::Close(id)))
                .on_right_press(tab(Event::View))
                .on_enter(tab(Event::Over(id)))
                .on_exit(tab(Event::Out(id)));
            let tile: Element<'a, Message> = if show_title && (duplicate || label.len() > 18) {
                component::tip(tile, document.path.display().to_string())
            } else {
                tile.into()
            };
            if left {
                rows = rows.push(tile)
            } else {
                strip = strip.push(tile)
            }
        }
        let bar: Element<'a, Message> = if left {
            let scroll = scrollable(rows)
                .id(tabs.strip.clone())
                .direction(Direction::Vertical(component::thin_scrollbar()))
                .width(Fill)
                .height(Fill)
                .style(style::scrollbar);
            let panel = column![scroll, container(add).width(42).align_x(Center)]
                .spacing(6)
                .padding(5)
                .width(width)
                .height(Fill);
            let rail = container(panel).style(move |theme: &Theme| {
                let mut rail = style::chrome(theme);
                if width > RAIL {
                    rail.shadow = Shadow {
                        color: Color::BLACK.scale_alpha(0.12),
                        offset: Vector::new(5.0, 1.0),
                        blur_radius: 16.0,
                    };
                }
                rail
            });
            mouse_area(rail)
                .on_enter(tab(Event::Hover(true)))
                .on_exit(tab(Event::Hover(false)))
                .on_right_press(tab(Event::View))
                .into()
        } else {
            let scroll = scrollable(strip)
                .id(tabs.strip.clone())
                .direction(Direction::Horizontal(component::thin_scrollbar()))
                .style(style::scrollbar)
                .width(Fill)
                .height(34);
            let bar = row![scroll, add]
                .spacing(5)
                .align_y(Center)
                .padding([3, 7])
                .width(Fill);
            mouse_area(container(bar).style(style::chrome))
                .on_right_press(tab(Event::View))
                .into()
        };
        ui::probe::probe(opaque(bar), &tabs.bounds)
    }
}
