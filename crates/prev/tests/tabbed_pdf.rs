//! Concurrent PDF tabs use real MuPDF workers with real temporary files.
//! Drive the same messages as the GUI, ignoring widget-only operations.

use std::path::Path;

use iced::Task;
use iced::futures::{StreamExt, executor::block_on};
use iced_runtime::{Action, task::into_stream};
use prev::pdf::viewer::{PdfMessage, editing::EditMessage};
use prev::pdf::window::{Message, PdfWindow, Sidebar};
use prev::shortcuts;

fn fixture(path: &Path) {
    let objects = [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Count 2 /Kids [3 0 R 4 0 R] >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] /Resources << >> >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] /Resources << >> >>",
    ];
    let mut pdf = "%PDF-1.5\n".to_owned();
    let mut xref = "xref\n0 5\n0000000000 65535 f \n".to_owned();
    for (i, object) in objects.iter().enumerate() {
        xref.push_str(&format!("{:010} 00000 n \n", pdf.len()));
        pdf.push_str(&format!("{} 0 obj\n{object}\nendobj\n", i + 1));
    }
    let offset = pdf.len();
    pdf.push_str(&format!(
        "{xref}trailer\n<< /Root 1 0 R /Size 5 >>\nstartxref\n{offset}\n%%EOF\n"
    ));
    std::fs::write(path, pdf).unwrap();
}

fn receive(task: Task<Message>) -> Message {
    block_on(async {
        let mut stream = into_stream(task).expect("worker reply");
        while let Some(action) = stream.next().await {
            if let Action::Output(msg) = action {
                return msg;
            }
        }
        panic!("worker stopped without replying");
    })
}

fn open(path: &Path) -> PdfWindow {
    let (mut pdf, task) = PdfWindow::open(path.to_owned());
    let _ = pdf.update(receive(task));
    assert_eq!(pdf.tab_page(), Some((1, 2)));
    pdf
}

fn add(pdf: &mut PdfWindow, label: &str) -> Task<Message> {
    pdf.update(Message::Viewer(PdfMessage::Editing(
        EditMessage::PasteText(label.to_owned(), None),
    )))
}

fn finish(pdf: &mut PdfWindow) {
    let save = pdf.flush().expect("pending changes");
    assert!(pdf.flush().is_none(), "duplicate save");
    let result = receive(save);
    assert!(matches!(result, Message::Saved(_, Ok(()))), "{result:?}");
    let _ = pdf.update(result);
    assert!(!pdf.modified());
    assert!(!pdf.pending_write());
}

fn notes(path: &Path) -> Vec<String> {
    let pdf = open(path);
    block_on(pdf.document().unwrap().markup(0))
        .unwrap()
        .unwrap()
        .annotations
        .into_iter()
        .map(|a| a.contents)
        .collect()
}

#[test]
fn edits_and_navigation_survive_switching_and_out_of_order_replies() {
    let folder = tempfile::tempdir().unwrap();
    let first = folder.path().join("A.pdf");
    let second = folder.path().join("B.pdf");
    fixture(&first);
    fixture(&second);
    let mut a = open(&first);
    let mut b = open(&second);
    let _ = a.zoom_to(1.5);
    let _ = a.shortcut(shortcuts::Action::Thumbnails);
    let task_a = add(&mut a, "Alpha");
    assert!(a.pending_write());
    assert!(a.flush().is_none());
    a.suspend_tab();
    let _ = b.resume_tab();
    assert_eq!(b.sidebar(), None);
    let task_b = add(&mut b, "Beta");
    let _ = b.update(receive(task_b));
    let _ = a.update(receive(task_a));
    assert_eq!(a.edits(), 1);
    assert_eq!(b.edits(), 1);
    finish(&mut b);
    b.suspend_tab();
    let _ = a.resume_tab();
    assert_eq!(a.sidebar(), Some(Sidebar::Thumbnails));
    assert!((a.zoom().unwrap() - 1.5).abs() < 1e-5);
    let _ = a.shortcut(shortcuts::Action::Thumbnails);
    assert_eq!(a.sidebar(), None);
    finish(&mut a);
    drop((a, b));
    assert_eq!(notes(&first), ["Alpha"]);
    assert_eq!(notes(&second), ["Beta"]);
}

#[test]
fn save_failure_is_retryable_and_newer_edits_survive_old_acknowledgements() {
    let folder = tempfile::tempdir().unwrap();
    let path = folder.path().join("Changes.pdf");
    fixture(&path);
    let mut pdf = open(&path);
    let first = receive(add(&mut pdf, "One"));
    let _ = pdf.update(first);
    // Simulate an I/O error at the save acknowledgement boundary.
    let attempt = receive(pdf.flush().unwrap());
    assert!(matches!(attempt, Message::Saved(_, Ok(()))));
    let failed = Message::Saved(pdf.edits(), Err("Write blocked".into()));
    assert!(PdfWindow::write_failed(&failed));
    let _ = pdf.update(failed);
    assert!(pdf.notice().is_some());
    assert!(pdf.modified());
    let retry = pdf.flush().unwrap();
    let second = receive(add(&mut pdf, "Two"));
    let _ = pdf.update(second);
    let newer = pdf.update(receive(retry));
    assert!(pdf.modified());
    assert!(pdf.pending_write());
    let _ = pdf.update(receive(newer));
    assert!(!pdf.modified());
    drop(pdf);
    let mut contents = notes(&path);
    contents.sort();
    assert_eq!(contents, ["One", "Two"]);
}
