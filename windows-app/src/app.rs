use crate::protocol::*;
use crate::server::{ConnectionState, PhoneLinkBackend};
use base64::{engine::general_purpose::STANDARD as B64, Engine as _};
use eframe::egui;
use qrcode::QrCode;
use std::collections::BTreeMap;
use std::sync::atomic::Ordering;
use std::sync::Arc;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Tab {
    Overview,
    Notifications,
    PhoneScreen,
    Messages,
    Dialer,
    Contacts,
    Photos,
    FileExplorer,
    FilesTools,
    PairPrivacy,
}

impl Tab {
    fn all() -> &'static [Tab] {
        &[
            Tab::Overview,
            Tab::Notifications,
            Tab::PhoneScreen,
            Tab::Messages,
            Tab::Dialer,
            Tab::Contacts,
            Tab::Photos,
            Tab::FileExplorer,
            Tab::FilesTools,
            Tab::PairPrivacy,
        ]
    }

    fn label(&self) -> &'static str {
        match self {
            Tab::Overview => "Overview",
            Tab::Notifications => "Notifications",
            Tab::PhoneScreen => "Phone Screen",
            Tab::Messages => "Messages",
            Tab::Dialer => "Dialer & Calls",
            Tab::Contacts => "Contacts",
            Tab::Photos => "Photos",
            Tab::FileExplorer => "File Explorer",
            Tab::FilesTools => "Files & Tools",
            Tab::PairPrivacy => "Pair & Privacy",
        }
    }
}

pub struct PhoneLinkWinApp {
    backend: Arc<PhoneLinkBackend>,
    selected_tab: Tab,
    selected_thread: Option<String>,
    sms_draft: String,
    dial_number: String,
    contact_search: String,
    screen_texture: Option<egui::TextureHandle>,
    last_screen_len: usize,
    qr_texture: Option<egui::TextureHandle>,
    last_qr_payload: String,
    photo_textures: BTreeMap<String, egui::TextureHandle>,
    drag_start_norm: Option<(f64, f64)>,
}

impl PhoneLinkWinApp {
    pub fn new(cc: &eframe::CreationContext<'_>) -> Self {
        let mut visuals = egui::Visuals::dark();
        visuals.panel_fill = egui::Color32::from_rgb(13, 18, 32);
        visuals.window_fill = egui::Color32::from_rgb(17, 24, 42);
        visuals.widgets.noninteractive.bg_fill = egui::Color32::from_rgb(20, 28, 48);
        visuals.widgets.inactive.bg_fill = egui::Color32::from_rgb(30, 41, 59);
        cc.egui_ctx.set_visuals(visuals);

        let backend = Arc::new(PhoneLinkBackend::new());
        backend.start_all();

        Self {
            backend,
            selected_tab: Tab::Overview,
            selected_thread: None,
            sms_draft: String::new(),
            dial_number: String::new(),
            contact_search: String::new(),
            screen_texture: None,
            last_screen_len: 0,
            qr_texture: None,
            last_qr_payload: String::new(),
            photo_textures: BTreeMap::new(),
            drag_start_norm: None,
        }
    }

    fn ensure_qr_texture(&mut self, ctx: &egui::Context, payload: &str) {
        if self.last_qr_payload == payload && self.qr_texture.is_some() {
            return;
        }
        if let Ok(code) = QrCode::new(payload.as_bytes()) {
            let img = code.render::<image::Luma<u8>>().min_dimensions(180, 180).build();
            let size = [img.width() as usize, img.height() as usize];
            let pixels: Vec<egui::Color32> = img
                .pixels()
                .map(|p| {
                    let v = p[0];
                    egui::Color32::from_rgb(v, v, v)
                })
                .collect();
            let color_img = egui::ColorImage { size, pixels };
            self.qr_texture = Some(ctx.load_texture("pair_qr", color_img, egui::TextureOptions::NEAREST));
            self.last_qr_payload = payload.to_string();
        }
    }
}

impl eframe::App for PhoneLinkWinApp {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        ctx.request_repaint_after(std::time::Duration::from_millis(80));

        let (
            conn_state,
            local_ip,
            port,
            pin,
            battery,
            charging,
            active_call,
            qr_payload,
            privacy_lock,
            is_ringing,
            is_mic_muted,
            screen_jpeg,
            is_screen_active,
        ) = {
            let st = self.backend.state.lock().unwrap();
            (
                st.connection_state.clone(),
                st.local_ip.clone(),
                st.listening_port,
                st.pairing_pin.clone(),
                st.battery_level,
                st.is_charging,
                st.active_call.clone(),
                st.qr_payload(),
                st.privacy_hide_previews,
                st.is_ringing_phone,
                st.is_mic_muted,
                st.latest_screen_jpeg.clone(),
                st.is_screen_mirror_active,
            )
        };

        self.ensure_qr_texture(ctx, &qr_payload);

        // Left Sidebar
        egui::SidePanel::left("sidebar")
            .exact_width(220.0)
            .show(ctx, |ui| {
                ui.add_space(8.0);
                egui::Frame::none()
                    .fill(egui::Color32::from_rgba_unmultiplied(255, 255, 255, 14))
                    .rounding(10.0)
                    .inner_margin(10.0)
                    .show(ui, |ui| {
                        let (dot_color, title) = match &conn_state {
                            ConnectionState::Connected(name) => (egui::Color32::GREEN, name.as_str()),
                            ConnectionState::Listening => (egui::Color32::from_rgb(245, 158, 11), "Waiting for Phone"),
                            ConnectionState::Rejected(_) => (egui::Color32::RED, "PIN Rejected"),
                        };
                        ui.horizontal(|ui| {
                            ui.colored_label(dot_color, "●");
                            ui.strong(title);
                        });
                        if let Some(bat) = battery {
                            let chg = if charging { " (Charging)" } else { "" };
                            ui.small(format!("Battery: {}%{}", bat, chg));
                        } else {
                            ui.small(format!("Wi-Fi Port {}", port));
                        }
                    });

                ui.add_space(10.0);
                for tab in Tab::all() {
                    let selected = self.selected_tab == *tab;
                    if ui.selectable_label(selected, tab.label()).clicked() {
                        self.selected_tab = *tab;
                    }
                }

                ui.with_layout(egui::Layout::bottom_up(egui::Align::LEFT), |ui| {
                    ui.add_space(6.0);
                    ui.small("Admin: Satyam Kumar • v1.0 (Beta)");
                    let mut p_lock = privacy_lock;
                    if ui.checkbox(&mut p_lock, "Privacy Lock").changed() {
                        self.backend.state.lock().unwrap().privacy_hide_previews = p_lock;
                    }
                });
            });

        // Main Panel
        egui::CentralPanel::default().show(ctx, |ui| {
            // Top Bar
            ui.horizontal(|ui| {
                ui.heading(self.selected_tab.label());
                ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                    let ring_label = if is_ringing { "Stop Ring" } else { "Find Phone" };
                    if ui.button(ring_label).clicked() {
                        let next = !is_ringing;
                        self.backend.state.lock().unwrap().is_ringing_phone = next;
                        self.backend.send_command("ring_phone", RingPhonePayload { active: next });
                    }
                    ui.label(format!("PIN: {}", pin));
                    ui.label(format!("IP: {}:{}", local_ip, port));
                });
            });
            ui.separator();

            // Active Call Banner
            if let Some(call) = &active_call {
                egui::Frame::none()
                    .fill(egui::Color32::from_rgb(22, 101, 52))
                    .rounding(10.0)
                    .inner_margin(10.0)
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            ui.strong(format!("Call ({}) : {}", call.state, call.display_caller()));
                            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                                if ui.button("End").clicked() {
                                    self.backend.send_command(
                                        "call_action",
                                        CallActionPayload { call_id: call.id.clone(), action: "end".into() },
                                    );
                                }
                                if call.state == "ringing" && ui.button("Answer").clicked() {
                                    self.backend.send_command(
                                        "call_action",
                                        CallActionPayload { call_id: call.id.clone(), action: "answer".into() },
                                    );
                                }
                                let mute_txt = if is_mic_muted { "Unmute Mic" } else { "Mute Mic" };
                                if ui.button(mute_txt).clicked() {
                                    let next = !is_mic_muted;
                                    self.backend.state.lock().unwrap().is_mic_muted = next;
                                    self.backend.audio.mic_muted.store(next, Ordering::SeqCst);
                                }
                            });
                        });
                    });
                ui.add_space(6.0);
            }

            match self.selected_tab {
                Tab::Overview => self.render_overview(ui, &local_ip, port, &pin),
                Tab::Notifications => self.render_notifications(ui),
                Tab::PhoneScreen => self.render_phone_screen(ctx, ui, screen_jpeg.as_deref(), is_screen_active),
                Tab::Messages => self.render_messages(ui),
                Tab::Dialer => self.render_dialer(ui),
                Tab::Contacts => self.render_contacts(ui),
                Tab::Photos => self.render_photos(ctx, ui),
                Tab::FileExplorer => self.render_file_explorer(ui),
                Tab::FilesTools => self.render_files_tools(ui),
                Tab::PairPrivacy => self.render_pair_privacy(ui, &local_ip, port, &pin),
            }
        });
    }
}

impl PhoneLinkWinApp {
    fn render_overview(&mut self, ui: &mut egui::Ui, ip: &str, port: u16, pin: &str) {
        let (notifs, sms, otps, calls) = {
            let st = self.backend.state.lock().unwrap();
            (st.notifications.len(), st.sms_messages.len(), st.otp_history.len(), st.call_history.len())
        };
        ui.horizontal_wrapped(|ui| {
            for (title, val) in [
                ("Notifications", notifs.to_string()),
                ("Messages", sms.to_string()),
                ("Calls", calls.to_string()),
                ("OTPs Copied", otps.to_string()),
            ] {
                egui::Frame::none()
                    .fill(egui::Color32::from_rgb(24, 34, 56))
                    .rounding(10.0)
                    .inner_margin(14.0)
                    .show(ui, |ui| {
                        ui.set_min_width(140.0);
                        ui.small(title);
                        ui.heading(val);
                    });
            }
        });
        ui.add_space(12.0);
        ui.horizontal(|ui| {
            if let Some(tex) = &self.qr_texture {
                ui.image((tex.id(), egui::vec2(160.0, 160.0)));
            }
            ui.vertical(|ui| {
                ui.strong("Connect Android Companion");
                ui.label(format!("Host IP: {}", ip));
                ui.label(format!("Port: {}", port));
                ui.label(format!("6-Digit PIN: {}", pin));
                ui.small("Enter these details in Phone Link Companion on Android.");
            });
        });
    }

    fn render_notifications(&mut self, ui: &mut egui::Ui) {
        let notifs = self.backend.state.lock().unwrap().notifications.clone();
        if notifs.is_empty() {
            ui.label("No notifications yet.");
            return;
        }
        egui::ScrollArea::vertical().show(ui, |ui| {
            for n in notifs {
                egui::Frame::none()
                    .fill(egui::Color32::from_rgb(22, 31, 51))
                    .rounding(8.0)
                    .inner_margin(10.0)
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            ui.vertical(|ui| {
                                ui.strong(format!("{} — {}", n.app_name, n.title));
                                ui.label(&n.text);
                            });
                            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                                if ui.button("Dismiss").clicked() {
                                    self.backend.send_command("dismiss_notification", DismissNotificationPayload { id: n.id.clone() });
                                    self.backend.state.lock().unwrap().notifications.retain(|x| x.id != n.id);
                                }
                            });
                        });
                    });
                ui.add_space(4.0);
            }
        });
    }

    fn render_phone_screen(&mut self, ctx: &egui::Context, ui: &mut egui::Ui, jpeg: Option<&[u8]>, active: bool) {
        ui.horizontal(|ui| {
            ui.label(if active { "Live Screen Mirroring Active" } else { "Start 'Cast Phone Screen' on Android to view & control" });
            if active && ui.button("Stop Mirror").clicked() {
                self.backend.send_command("screen_mirror_control", AudioControlPayload { enabled: false });
                let mut st = self.backend.state.lock().unwrap();
                st.is_screen_mirror_active = false;
                st.latest_screen_jpeg = None;
            }
        });
        ui.add_space(6.0);
        if let Some(bytes) = jpeg {
            if bytes.len() != self.last_screen_len {
                if let Ok(img) = image::load_from_memory(bytes) {
                    let rgba = img.to_rgba8();
                    let size = [rgba.width() as usize, rgba.height() as usize];
                    let color_img = egui::ColorImage::from_rgba_unmultiplied(size, rgba.as_raw());
                    self.screen_texture = Some(ctx.load_texture("phone_screen", color_img, egui::TextureOptions::LINEAR));
                    self.last_screen_len = bytes.len();
                }
            }
        }
        if let Some(tex) = &self.screen_texture {
            let avail = ui.available_size();
            let tex_sz = tex.size_vec2();
            let scale = ((avail.y - 45.0) / tex_sz.y.max(1.0)).min(avail.x / tex_sz.x.max(1.0)).min(1.0);
            let disp = tex_sz * scale;
            let resp = ui.add(egui::Image::new((tex.id(), disp)).sense(egui::Sense::click_and_drag()));
            let rect = resp.rect;
            if resp.drag_started() {
                if let Some(p) = resp.interact_pointer_pos() {
                    let x = ((p.x - rect.left()) / rect.width()).clamp(0.0, 1.0) as f64;
                    let y = ((p.y - rect.top()) / rect.height()).clamp(0.0, 1.0) as f64;
                    self.drag_start_norm = Some((x, y));
                }
            }
            if resp.drag_stopped() {
                if let (Some((x1, y1)), Some(p)) = (self.drag_start_norm.take(), resp.interact_pointer_pos()) {
                    let x2 = ((p.x - rect.left()) / rect.width()).clamp(0.0, 1.0) as f64;
                    let y2 = ((p.y - rect.top()) / rect.height()).clamp(0.0, 1.0) as f64;
                    let dist = ((x2 - x1).powi(2) + (y2 - y1).powi(2)).sqrt();
                    if dist > 0.03 {
                        self.backend.send_command("screen_touch", ScreenTouchPayload { action: "swipe".into(), x1, y1, x2: Some(x2), y2: Some(y2) });
                    } else {
                        self.backend.send_command("screen_touch", ScreenTouchPayload { action: "tap".into(), x1, y1, x2: None, y2: None });
                    }
                }
            } else if resp.clicked() {
                if let Some(p) = resp.interact_pointer_pos() {
                    let x = ((p.x - rect.left()) / rect.width()).clamp(0.0, 1.0) as f64;
                    let y = ((p.y - rect.top()) / rect.height()).clamp(0.0, 1.0) as f64;
                    self.backend.send_command("screen_touch", ScreenTouchPayload { action: "tap".into(), x1: x, y1: y, x2: None, y2: None });
                }
            }
        }
        ui.horizontal(|ui| {
            for (lbl, act) in [("Back", "back"), ("Home", "home"), ("Recents", "recents")] {
                if ui.button(lbl).clicked() {
                    self.backend.send_command("screen_nav", ScreenNavPayload { action: act.into() });
                }
            }
        });
    }

    fn render_messages(&mut self, ui: &mut egui::Ui) {
        let messages = self.backend.state.lock().unwrap().sms_messages.clone();
        let mut threads: BTreeMap<String, Vec<SmsItemPayload>> = BTreeMap::new();
        for m in messages {
            threads.entry(normalize_digits(&m.phone_number)).or_default().push(m);
        }
        ui.columns(2, |cols| {
            cols[0].horizontal(|ui| {
                ui.strong("Conversations");
                if ui.button("Refresh").clicked() {
                    self.backend.send_command("request_sms_history", RequestSmsHistoryPayload { limit: 200 });
                }
            });
            egui::ScrollArea::vertical().id_salt("sms_threads").show(&mut cols[0], |ui| {
                for (key, list) in &threads {
                    let title = list.last().map(|m| m.display_sender()).unwrap_or_else(|| key.clone());
                    let sel = self.selected_thread.as_deref() == Some(key.as_str());
                    if ui.selectable_label(sel, title).clicked() {
                        self.selected_thread = Some(key.clone());
                    }
                }
            });

            if let Some(key) = &self.selected_thread {
                if let Some(list) = threads.get(key) {
                    let target_num = list.last().map(|m| m.phone_number.clone()).unwrap_or_else(|| key.clone());
                    egui::ScrollArea::vertical().id_salt("sms_chat").max_height(420.0).show(&mut cols[1], |ui| {
                        for m in list {
                            let prefix = if m.is_outgoing { "You: " } else { "" };
                            ui.label(format!("{}{}", prefix, m.body));
                            ui.add_space(4.0);
                        }
                    });
                    cols[1].horizontal(|ui| {
                        ui.text_edit_singleline(&mut self.sms_draft);
                        if ui.button("Send").clicked() && !self.sms_draft.trim().is_empty() {
                            let txt = self.sms_draft.trim().to_string();
                            self.backend.send_command("send_sms", SendSmsPayload { phone_number: target_num, message: txt.clone() });
                            self.sms_draft.clear();
                        }
                    });
                }
            } else {
                cols[1].label("Select a conversation to read or reply.");
            }
        });
    }

    fn render_dialer(&mut self, ui: &mut egui::Ui) {
        ui.horizontal(|ui| {
            ui.label("Number:");
            ui.text_edit_singleline(&mut self.dial_number);
            if ui.button("Call").clicked() && !self.dial_number.trim().is_empty() {
                self.backend.send_command("make_call", MakeCallPayload { phone_number: self.dial_number.trim().into() });
            }
        });
        ui.separator();
        ui.strong("Recent Calls");
        let calls = self.backend.state.lock().unwrap().call_history.clone();
        egui::ScrollArea::vertical().show(ui, |ui| {
            for c in calls {
                ui.horizontal(|ui| {
                    ui.label(format!("{} ({})", c.display_caller(), c.state));
                    if ui.button("Redial").clicked() && !c.phone_number.is_empty() {
                        self.backend.send_command("make_call", MakeCallPayload { phone_number: c.phone_number });
                    }
                });
            }
        });
    }

    fn render_contacts(&mut self, ui: &mut egui::Ui) {
        ui.horizontal(|ui| {
            ui.label("Search:");
            ui.text_edit_singleline(&mut self.contact_search);
            if ui.button("Sync Contacts").clicked() {
                self.backend.send_command("request_contacts", EmptyPayload {});
            }
        });
        let q = self.contact_search.to_lowercase();
        let contacts = self.backend.state.lock().unwrap().contacts.clone();
        egui::ScrollArea::vertical().show(ui, |ui| {
            for c in contacts {
                if !q.is_empty() && !c.name.to_lowercase().contains(&q) && !c.phone_number.contains(&q) {
                    continue;
                }
                ui.horizontal(|ui| {
                    ui.label(format!("{} — {}", c.name, c.phone_number));
                    if ui.button("Call").clicked() {
                        self.backend.send_command("make_call", MakeCallPayload { phone_number: c.phone_number });
                    }
                });
            }
        });
    }

    fn render_photos(&mut self, ctx: &egui::Context, ui: &mut egui::Ui) {
        if ui.button("Refresh Photos").clicked() {
            self.backend.send_command("request_photos", RequestPhotosPayload { limit: 48 });
        }
        let photos = self.backend.state.lock().unwrap().photos.clone();
        egui::ScrollArea::vertical().show(ui, |ui| {
            ui.horizontal_wrapped(|ui| {
                for p in photos {
                    if !self.photo_textures.contains_key(&p.id) {
                        if let Ok(raw) = B64.decode(&p.thumbnail_base64) {
                            if let Ok(img) = image::load_from_memory(&raw) {
                                let rgba = img.to_rgba8();
                                let sz = [rgba.width() as usize, rgba.height() as usize];
                                let cimg = egui::ColorImage::from_rgba_unmultiplied(sz, rgba.as_raw());
                                self.photo_textures.insert(p.id.clone(), ctx.load_texture(&p.id, cimg, egui::TextureOptions::LINEAR));
                            }
                        }
                    }
                    if let Some(tex) = self.photo_textures.get(&p.id) {
                        if ui.add(egui::ImageButton::new((tex.id(), egui::vec2(110.0, 110.0)))).clicked() {
                            self.backend.send_command("request_full_photo", RequestFullPhotoPayload { photo_id: p.id });
                        }
                    }
                }
            });
        });
    }

    fn render_file_explorer(&mut self, ui: &mut egui::Ui) {
        let (path, parent, entries) = {
            let st = self.backend.state.lock().unwrap();
            (st.explorer_path.clone(), st.explorer_parent_path.clone(), st.explorer_entries.clone())
        };
        ui.horizontal(|ui| {
            if let Some(par) = parent {
                if ui.button("Up").clicked() {
                    self.backend.send_command("list_files", ListFilesPayload { path: par });
                }
            }
            if ui.button("Home").clicked() {
                self.backend.send_command("list_files", ListFilesPayload { path: String::new() });
            }
            ui.label(if path.is_empty() { "/sdcard" } else { &path });
        });
        ui.separator();
        egui::ScrollArea::vertical().show(ui, |ui| {
            for e in entries {
                ui.horizontal(|ui| {
                    let prefix = if e.is_dir { "[DIR]" } else { "[FILE]" };
                    ui.label(format!("{} {}", prefix, e.name));
                    if ui.button(if e.is_dir { "Open" } else { "Download" }).clicked() {
                        if e.is_dir {
                            self.backend.send_command("list_files", ListFilesPayload { path: e.path });
                        } else {
                            self.backend.send_command("download_file", DownloadFilePayload { path: e.path });
                        }
                    }
                });
            }
        });
    }

    fn render_files_tools(&mut self, ui: &mut egui::Ui) {
        ui.horizontal(|ui| {
            if ui.button("Send File to Phone...").clicked() {
                if let Some(path) = rfd::FileDialog::new().pick_file() {
                    self.backend.send_file_to_phone(&path);
                }
            }
            if ui.button("Send Clipboard -> Phone").clicked() {
                if let Ok(mut cb) = arboard::Clipboard::new() {
                    if let Ok(txt) = cb.get_text() {
                        self.backend.send_command("clipboard_update", ClipboardPayload { text: txt });
                    }
                }
            }
            if ui.button("Snap Document (Phone Camera)").clicked() {
                self.backend.send_command("request_camera_snap", EmptyPayload {});
            }
        });
        ui.separator();
        ui.strong("Recent Transfers (Downloads/PhoneLink)");
        let files = self.backend.state.lock().unwrap().shared_files.clone();
        egui::ScrollArea::vertical().show(ui, |ui| {
            for f in files {
                let dir = if f.is_outgoing { "Sent" } else { "Received" };
                ui.label(format!("[{}] {} ({} bytes)", dir, f.file_name, f.file_size));
            }
        });
    }

    fn render_pair_privacy(&mut self, ui: &mut egui::Ui, ip: &str, port: u16, pin: &str) {
        ui.label(format!("Local IP: {}", ip));
        ui.label(format!("Control Port: {} (Audio: 48722, Files: 48723, Screen: 48724)", port));
        ui.label(format!("Current PIN: {}", pin));
        if ui.button("Generate New PIN").clicked() {
            self.backend.state.lock().unwrap().pairing_pin = crate::server::generate_pin();
        }
        ui.separator();
        let mut auto_otp = self.backend.state.lock().unwrap().auto_copy_otp;
        if ui.checkbox(&mut auto_otp, "Auto-copy incoming OTPs to Windows Clipboard").changed() {
            self.backend.state.lock().unwrap().auto_copy_otp = auto_otp;
        }
    }
}
