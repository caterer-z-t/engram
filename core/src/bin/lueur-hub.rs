//! The sync server that runs on the Mac, plus small setup helpers.

use std::io::Read;

use anki::sync::http_server::SimpleServer;
use lueur_core::passage;
use lueur_core::Engine;
use pbkdf2::password_hash::PasswordHasher;
use pbkdf2::password_hash::SaltString;
use pbkdf2::Pbkdf2;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.iter().map(String::as_str).collect::<Vec<_>>().as_slice() {
        ["serve"] => {
            if std::env::var("RUST_LOG").is_err() {
                std::env::set_var("RUST_LOG", "anki=info");
            }
            anki::log::set_global_logger(None).unwrap();
            println!("{}", SimpleServer::run());
            std::process::exit(1);
        }
        // Reads the password from standard input so it never shows up in the process list.
        ["hash-password"] => {
            let mut password = String::new();
            std::io::stdin().read_to_string(&mut password).unwrap();
            let mut salt = [0u8; 16];
            std::fs::File::open("/dev/urandom").unwrap().read_exact(&mut salt).unwrap();
            let salt = SaltString::encode_b64(&salt).unwrap();
            let password = password.trim_end_matches('\n');
            println!("{}", Pbkdf2.hash_password(password.as_bytes(), &salt).unwrap());
        }
        ["export-sample", out] => {
            let folder = std::env::temp_dir().join(format!("lueur-{}", std::process::id()));
            let engine = Engine::new("en").unwrap();
            let run = || {
                engine.call("open", &serde_json::json!({ "folder": folder }))?;
                passage::export_sample(&engine, out)
            };
            let result = run();
            let _ = std::fs::remove_dir_all(&folder);
            if let Err(e) = result {
                eprintln!("{}", e.message);
                std::process::exit(1);
            }
            println!("Wrote {out}");
        }
        _ => {
            eprintln!("usage: lueur-hub serve | hash-password | export-sample <file.apkg>");
            std::process::exit(2);
        }
    }
}
