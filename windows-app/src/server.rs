use crate::audio::{CallAudioBridge, AUDIO_PORT};
use crate::protocol::*;
use base64::{engine::general_purpose::STANDARD as B64, Engine as _};
use std::collections::HashSet;
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;

pub const CONTROL_PORT: u16 = 48721;
pub const FILE_PORT: u16 = 48723;
pub const SCREEN_PORT: u16 = 48724;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ConnectionState {
    Listening,
    Connected(String),
    Rejected(String),
}

pub struct AppState {
    pub connection_state: ConnectionState,
    pub listening_port: u16,
    pub local_ip: String,
    pub pairing_pin: String,
    pub device_name: String,
    pub battery_level: Option<i32>,
    pub is_charging: bool,
    pub peer_host: Option<String>,

    pub notifications: Vec<NotificationPayload>,
    pub call_history: Vec<CallEventPayload>,
    pub active_call: Option<CallEventPayload>,
    pub sms_messages: Vec<SmsItemPayload>,
    pub contacts: Vec<ContactItem>,
    pub photos: Vec<PhotoThumbItem>,
    pub shared_files: Vec<SharedFileItem>,
    pub last_phone_clipboard: String,

    pub explorer_path: String,
    pub explorer_parent_path: Option<String>,
    pub explorer_entries: Vec<PhoneFileEntry>,
    pub otp_history: Vec<OtpDetectedPayload>,
    pub auto_copy_otp: bool,
    pub privacy_hide_previews: bool,
    pub is_ringing_phone: bool,
    pub is_audio_bridge_active: bool,
    pub is_mic_muted: bool,

    pub latest_screen_jpeg: Option<Vec<u8>>,
    pub is_screen_mirror_active: bool,
    pub status_banner: Option<String>,

    pub trusted_tokens: HashSet<String>,
    pub active_writer: Option<TcpStream>,
    pub is_authenticated: bool,
}

impl Default for AppState {
    fn default() -> Self {
        Self::new(generate_pin())
    }
}

impl AppState {
    pub fn new(pin: String) -> Self {
        let local_ip = local_ip_address::local_ip()
            .map(|ip| ip.to_string())
            .unwrap_or_else(|_| "127.0.0.1".to_string());
        Self {
            connection_state: ConnectionState::Listening,
            listening_port: CONTROL_PORT,
            local_ip,
            pairing_pin: pin,
            device_name: "No Phone Connected".to_string(),
            battery_level: None,
            is_charging: false,
            peer_host: None,
            notifications: Vec::new(),
            call_history: Vec::new(),
            active_call: None,
            sms_messages: Vec::new(),
            contacts: Vec::new(),
            photos: Vec::new(),
            shared_files: Vec::new(),
            last_phone_clipboard: String::new(),
            explorer_path: String::new(),
            explorer_parent_path: None,
            explorer_entries: Vec::new(),
            otp_history: Vec::new(),
            auto_copy_otp: true,
            privacy_hide_previews: false,
            is_ringing_phone: false,
            is_audio_bridge_active: false,
            is_mic_muted: false,
            latest_screen_jpeg: None,
            is_screen_mirror_active: false,
            status_banner: None,
            trusted_tokens: HashSet::new(),
            active_writer: None,
            is_authenticated: false,
        }
    }

    pub fn qr_payload(&self) -> String {
        format!(
            "phonelink://pair?host={}&port={}&pin={}",
            self.local_ip, self.listening_port, self.pairing_pin
        )
    }
}

pub fn generate_pin() -> String {
    let n = (now_ms().abs() % 900_000) + 100_000;
    format!("{:06}", n)
}

pub fn downloads_dir() -> PathBuf {
    let base = std::env::var_os("USERPROFILE")
        .or_else(|| std::env::var_os("HOME"))
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let dir = base.join("Downloads").join("PhoneLink");
    let _ = fs::create_dir_all(&dir);
    dir
}

pub struct PhoneLinkBackend {
    pub state: Arc<Mutex<AppState>>,
    pub audio: Arc<CallAudioBridge>,
    running: Arc<AtomicBool>,
}

impl Default for PhoneLinkBackend {
    fn default() -> Self {
        Self::new()
    }
}

impl PhoneLinkBackend {
    pub fn new() -> Self {
        Self {
            state: Arc::new(Mutex::new(AppState::default())),
            audio: Arc::new(CallAudioBridge::new()),
            running: Arc::new(AtomicBool::new(false)),
        }
    }

    pub fn start_all(&self) {
        self.start_with_ports(CONTROL_PORT, AUDIO_PORT, FILE_PORT, SCREEN_PORT);
    }

    pub fn start_with_ports(&self, ctrl_port: u16, audio_port: u16, file_port: u16, screen_port: u16) {
        if self.running.swap(true, Ordering::SeqCst) {
            return;
        }
        self.start_control_server(ctrl_port);
        self.start_file_server(file_port);
        self.start_screen_server(screen_port);
        self.audio.start(audio_port);
    }

    pub fn stop_all(&self) {
        self.running.store(false, Ordering::SeqCst);
        self.audio.stop();
        if let Ok(mut st) = self.state.lock() {
            st.active_writer = None;
            st.is_authenticated = false;
        }
    }

    pub fn send_command<T: serde::Serialize>(&self, msg_type: &str, payload: T) {
        let Ok(bytes) = encode_line(msg_type, payload) else {
            return;
        };
        if let Ok(mut st) = self.state.lock() {
            if !st.is_authenticated {
                return;
            }
            if let Some(stream) = st.active_writer.as_mut() {
                let _ = stream.write_all(&bytes);
                let _ = stream.flush();
            }
        }
    }

    pub fn send_file_to_phone(&self, path: &Path) {
        let peer_host = self.state.lock().ok().and_then(|s| s.peer_host.clone());
        let Some(host) = peer_host else {
            if let Ok(mut st) = self.state.lock() {
                st.status_banner = Some("Connect over Wi-Fi to send files".to_string());
            }
            return;
        };
        let path_buf = path.to_path_buf();
        let state = self.state.clone();
        thread::spawn(move || {
            let Ok(data) = fs::read(&path_buf) else {
                return;
            };
            let file_name = path_buf
                .file_name()
                .and_then(|n| n.to_str())
                .unwrap_or("file.bin")
                .to_string();
            let Ok(mut stream) = TcpStream::connect((host.as_str(), FILE_PORT)) else {
                return;
            };
            let name_bytes = file_name.as_bytes();
            let _ = stream.write_all(&(name_bytes.len() as u32).to_be_bytes());
            let _ = stream.write_all(name_bytes);
            let _ = stream.write_all(&(data.len() as u64).to_be_bytes());
            let _ = stream.write_all(&data);
            let _ = stream.flush();
            if let Ok(mut st) = state.lock() {
                st.shared_files.insert(
                    0,
                    SharedFileItem {
                        file_name,
                        file_size: data.len() as i64,
                        local_path: path_buf.to_string_lossy().to_string(),
                        is_outgoing: true,
                    },
                );
            }
        });
    }

    fn start_control_server(&self, port: u16) {
        let state = self.state.clone();
        let audio = self.audio.clone();
        let running = self.running.clone();

        thread::spawn(move || {
            let listener = match TcpListener::bind(("0.0.0.0", port)) {
                Ok(l) => l,
                Err(_) => return,
            };
            if let Ok(addr) = listener.local_addr() {
                if let Ok(mut st) = state.lock() {
                    st.listening_port = addr.port();
                }
            }
            let _ = listener.set_nonblocking(true);

            while running.load(Ordering::SeqCst) {
                match listener.accept() {
                    Ok((stream, addr)) => {
                        let peer_ip = addr.ip().to_string();
                        let state_c = state.clone();
                        let audio_c = audio.clone();
                        let running_c = running.clone();
                        thread::spawn(move || {
                            handle_control_client(stream, peer_ip, state_c, audio_c, running_c);
                        });
                    }
                    Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(std::time::Duration::from_millis(40));
                    }
                    Err(_) => break,
                }
            }
        });
    }

    fn start_file_server(&self, port: u16) {
        let state = self.state.clone();
        let running = self.running.clone();

        thread::spawn(move || {
            let Ok(listener) = TcpListener::bind(("0.0.0.0", port)) else {
                return;
            };
            let _ = listener.set_nonblocking(true);
            while running.load(Ordering::SeqCst) {
                match listener.accept() {
                    Ok((mut stream, _)) => {
                        let state_c = state.clone();
                        thread::spawn(move || {
                            let _ = receive_file_stream(&mut stream, &state_c, &downloads_dir());
                        });
                    }
                    Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(std::time::Duration::from_millis(50));
                    }
                    Err(_) => break,
                }
            }
        });
    }

    fn start_screen_server(&self, port: u16) {
        let state = self.state.clone();
        let running = self.running.clone();

        thread::spawn(move || {
            let Ok(listener) = TcpListener::bind(("0.0.0.0", port)) else {
                return;
            };
            let _ = listener.set_nonblocking(true);
            while running.load(Ordering::SeqCst) {
                match listener.accept() {
                    Ok((mut stream, _)) => {
                        let state_c = state.clone();
                        let running_c = running.clone();
                        thread::spawn(move || {
                            let _ = receive_screen_stream(&mut stream, &state_c, &running_c);
                        });
                    }
                    Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(std::time::Duration::from_millis(40));
                    }
                    Err(_) => break,
                }
            }
        });
    }
}

pub fn receive_file_stream(
    stream: &mut TcpStream,
    state: &Arc<Mutex<AppState>>,
    dest_dir: &Path,
) -> std::io::Result<PathBuf> {
    let mut len_buf = [0u8; 4];
    stream.read_exact(&mut len_buf)?;
    let name_len = u32::from_be_bytes(len_buf) as usize;
    if name_len == 0 || name_len > 4096 {
        return Err(std::io::Error::new(std::io::ErrorKind::InvalidData, "bad filename len"));
    }
    let mut name_bytes = vec![0u8; name_len];
    stream.read_exact(&mut name_bytes)?;
    let raw_name = String::from_utf8_lossy(&name_bytes).to_string();
    let safe_name = Path::new(&raw_name)
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("received.bin")
        .to_string();

    let mut size_buf = [0u8; 8];
    stream.read_exact(&mut size_buf)?;
    let file_size = u64::from_be_bytes(size_buf);
    if file_size > 2_000_000_000 {
        return Err(std::io::Error::new(std::io::ErrorKind::InvalidData, "file too large"));
    }

    let _ = fs::create_dir_all(dest_dir);
    let target = dest_dir.join(&safe_name);
    let mut out = fs::File::create(&target)?;
    let mut remaining = file_size;
    let mut buf = [0u8; 65536];
    while remaining > 0 {
        let to_read = (remaining as usize).min(buf.len());
        let n = stream.read(&mut buf[..to_read])?;
        if n == 0 {
            break;
        }
        out.write_all(&buf[..n])?;
        remaining -= n as u64;
    }
    out.flush()?;

    if let Ok(mut st) = state.lock() {
        st.shared_files.insert(
            0,
            SharedFileItem {
                file_name: safe_name,
                file_size: file_size as i64,
                local_path: target.to_string_lossy().to_string(),
                is_outgoing: false,
            },
        );
    }
    Ok(target)
}

pub fn receive_screen_stream(
    stream: &mut TcpStream,
    state: &Arc<Mutex<AppState>>,
    running: &Arc<AtomicBool>,
) -> std::io::Result<()> {
    if let Ok(mut st) = state.lock() {
        st.is_screen_mirror_active = true;
    }
    let mut len_buf = [0u8; 4];
    while running.load(Ordering::SeqCst) {
        if stream.read_exact(&mut len_buf).is_err() {
            break;
        }
        let frame_len = u32::from_be_bytes(len_buf) as usize;
        if frame_len == 0 || frame_len > 10_000_000 {
            break;
        }
        let mut frame = vec![0u8; frame_len];
        if stream.read_exact(&mut frame).is_err() {
            break;
        }
        if let Ok(mut st) = state.lock() {
            st.latest_screen_jpeg = Some(frame);
            st.is_screen_mirror_active = true;
        }
    }
    if let Ok(mut st) = state.lock() {
        st.is_screen_mirror_active = false;
    }
    Ok(())
}

fn handle_control_client(
    stream: TcpStream,
    peer_ip: String,
    state: Arc<Mutex<AppState>>,
    audio: Arc<CallAudioBridge>,
    running: Arc<AtomicBool>,
) {
    let Ok(writer_clone) = stream.try_clone() else {
        return;
    };
    if let Ok(mut st) = state.lock() {
        st.active_writer = Some(writer_clone);
        st.is_authenticated = false;
    }

    let mut reader = BufReader::new(stream);
    let mut line = String::new();
    while running.load(Ordering::SeqCst) {
        line.clear();
        match reader.read_line(&mut line) {
            Ok(0) | Err(_) => break,
            Ok(_) => {
                let trimmed = line.trim();
                if trimmed.is_empty() {
                    continue;
                }
                process_wire_line(trimmed, &peer_ip, &state, &audio);
            }
        }
    }

    if let Ok(mut st) = state.lock() {
        st.is_authenticated = false;
        st.active_writer = None;
        st.connection_state = ConnectionState::Listening;
        st.active_call = None;
        st.is_audio_bridge_active = false;
    }
}

pub fn process_wire_line(
    trimmed: &str,
    peer_ip: &str,
    state: &Arc<Mutex<AppState>>,
    audio: &Arc<CallAudioBridge>,
) {
    let Ok(header) = serde_json::from_str::<RawHeader>(trimmed) else {
        return;
    };

    match header.msg_type.as_str() {
        "pair_request" => {
            let Ok(env) = serde_json::from_str::<WireEnvelope<PairRequestPayload>>(trimmed) else {
                return;
            };
            let req = env.payload;
            let mut st = state.lock().unwrap();
            let token_valid = req
                .token
                .as_ref()
                .map(|t| st.trusted_tokens.contains(t))
                .unwrap_or(false);
            let pin_valid = req.pin == st.pairing_pin;
            let win_name = std::env::var("COMPUTERNAME").unwrap_or_else(|_| "Windows PC".to_string());

            if token_valid || pin_valid {
                let issued = req
                    .token
                    .filter(|_| token_valid)
                    .unwrap_or_else(|| uuid::Uuid::new_v4().to_string());
                st.trusted_tokens.insert(issued.clone());
                st.is_authenticated = true;
                st.device_name = req.device_name.clone();
                st.connection_state = ConnectionState::Connected(req.device_name);
                st.peer_host = Some(peer_ip.to_string());

                let ack = PairAckPayload {
                    accepted: true,
                    session_token: Some(issued),
                    mac_name: win_name,
                    mac_ip: Some(st.local_ip.clone()),
                };
                if let Ok(bytes) = encode_line("pair_ack", ack) {
                    if let Some(w) = st.active_writer.as_mut() {
                        let _ = w.write_all(&bytes);
                        let _ = w.flush();
                    }
                }
                for cmd in [
                    encode_line("request_sms_history", RequestSmsHistoryPayload { limit: 200 }),
                    encode_line("request_contacts", EmptyPayload {}),
                    encode_line("request_photos", RequestPhotosPayload { limit: 48 }),
                    encode_line("list_files", ListFilesPayload { path: String::new() }),
                ]
                .into_iter()
                .flatten()
                {
                    if let Some(w) = st.active_writer.as_mut() {
                        let _ = w.write_all(&cmd);
                    }
                }
                if let Some(w) = st.active_writer.as_mut() {
                    let _ = w.flush();
                }
            } else {
                st.connection_state = ConnectionState::Rejected(req.device_name);
                let ack = PairAckPayload {
                    accepted: false,
                    session_token: None,
                    mac_name: win_name,
                    mac_ip: None,
                };
                if let Ok(bytes) = encode_line("pair_ack", ack) {
                    if let Some(w) = st.active_writer.as_mut() {
                        let _ = w.write_all(&bytes);
                        let _ = w.flush();
                    }
                }
            }
        }
        "ping" => {
            let mut st = state.lock().unwrap();
            if let Ok(bytes) = encode_line("pong", EmptyPayload {}) {
                if let Some(w) = st.active_writer.as_mut() {
                    let _ = w.write_all(&bytes);
                    let _ = w.flush();
                }
            }
        }
        "device_status" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<DeviceStatusPayload>>(trimmed) {
                let mut st = state.lock().unwrap();
                st.device_name = env.payload.device_name.clone();
                st.battery_level = Some(env.payload.battery_level);
                st.is_charging = env.payload.is_charging;
                st.connection_state = ConnectionState::Connected(env.payload.device_name);
            }
        }
        "notification" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<NotificationPayload>>(trimmed) {
                let item = env.payload;
                let mut st = state.lock().unwrap();
                st.notifications.retain(|n| n.id != item.id);
                let body = if st.privacy_hide_previews {
                    "New notification (hidden by Privacy Lock)".to_string()
                } else {
                    item.text.clone()
                };
                let title = format!("{}: {}", item.app_name, item.title);
                st.notifications.insert(0, item);
                st.notifications.truncate(200);
                drop(st);
                let _ = notify_rust::Notification::new()
                    .summary(&title)
                    .body(&body)
                    .show();
            }
        }
        "notification_removed" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<NotificationRemovedPayload>>(trimmed) {
                let mut st = state.lock().unwrap();
                st.notifications.retain(|n| n.id != env.payload.id);
            }
        }
        "sms_history" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<SmsHistoryPayload>>(trimmed) {
                let mut st = state.lock().unwrap();
                st.sms_messages = env.payload.messages;
                st.sms_messages.sort_by_key(|m| m.date_ms);
            }
        }
        "sms_received" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<SmsItemPayload>>(trimmed) {
                let sms = env.payload;
                let mut st = state.lock().unwrap();
                if !st.sms_messages.iter().any(|m| m.id == sms.id) {
                    st.sms_messages.push(sms.clone());
                }
                let title = format!("SMS from {}", sms.display_sender());
                let body = if st.privacy_hide_previews {
                    "New message (hidden)".to_string()
                } else {
                    sms.body
                };
                drop(st);
                let _ = notify_rust::Notification::new().summary(&title).body(&body).show();
            }
        }
        "contacts_sync" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<ContactsSyncPayload>>(trimmed) {
                let mut st = state.lock().unwrap();
                st.contacts = env.payload.contacts;
            }
        }
        "photos_list" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<PhotosListPayload>>(trimmed) {
                let mut st = state.lock().unwrap();
                st.photos = env.payload.photos;
            }
        }
        "photo_full" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<PhotoFullPayload>>(trimmed) {
                if let Ok(bytes) = B64.decode(&env.payload.image_base64) {
                    let dir = downloads_dir().join("Photos");
                    let _ = fs::create_dir_all(&dir);
                    let safe = Path::new(&env.payload.display_name)
                        .file_name()
                        .and_then(|n| n.to_str())
                        .unwrap_or("photo.jpg");
                    let target = dir.join(safe);
                    if fs::write(&target, &bytes).is_ok() {
                        let mut st = state.lock().unwrap();
                        st.shared_files.insert(
                            0,
                            SharedFileItem {
                                file_name: safe.to_string(),
                                file_size: bytes.len() as i64,
                                local_path: target.to_string_lossy().to_string(),
                                is_outgoing: false,
                            },
                        );
                    }
                }
            }
        }
        "clipboard_update" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<ClipboardPayload>>(trimmed) {
                let mut st = state.lock().unwrap();
                st.last_phone_clipboard = env.payload.text.clone();
                drop(st);
                if let Ok(mut cb) = arboard::Clipboard::new() {
                    let _ = cb.set_text(env.payload.text);
                }
            }
        }
        "files_list" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<FilesListPayload>>(trimmed) {
                let mut st = state.lock().unwrap();
                st.explorer_path = env.payload.path;
                st.explorer_parent_path = env.payload.parent_path;
                st.explorer_entries = env.payload.entries;
            }
        }
        "otp_detected" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<OtpDetectedPayload>>(trimmed) {
                let otp = env.payload;
                let mut st = state.lock().unwrap();
                let copy = st.auto_copy_otp;
                let code = otp.code.clone();
                st.otp_history.insert(0, otp);
                st.otp_history.truncate(20);
                drop(st);
                if copy {
                    if let Ok(mut cb) = arboard::Clipboard::new() {
                        let _ = cb.set_text(code);
                    }
                }
            }
        }
        "call_event" => {
            if let Ok(env) = serde_json::from_str::<WireEnvelope<CallEventPayload>>(trimmed) {
                let call = env.payload;
                let mut st = state.lock().unwrap();
                match call.state.as_str() {
                    "ringing" => {
                        st.active_call = Some(call.clone());
                        st.call_history.insert(0, call);
                    }
                    "offhook" => {
                        st.active_call = Some(call);
                        st.is_audio_bridge_active = true;
                        audio.mic_muted.store(false, Ordering::SeqCst);
                        if let Ok(bytes) = encode_line("audio_control", AudioControlPayload { enabled: true }) {
                            if let Some(w) = st.active_writer.as_mut() {
                                let _ = w.write_all(&bytes);
                                let _ = w.flush();
                            }
                        }
                    }
                    "missed" | "idle" => {
                        if call.state == "missed" {
                            st.call_history.insert(0, call);
                        }
                        st.active_call = None;
                        st.is_audio_bridge_active = false;
                        if let Ok(bytes) = encode_line("audio_control", AudioControlPayload { enabled: false }) {
                            if let Some(w) = st.active_writer.as_mut() {
                                let _ = w.write_all(&bytes);
                                let _ = w.flush();
                            }
                        }
                    }
                    _ => {}
                }
            }
        }
        _ => {}
    }
}
