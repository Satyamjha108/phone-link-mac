#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use phone_link_win::app::PhoneLinkWinApp;

fn main() -> eframe::Result<()> {
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_inner_size([1060.0, 680.0])
            .with_min_inner_size([840.0, 560.0])
            .with_title("Phone Link for Windows (Beta)"),
        ..Default::default()
    };

    eframe::run_native(
        "Phone Link for Windows (Beta)",
        options,
        Box::new(|cc| Ok(Box::new(PhoneLinkWinApp::new(cc)))),
    )
}
