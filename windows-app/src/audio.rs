use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use std::collections::VecDeque;
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;

pub const AUDIO_PORT: u16 = 48722;

pub struct CallAudioBridge {
    running: Arc<AtomicBool>,
    pub mic_muted: Arc<AtomicBool>,
    playback_buf: Arc<Mutex<VecDeque<i16>>>,
    mic_tx: Arc<Mutex<Option<TcpStream>>>,
}

impl Default for CallAudioBridge {
    fn default() -> Self {
        Self::new()
    }
}

impl CallAudioBridge {
    pub fn new() -> Self {
        Self {
            running: Arc::new(AtomicBool::new(false)),
            mic_muted: Arc::new(AtomicBool::new(false)),
            playback_buf: Arc::new(Mutex::new(VecDeque::with_capacity(16000))),
            mic_tx: Arc::new(Mutex::new(None)),
        }
    }

    pub fn start(&self, port: u16) {
        if self.running.swap(true, Ordering::SeqCst) {
            return;
        }
        let running = self.running.clone();
        let mic_muted = self.mic_muted.clone();
        let playback_buf = self.playback_buf.clone();
        let mic_tx = self.mic_tx.clone();

        // TCP listener for 16kHz mono PCM16 from Android
        thread::spawn(move || {
            let Ok(listener) = TcpListener::bind(("0.0.0.0", port)) else {
                return;
            };
            let _ = listener.set_nonblocking(true);
            while running.load(Ordering::SeqCst) {
                match listener.accept() {
                    Ok((mut stream, _)) => {
                        let _ = stream.set_nodelay(true);
                        if let Ok(clone) = stream.try_clone() {
                            *mic_tx.lock().unwrap() = Some(clone);
                        }
                        let mut buf = [0u8; 2048];
                        while running.load(Ordering::SeqCst) {
                            match stream.read(&mut buf) {
                                Ok(0) | Err(_) => break,
                                Ok(n) => {
                                    let samples = n / 2;
                                    if let Ok(mut q) = playback_buf.lock() {
                                        for i in 0..samples {
                                            let s = i16::from_le_bytes([buf[i * 2], buf[i * 2 + 1]]);
                                            if q.len() >= 16000 {
                                                q.pop_front();
                                            }
                                            q.push_back(s);
                                        }
                                    }
                                }
                            }
                        }
                        *mic_tx.lock().unwrap() = None;
                    }
                    Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(std::time::Duration::from_millis(50));
                    }
                    Err(_) => break,
                }
            }
        });

        // Start native WASAPI/CoreAudio output + input streams via cpal (best-effort; headless test machines without audio device won't panic)
        let running_audio = self.running.clone();
        let playback_buf_out = self.playback_buf.clone();
        let mic_tx_in = self.mic_tx.clone();
        thread::spawn(move || {
            let host = cpal::default_host();
            let mut streams: Vec<cpal::Stream> = Vec::new();

            if let Some(out_dev) = host.default_output_device() {
                if let Ok(cfg) = out_dev.default_output_config() {
                    let channels = cfg.channels() as usize;
                    let sample_rate = cfg.sample_rate().0;
                    let pb = playback_buf_out.clone();
                    let ratio = 16000.0 / (sample_rate.max(1) as f64);
                    let mut phase = 0.0f64;
                    let mut current_sample = 0.0f32;
                    if let Ok(stream) = out_dev.build_output_stream(
                        &cfg.into(),
                        move |data: &mut [f32], _| {
                            let mut q = pb.lock().unwrap();
                            for frame in data.chunks_mut(channels) {
                                phase += ratio;
                                while phase >= 1.0 {
                                    phase -= 1.0;
                                    current_sample = q.pop_front().map(|s| s as f32 / 32768.0).unwrap_or(0.0);
                                }
                                for ch in frame.iter_mut() {
                                    *ch = current_sample;
                                }
                            }
                        },
                        |_| {},
                        None,
                    ) {
                        let _ = stream.play();
                        streams.push(stream);
                    }
                }
            }

            if let Some(in_dev) = host.default_input_device() {
                if let Ok(cfg) = in_dev.default_input_config() {
                    let channels = cfg.channels() as usize;
                    let sample_rate = cfg.sample_rate().0;
                    let tx = mic_tx_in.clone();
                    let muted = mic_muted.clone();
                    let step = (sample_rate as f64 / 16000.0).max(1.0);
                    let mut acc = 0.0f64;
                    if let Ok(stream) = in_dev.build_input_stream(
                        &cfg.into(),
                        move |data: &[f32], _| {
                            if muted.load(Ordering::SeqCst) {
                                return;
                            }
                            let mut pcm = Vec::new();
                            for frame in data.chunks(channels) {
                                acc += 1.0;
                                if acc >= step {
                                    acc -= step;
                                    let s = (frame[0].clamp(-1.0, 1.0) * 32767.0) as i16;
                                    pcm.extend_from_slice(&s.to_le_bytes());
                                }
                            }
                            if !pcm.is_empty() {
                                if let Ok(mut guard) = tx.lock() {
                                    if let Some(stream) = guard.as_mut() {
                                        let _ = stream.write_all(&pcm);
                                    }
                                }
                            }
                        },
                        |_| {},
                        None,
                    ) {
                        let _ = stream.play();
                        streams.push(stream);
                    }
                }
            }

            while running_audio.load(Ordering::SeqCst) {
                thread::sleep(std::time::Duration::from_millis(100));
            }
            drop(streams);
        });
    }

    pub fn stop(&self) {
        self.running.store(false, Ordering::SeqCst);
        *self.mic_tx.lock().unwrap() = None;
        if let Ok(mut q) = self.playback_buf.lock() {
            q.clear();
        }
    }
}
