//! AES-256-GCM + HKDF-SHA256 framed channel matching macOS `SecureChannel.swift`
//! and Android `SecureChannelV2.kt` for Phone Link v2.
//!
//! Wire frame layout:
//! `[4-byte big-endian body length][12-byte nonce][ciphertext][16-byte GCM tag]`
//! Nonce format (12 bytes):
//! `[4-byte direction tag][8-byte big-endian strictly increasing counter]`

use aes_gcm::{
    aead::{Aead, KeyInit, Payload},
    Aes256Gcm, Nonce,
};
use hkdf::Hkdf;
use rand_core::OsRng;
use sha2::Sha256;
use std::sync::Mutex;
use x25519_dalek::{PublicKey, StaticSecret};

pub const PROTOCOL_VERSION: u32 = 2;
pub const NONCE_LENGTH: usize = 12;
pub const TAG_LENGTH: usize = 16;
pub const HEADER_LENGTH: usize = 4;
pub const MAX_FRAME_PAYLOAD_BYTES: usize = 16 * 1024 * 1024; // 16 MiB

const DIR_SERVER_TO_CLIENT: u32 = 0x4D41_4301;
const DIR_CLIENT_TO_SERVER: u32 = 0x5045_4501;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ChannelKind {
    Control,
    Audio,
    Files,
    Mirror,
}

impl ChannelKind {
    pub fn info(&self) -> &'static [u8] {
        match self {
            ChannelKind::Control => b"phonelink-v2-control",
            ChannelKind::Audio => b"phonelink-v2-audio",
            ChannelKind::Files => b"phonelink-v2-files",
            ChannelKind::Mirror => b"phonelink-v2-mirror",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SecureChannelError {
    InvalidKeyLength,
    InvalidFrameLength,
    ReplayDetected,
    AuthenticationFailed,
    PayloadTooLarge,
}

/// Generates an ephemeral X25519 keypair for Phone Link v2 pairing key agreement.
pub fn generate_keypair() -> (StaticSecret, [u8; 32]) {
    let secret = StaticSecret::random_from_rng(OsRng);
    let public = PublicKey::from(&secret).to_bytes();
    (secret, public)
}

/// Computes a 32-byte X25519 shared secret from a local private key and peer raw public key.
pub fn compute_shared_secret(
    private_key: &StaticSecret,
    peer_public_key_bytes: &[u8],
) -> Result<[u8; 32], SecureChannelError> {
    let peer_arr: [u8; 32] = peer_public_key_bytes
        .try_into()
        .map_err(|_| SecureChannelError::InvalidKeyLength)?;
    let peer_pub = PublicKey::from(peer_arr);
    Ok(private_key.diffie_hellman(&peer_pub).to_bytes())
}

/// Derives a unique 256-bit AES key for a Phone Link channel using RFC 5869 HKDF-SHA256.
pub fn derive_channel_key(shared_secret: &[u8], pin: &str, channel: ChannelKind) -> [u8; 32] {
    let salt = format!("phonelink-v2-salt:{pin}");
    let hk = Hkdf::<Sha256>::new(Some(salt.as_bytes()), shared_secret);
    let mut okm = [0u8; 32];
    hk.expand(channel.info(), &mut okm)
        .expect("32-byte HKDF output is always valid");
    okm
}

/// Constant-time comparison helper for PINs and session tokens.
pub fn constant_time_eq(lhs: &str, rhs: &str) -> bool {
    let a = lhs.as_bytes();
    let b = rhs.as_bytes();
    if a.len() != b.len() {
        return false;
    }
    let mut diff: u8 = 0;
    for (x, y) in a.iter().zip(b.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

pub struct SecureChannel {
    cipher: Aes256Gcm,
    send_direction: u32,
    receive_direction: u32,
    send_counter: Mutex<u64>,
    highest_received_counter: Mutex<Option<u64>>,
}

impl SecureChannel {
    pub fn new(key_bytes: &[u8], is_server: bool) -> Result<Self, SecureChannelError> {
        if key_bytes.len() != 32 {
            return Err(SecureChannelError::InvalidKeyLength);
        }
        let cipher =
            Aes256Gcm::new_from_slice(key_bytes).map_err(|_| SecureChannelError::InvalidKeyLength)?;
        let (send_direction, receive_direction) = if is_server {
            (DIR_SERVER_TO_CLIENT, DIR_CLIENT_TO_SERVER)
        } else {
            (DIR_CLIENT_TO_SERVER, DIR_SERVER_TO_CLIENT)
        };
        Ok(Self {
            cipher,
            send_direction,
            receive_direction,
            send_counter: Mutex::new(0),
            highest_received_counter: Mutex::new(None),
        })
    }

    pub fn seal_frame(&self, plaintext: &[u8], aad: &[u8]) -> Result<Vec<u8>, SecureChannelError> {
        if plaintext.len() > MAX_FRAME_PAYLOAD_BYTES {
            return Err(SecureChannelError::PayloadTooLarge);
        }
        let counter = {
            let mut guard = self.send_counter.lock().unwrap();
            let current = *guard;
            *guard = current.wrapping_add(1);
            current
        };
        let nonce_bytes = make_nonce(self.send_direction, counter);
        let nonce = Nonce::from_slice(&nonce_bytes);
        let ciphertext_and_tag = self
            .cipher
            .encrypt(nonce, Payload { msg: plaintext, aad })
            .map_err(|_| SecureChannelError::AuthenticationFailed)?;

        let body_len = NONCE_LENGTH + ciphertext_and_tag.len();
        let mut frame = Vec::with_capacity(HEADER_LENGTH + body_len);
        frame.extend_from_slice(&(body_len as u32).to_be_bytes());
        frame.extend_from_slice(&nonce_bytes);
        frame.extend_from_slice(&ciphertext_and_tag);
        Ok(frame)
    }

    pub fn open_frame(&self, frame: &[u8], aad: &[u8]) -> Result<Vec<u8>, SecureChannelError> {
        if frame.len() < HEADER_LENGTH + NONCE_LENGTH + TAG_LENGTH {
            return Err(SecureChannelError::InvalidFrameLength);
        }
        let body_len =
            u32::from_be_bytes([frame[0], frame[1], frame[2], frame[3]]) as usize;
        if body_len != frame.len() - HEADER_LENGTH {
            return Err(SecureChannelError::InvalidFrameLength);
        }

        let body = &frame[HEADER_LENGTH..];
        let nonce_bytes = &body[..NONCE_LENGTH];
        let (direction, counter) = parse_nonce(nonce_bytes);
        if direction != self.receive_direction {
            return Err(SecureChannelError::AuthenticationFailed);
        }

        {
            let guard = self.highest_received_counter.lock().unwrap();
            if let Some(prev) = *guard {
                if counter <= prev {
                    return Err(SecureChannelError::ReplayDetected);
                }
            }
        }

        let ciphertext_and_tag = &body[NONCE_LENGTH..];
        let nonce = Nonce::from_slice(nonce_bytes);
        let plaintext = self
            .cipher
            .decrypt(
                nonce,
                Payload {
                    msg: ciphertext_and_tag,
                    aad,
                },
            )
            .map_err(|_| SecureChannelError::AuthenticationFailed)?;

        *self.highest_received_counter.lock().unwrap() = Some(counter);
        Ok(plaintext)
    }
}

fn make_nonce(direction: u32, counter: u64) -> [u8; NONCE_LENGTH] {
    let mut nonce = [0u8; NONCE_LENGTH];
    nonce[..4].copy_from_slice(&direction.to_be_bytes());
    nonce[4..].copy_from_slice(&counter.to_be_bytes());
    nonce
}

fn parse_nonce(bytes: &[u8]) -> (u32, u64) {
    let dir = u32::from_be_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
    let ctr = u64::from_be_bytes([
        bytes[4], bytes[5], bytes[6], bytes[7], bytes[8], bytes[9], bytes[10], bytes[11],
    ]);
    (dir, ctr)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashSet;

    #[test]
    fn round_trip_across_directions() {
        let secret = [0x42u8; 32];
        let key = derive_channel_key(&secret, "123456", ChannelKind::Control);
        let server = SecureChannel::new(&key, true).unwrap();
        let client = SecureChannel::new(&key, false).unwrap();

        let msg = br#"{"type":"ping"}"#;
        let frame = server.seal_frame(msg, b"").unwrap();
        let opened = client.open_frame(&frame, b"").unwrap();
        assert_eq!(opened, msg);
    }

    #[test]
    fn replay_frame_is_rejected() {
        let key = derive_channel_key(&[0x11u8; 32], "654321", ChannelKind::Audio);
        let server = SecureChannel::new(&key, true).unwrap();
        let client = SecureChannel::new(&key, false).unwrap();

        let frame = server.seal_frame(b"pcm-chunk", b"").unwrap();
        assert!(client.open_frame(&frame, b"").is_ok());
        assert_eq!(
            client.open_frame(&frame, b""),
            Err(SecureChannelError::ReplayDetected)
        );
    }

    #[test]
    fn tampered_ciphertext_fails_authentication() {
        let key = derive_channel_key(&[0xABu8; 32], "000111", ChannelKind::Files);
        let server = SecureChannel::new(&key, true).unwrap();
        let client = SecureChannel::new(&key, false).unwrap();

        let mut frame = server.seal_frame(b"secret-file-bytes", b"").unwrap();
        let last = frame.len() - 1;
        frame[last] ^= 0xFF;
        assert_eq!(
            client.open_frame(&frame, b""),
            Err(SecureChannelError::AuthenticationFailed)
        );
    }

    #[test]
    fn channel_keys_are_distinct() {
        let secret = [0x99u8; 32];
        let mut set = HashSet::new();
        for ch in [
            ChannelKind::Control,
            ChannelKind::Audio,
            ChannelKind::Files,
            ChannelKind::Mirror,
        ] {
            set.insert(derive_channel_key(&secret, "123456", ch));
        }
        assert_eq!(set.len(), 4);
    }

    #[test]
    fn constant_time_compare() {
        assert!(constant_time_eq("123456", "123456"));
        assert!(!constant_time_eq("123456", "123457"));
        assert!(!constant_time_eq("123456", "12345"));
    }

    #[test]
    fn x25519_key_agreement_end_to_end() {
        let (mac_priv, mac_pub) = generate_keypair();
        let (win_priv, win_pub) = generate_keypair();

        let mac_secret = compute_shared_secret(&mac_priv, &win_pub).unwrap();
        let win_secret = compute_shared_secret(&win_priv, &mac_pub).unwrap();
        assert_eq!(mac_secret, win_secret);

        let mac_key = derive_channel_key(&mac_secret, "246810", ChannelKind::Control);
        let win_key = derive_channel_key(&win_secret, "246810", ChannelKind::Control);
        let server = SecureChannel::new(&mac_key, true).unwrap();
        let client = SecureChannel::new(&win_key, false).unwrap();

        let frame = server.seal_frame(b"hello-v2", b"").unwrap();
        assert_eq!(client.open_frame(&frame, b"").unwrap(), b"hello-v2");
    }
}
