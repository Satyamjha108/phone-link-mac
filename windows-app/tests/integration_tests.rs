use phone_link_win::audio::CallAudioBridge;
use phone_link_win::protocol::*;
use phone_link_win::server::{
    process_wire_line, receive_file_stream, receive_screen_stream, AppState, ConnectionState,
};
use std::io::{BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;

#[test]
fn test_pair_handshake_accept_and_reject() {
    let state = Arc::new(Mutex::new(AppState::new("123456".to_string())));
    let audio = Arc::new(CallAudioBridge::new());

    // Bind loopback pair to capture server responses
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let client = TcpStream::connect(addr).unwrap();
    let (server_sock, _) = listener.accept().unwrap();

    {
        let mut st = state.lock().unwrap();
        st.active_writer = Some(server_sock);
    }

    // 1. Wrong PIN -> Rejected
    let bad_req = String::from_utf8(
        encode_line(
            "pair_request",
            PairRequestPayload {
                device_name: "Redmi 13 5G".into(),
                device_id: "dev-1".into(),
                pin: "000000".into(),
                token: None,
            },
        )
        .unwrap(),
    )
    .unwrap();
    process_wire_line(bad_req.trim(), "10.0.0.2", &state, &audio);
    assert_eq!(
        state.lock().unwrap().connection_state,
        ConnectionState::Rejected("Redmi 13 5G".into())
    );

    // 2. Correct PIN -> Accepted + token issued + initial sync commands sent
    let good_req = String::from_utf8(
        encode_line(
            "pair_request",
            PairRequestPayload {
                device_name: "Redmi 13 5G".into(),
                device_id: "dev-1".into(),
                pin: "123456".into(),
                token: None,
            },
        )
        .unwrap(),
    )
    .unwrap();
    process_wire_line(good_req.trim(), "10.0.0.2", &state, &audio);
    {
        let st = state.lock().unwrap();
        assert_eq!(st.connection_state, ConnectionState::Connected("Redmi 13 5G".into()));
        assert!(st.is_authenticated);
        assert_eq!(st.trusted_tokens.len(), 1);
    }

    let mut reader = BufReader::new(client);
    let mut line = String::new();
    reader.read_line(&mut line).unwrap(); // bad ack
    assert!(line.contains("\"accepted\":false"));
    line.clear();
    reader.read_line(&mut line).unwrap(); // good ack
    assert!(line.contains("\"accepted\":true"));
}

#[test]
fn test_sms_call_and_file_explorer_wire_messages() {
    let state = Arc::new(Mutex::new(AppState::new("654321".to_string())));
    let audio = Arc::new(CallAudioBridge::new());

    let sms_line = String::from_utf8(
        encode_line(
            "sms_received",
            SmsItemPayload {
                id: "s1".into(),
                thread_id: "t1".into(),
                phone_number: "+919876543210".into(),
                contact_name: Some("Satyam".into()),
                body: "Hello from Android".into(),
                date_ms: 1700000000,
                is_outgoing: false,
            },
        )
        .unwrap(),
    )
    .unwrap();
    process_wire_line(sms_line.trim(), "127.0.0.1", &state, &audio);
    assert_eq!(state.lock().unwrap().sms_messages.len(), 1);

    let call_line = String::from_utf8(
        encode_line(
            "call_event",
            CallEventPayload {
                id: "c1".into(),
                state: "ringing".into(),
                phone_number: "+919876543210".into(),
                contact_name: Some("Satyam".into()),
            },
        )
        .unwrap(),
    )
    .unwrap();
    process_wire_line(call_line.trim(), "127.0.0.1", &state, &audio);
    assert_eq!(
        state.lock().unwrap().active_call.as_ref().map(|c| c.state.as_str()),
        Some("ringing")
    );

    let files_line = String::from_utf8(
        encode_line(
            "files_list",
            FilesListPayload {
                path: "/sdcard/Download".into(),
                parent_path: Some("/sdcard".into()),
                entries: vec![PhoneFileEntry {
                    name: "notes.pdf".into(),
                    path: "/sdcard/Download/notes.pdf".into(),
                    is_dir: false,
                    size: 1024,
                    modified_ms: 1700000000,
                }],
            },
        )
        .unwrap(),
    )
    .unwrap();
    process_wire_line(files_line.trim(), "127.0.0.1", &state, &audio);
    assert_eq!(state.lock().unwrap().explorer_entries.len(), 1);
}

#[test]
fn test_tcp_file_transfer_and_screen_mirror_loopback() {
    let state = Arc::new(Mutex::new(AppState::new("111222".to_string())));
    let tmp_dir = std::env::temp_dir().join("phonelink_win_test_files");
    let _ = std::fs::remove_dir_all(&tmp_dir);

    // 1. File transfer loopback
    let file_listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let file_addr = file_listener.local_addr().unwrap();
    let state_f = state.clone();
    let dir_f = tmp_dir.clone();
    let t_file = thread::spawn(move || {
        let (mut s, _) = file_listener.accept().unwrap();
        receive_file_stream(&mut s, &state_f, &dir_f).unwrap()
    });

    let mut client = TcpStream::connect(file_addr).unwrap();
    let name = b"hello.txt";
    let payload = b"Phone Link Windows Test Payload";
    client.write_all(&(name.len() as u32).to_be_bytes()).unwrap();
    client.write_all(name).unwrap();
    client.write_all(&(payload.len() as u64).to_be_bytes()).unwrap();
    client.write_all(payload).unwrap();
    client.flush().unwrap();

    let saved = t_file.join().unwrap();
    assert_eq!(std::fs::read(saved).unwrap(), payload);
    assert_eq!(state.lock().unwrap().shared_files[0].file_name, "hello.txt");

    // 2. Screen mirror frame loopback
    let scr_listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let scr_addr = scr_listener.local_addr().unwrap();
    let state_s = state.clone();
    let running = Arc::new(AtomicBool::new(true));
    let running_c = running.clone();
    let t_scr = thread::spawn(move || {
        let (mut s, _) = scr_listener.accept().unwrap();
        let _ = receive_screen_stream(&mut s, &state_s, &running_c);
    });

    let mut scr_client = TcpStream::connect(scr_addr).unwrap();
    let fake_jpeg = vec![0xFFu8, 0xD8, 0xFF, 0xE0, 0x01, 0x02, 0xFF, 0xD9];
    scr_client.write_all(&(fake_jpeg.len() as u32).to_be_bytes()).unwrap();
    scr_client.write_all(&fake_jpeg).unwrap();
    scr_client.flush().unwrap();
    drop(scr_client);
    t_scr.join().unwrap();
    running.store(false, Ordering::SeqCst);

    assert_eq!(state.lock().unwrap().latest_screen_jpeg.as_deref(), Some(fake_jpeg.as_slice()));
    let _ = std::fs::remove_dir_all(&tmp_dir);
}
