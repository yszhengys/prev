//! Present the native host for a file request, even when no new window
//! is created. All HWND operations run on the UI thread inside window::run.

use std::time::{Duration, Instant};

use iced::{Task, window};
use windows_sys::Win32::Foundation::HWND;
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{
    GetLastInputInfo, IsWindowEnabled, LASTINPUTINFO,
};
use windows_sys::Win32::UI::WindowsAndMessaging::{
    GetForegroundWindow, GetLastActivePopup, GetWindowThreadProcessId, IsIconic, IsWindowVisible,
    SW_RESTORE, SW_SHOW, SetForegroundWindow, ShowWindow,
};

use super::Message;

const SETTLE: Duration = Duration::from_millis(240);
const EXPIRES: Duration = Duration::from_millis(750);

#[derive(Clone, Copy)]
struct Handoff {
    caller: u32,
    last_input: u32,
    started: Instant,
}

pub(super) fn present(id: window::Id) -> Task<Message> {
    window::run(id, activate).then(move |handoff| {
        let Some(handoff) = handoff else {
            return Task::none();
        };
        // Some callers reactivate their document window while dismissing
        // their Open With menu. Check once, without blocking the UI.
        Task::perform(futures_timer::Delay::new(SETTLE), move |_| handoff)
            .then(move |ticket| window::run(id, move |window| follow_up(window, ticket)))
            .then(move |denied| {
                if denied {
                    window::request_user_attention(id, Some(window::UserAttention::Informational))
                } else {
                    Task::none()
                }
            })
    })
}

#[allow(unsafe_code)]
fn foreground_pid() -> Option<u32> {
    let mut pid = 0;
    // SAFETY: pid is writable for this call. A disappearing window is fine.
    unsafe {
        let foreground = GetForegroundWindow();
        if !foreground.is_null() {
            GetWindowThreadProcessId(foreground, &mut pid);
        }
    }
    (pid != 0).then_some(pid)
}

#[allow(unsafe_code)]
fn last_input() -> Option<u32> {
    let mut input = LASTINPUTINFO {
        cbSize: size_of::<LASTINPUTINFO>() as u32,
        dwTime: 0,
    };
    // SAFETY: the structure is initialized with the size expected by User32.
    (unsafe { GetLastInputInfo(&mut input) } != 0).then_some(input.dwTime)
}

#[allow(unsafe_code)]
fn activate(window: &dyn window::Window) -> Option<Handoff> {
    let host = super::native_surface(window)? as HWND;
    let caller = foreground_pid();
    let input = last_input();
    // SAFETY: iced lends us this live Win32 window for the callback. Never
    // retain its handle, and leave an existing modal dialog in charge.
    unsafe {
        if IsIconic(host) != 0 {
            ShowWindow(host, SW_RESTORE);
        } else if IsWindowVisible(host) == 0 {
            ShowWindow(host, SW_SHOW);
        }
        if IsWindowEnabled(host) == 0 {
            let popup = GetLastActivePopup(host);
            if !popup.is_null() && popup != host && IsWindowVisible(popup) != 0 {
                SetForegroundWindow(popup);
            }
            return None;
        }
        if GetForegroundWindow() != host {
            SetForegroundWindow(host);
        }
    }
    Some(Handoff {
        caller: caller.filter(|pid| *pid != std::process::id())?,
        last_input: input?,
        started: Instant::now(),
    })
}

impl Handoff {
    fn still_pending(self, foreground: Option<u32>, input: Option<u32>, now: Instant) -> bool {
        foreground == Some(self.caller)
            && input == Some(self.last_input)
            && now.saturating_duration_since(self.started) < EXPIRES
    }
}

#[allow(unsafe_code)]
fn follow_up(window: &dyn window::Window, handoff: Handoff) -> bool {
    let Some(raw) = super::native_surface(window) else {
        return false;
    };
    if !handoff.still_pending(foreground_pid(), last_input(), Instant::now()) {
        return false;
    }
    let host = raw as HWND;
    // SAFETY: re-resolve the host through iced. A later minimize, dialog,
    // new input or a change to any other application cancels the retry.
    unsafe {
        IsIconic(host) == 0
            && IsWindowVisible(host) != 0
            && IsWindowEnabled(host) != 0
            && SetForegroundWindow(host) == 0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_retry_a_brief_return_to_the_caller_without_new_input() {
        let started = Instant::now();
        let handoff = Handoff {
            caller: 42,
            last_input: 101,
            started,
        };
        let check = started + SETTLE;
        assert!(handoff.still_pending(Some(42), Some(101), check));
        assert!(!handoff.still_pending(Some(43), Some(101), check));
        assert!(!handoff.still_pending(Some(42), Some(102), check));
        assert!(!handoff.still_pending(None, Some(101), check));
        assert!(!handoff.still_pending(Some(42), None, check));
        assert!(!handoff.still_pending(Some(42), Some(101), started + EXPIRES));
    }
}
