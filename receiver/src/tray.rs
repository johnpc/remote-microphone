//! Optional system-tray front end: a status line, Pause/Resume and Quit.
//!
//! The receiver loop runs on a worker thread and publishes its status text;
//! the tray event loop owns the main thread (required on macOS and Windows).

#[cfg(feature = "tray")]
pub mod ui {
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Arc, Mutex};
    use std::time::Duration;
    use tao::event::Event;
    use tao::event_loop::{ControlFlow, EventLoopBuilder};
    use tray_icon::menu::{Menu, MenuEvent, MenuItem, PredefinedMenuItem};
    use tray_icon::{Icon, TrayIconBuilder};

    /// Shared with the receiver thread.
    #[derive(Default)]
    pub struct TrayState {
        pub status: Mutex<String>,
        pub paused: AtomicBool,
        pub quit: AtomicBool,
    }

    /// 16×16 microphone-ish icon (blue square with a white bar), generated so no asset file is needed.
    fn icon() -> Icon {
        let (w, h) = (16u32, 16u32);
        let mut rgba = Vec::with_capacity((w * h * 4) as usize);
        for y in 0..h {
            for x in 0..w {
                let bar = (6..=9).contains(&x) && (2..=10).contains(&y);
                let base = (5..=10).contains(&x) && (12..=13).contains(&y);
                if bar || base {
                    rgba.extend_from_slice(&[255, 255, 255, 255]);
                } else {
                    rgba.extend_from_slice(&[0, 110, 250, 255]);
                }
            }
        }
        Icon::from_rgba(rgba, w, h).expect("icon")
    }

    /// Runs the tray on the current (main) thread until Quit.
    pub fn run(state: Arc<TrayState>) {
        let event_loop = EventLoopBuilder::new().build();
        let menu = Menu::new();
        let status_item = MenuItem::new("Starting…", false, None);
        let pause_item = MenuItem::new("Pause", true, None);
        let quit_item = MenuItem::new("Quit Remote Mic receiver", true, None);
        let _ = menu.append_items(&[
            &status_item,
            &PredefinedMenuItem::separator(),
            &pause_item,
            &quit_item,
        ]);
        let _tray = TrayIconBuilder::new()
            .with_menu(Box::new(menu))
            .with_tooltip("Remote Mic receiver")
            .with_icon(icon())
            .build()
            .expect("tray icon");
        let menu_rx = MenuEvent::receiver();
        event_loop.run(move |event, _, control_flow| {
            *control_flow =
                ControlFlow::WaitUntil(std::time::Instant::now() + Duration::from_millis(500));
            if let Ok(e) = menu_rx.try_recv() {
                if e.id == quit_item.id() {
                    state.quit.store(true, Ordering::Relaxed);
                    *control_flow = ControlFlow::Exit;
                } else if e.id == pause_item.id() {
                    let paused = !state.paused.load(Ordering::Relaxed);
                    state.paused.store(paused, Ordering::Relaxed);
                    pause_item.set_text(if paused { "Resume" } else { "Pause" });
                }
            }
            if let Event::NewEvents(_) = event {
                status_item.set_text(state.status.lock().unwrap().clone());
            }
        });
    }
}
