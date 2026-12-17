use serde::{Deserialize, Serialize};
use std::time::{SystemTime, UNIX_EPOCH};

pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WireEnvelope<T> {
    #[serde(rename = "type")]
    pub msg_type: String,
    pub timestamp: i64,
    pub payload: T,
}

impl<T> WireEnvelope<T> {
    pub fn new(msg_type: &str, payload: T) -> Self {
        Self {
            msg_type: msg_type.to_string(),
            timestamp: now_ms(),
            payload,
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
pub struct RawHeader {
    #[serde(rename = "type")]
    pub msg_type: String,
    #[serde(default)]
    pub timestamp: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct PairRequestPayload {
    #[serde(default)]
    pub device_name: String,
    #[serde(default)]
    pub device_id: String,
    #[serde(default)]
    pub pin: String,
    #[serde(default)]
    pub token: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PairAckPayload {
    pub accepted: bool,
    pub session_token: Option<String>,
    pub mac_name: String,
    pub mac_ip: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct DeviceStatusPayload {
    #[serde(default)]
    pub device_name: String,
    #[serde(default)]
    pub battery_level: i32,
    #[serde(default)]
    pub is_charging: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct NotificationPayload {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub package_name: String,
    #[serde(default)]
    pub app_name: String,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct NotificationRemovedPayload {
    #[serde(default)]
    pub id: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct CallEventPayload {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub state: String,
    #[serde(default)]
    pub phone_number: String,
    #[serde(default)]
    pub contact_name: Option<String>,
}

impl CallEventPayload {
    pub fn display_caller(&self) -> String {
        if let Some(name) = &self.contact_name {
            if !name.is_empty() {
                return name.clone();
            }
        }
        if self.phone_number.is_empty() {
            "Unknown Caller".to_string()
        } else {
            self.phone_number.clone()
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct SmsItemPayload {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub thread_id: String,
    #[serde(default)]
    pub phone_number: String,
    #[serde(default)]
    pub contact_name: Option<String>,
    #[serde(default)]
    pub body: String,
    #[serde(default)]
    pub date_ms: i64,
    #[serde(default)]
    pub is_outgoing: bool,
}

impl SmsItemPayload {
    pub fn display_sender(&self) -> String {
        if let Some(name) = &self.contact_name {
            if !name.is_empty() {
                return name.clone();
            }
        }
        if self.phone_number.is_empty() {
            "Unknown".to_string()
        } else {
            self.phone_number.clone()
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct SmsHistoryPayload {
    #[serde(default)]
    pub messages: Vec<SmsItemPayload>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct ContactItem {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub phone_number: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct ContactsSyncPayload {
    #[serde(default)]
    pub contacts: Vec<ContactItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct PhotoThumbItem {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub display_name: String,
    #[serde(default)]
    pub date_added_sec: i64,
    #[serde(default)]
    pub thumbnail_base64: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct PhotosListPayload {
    #[serde(default)]
    pub photos: Vec<PhotoThumbItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct PhotoFullPayload {
    #[serde(default)]
    pub photo_id: String,
    #[serde(default)]
    pub display_name: String,
    #[serde(default)]
    pub image_base64: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct ClipboardPayload {
    #[serde(default)]
    pub text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct PhoneFileEntry {
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub path: String,
    #[serde(default)]
    pub is_dir: bool,
    #[serde(default)]
    pub size: i64,
    #[serde(default)]
    pub modified_ms: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct FilesListPayload {
    #[serde(default)]
    pub path: String,
    #[serde(default)]
    pub parent_path: Option<String>,
    #[serde(default)]
    pub entries: Vec<PhoneFileEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct OtpDetectedPayload {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub code: String,
    #[serde(default)]
    pub sender: String,
    #[serde(default)]
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SendSmsPayload {
    pub phone_number: String,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MakeCallPayload {
    pub phone_number: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CallActionPayload {
    pub call_id: String,
    pub action: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AudioControlPayload {
    pub enabled: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RingPhonePayload {
    pub active: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MediaControlPayload {
    pub action: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScreenTouchPayload {
    pub action: String,
    pub x1: f64,
    pub y1: f64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub x2: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub y2: Option<f64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScreenNavPayload {
    pub action: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ListFilesPayload {
    pub path: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DownloadFilePayload {
    pub path: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FocusSyncPayload {
    pub enabled: bool,
    pub minutes: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DismissNotificationPayload {
    pub id: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RequestSmsHistoryPayload {
    pub limit: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RequestPhotosPayload {
    pub limit: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RequestFullPhotoPayload {
    pub photo_id: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EmptyPayload {}

#[derive(Debug, Clone)]
pub struct SharedFileItem {
    pub file_name: String,
    pub file_size: i64,
    pub local_path: String,
    pub is_outgoing: bool,
}

pub fn encode_line<T: Serialize>(msg_type: &str, payload: T) -> Result<Vec<u8>, serde_json::Error> {
    let env = WireEnvelope::new(msg_type, payload);
    let mut bytes = serde_json::to_vec(&env)?;
    bytes.push(b'\n');
    Ok(bytes)
}

pub fn normalize_digits(phone: &str) -> String {
    let digits: String = phone.chars().filter(|c| c.is_ascii_digit() || *c == '+').collect();
    if digits.is_empty() {
        phone.to_string()
    } else if digits.len() > 10 {
        digits[digits.len() - 10..].to_string()
    } else {
        digits
    }
}
