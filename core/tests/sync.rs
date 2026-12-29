//! Two devices sharing a collection through a real sync server.

use std::path::Path;
use std::process::Child;
use std::process::Command;
use std::time::Duration;

use lueur_core::passage;
use lueur_core::Engine;
use serde_json::json;
use serde_json::Value;

struct Hub(Child);

impl Drop for Hub {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn start_hub(base: &Path) -> (Hub, String) {
    let port = std::net::TcpListener::bind("127.0.0.1:0").unwrap().local_addr().unwrap().port();
    let child = Command::new(env!("CARGO_BIN_EXE_lueur-hub"))
        .arg("serve")
        .env("SYNC_USER1", "tester:not-a-real-password")
        .env("SYNC_BASE", base)
        .env("SYNC_HOST", "127.0.0.1")
        .env("SYNC_PORT", port.to_string())
        .spawn()
        .unwrap();
    let hub = Hub(child);
    // An unoptimized hub takes several seconds to start, more on a busy Mac.
    for _ in 0..1200 {
        if std::net::TcpStream::connect(("127.0.0.1", port)).is_ok() {
            return (hub, format!("http://127.0.0.1:{port}/"));
        }
        std::thread::sleep(Duration::from_millis(50));
    }
    panic!("hub did not start");
}

fn device(folder: &Path) -> Engine {
    let engine = Engine::new("en").unwrap();
    engine.call("open", &json!({ "folder": folder })).unwrap();
    engine
}

fn call(e: &Engine, op: &str, args: Value) -> Value {
    e.call(op, &args).unwrap_or_else(|err| panic!("{op}: {err:?}"))
}

#[test]
fn passage_and_review_reach_the_other_device() {
    let tmp = tempfile::tempdir().unwrap();
    let (_hub, endpoint) = start_hub(&tmp.path().join("hub"));
    let phone = device(&tmp.path().join("phone"));
    let ipad = device(&tmp.path().join("ipad"));

    let sample: Value = serde_json::from_str(passage::SAMPLE).unwrap();
    call(&phone, "add_passage", json!({ "deck": 1, "fields": sample }));

    let login = json!({ "username": "tester", "password": "not-a-real-password", "endpoint": endpoint });
    let auth = json!({ "key": call(&phone, "login", login)["key"], "endpoint": endpoint });
    let full = |e: &Engine, upload: bool| {
        let first = call(e, "sync", auth.clone());
        assert_eq!(first["needs"], if upload { "upload" } else { "download" });
        let mut args = auth.clone();
        args["upload"] = json!(upload);
        args["media_usn"] = first["media_usn"].clone();
        call(e, "full_sync", args);
    };
    full(&phone, true);
    full(&ipad, false);

    // The whole set is one card, so it is scheduled together.
    call(&ipad, "select_deck", json!({ "id": 1 }));
    let next = call(&ipad, "next_card", json!({}));
    assert_eq!(next["counts"]["new"], 1);
    let card = &next["card"];
    assert!(card["question"].as_str().unwrap().contains("compound X"));
    assert_eq!(card["labels"].as_array().unwrap().len(), 4);

    // Easy graduates the card, so it is no longer due anywhere today.
    call(&ipad, "answer", json!({
        "card": card["id"], "states": card["states"], "rating": 4, "taken_ms": 1000,
    }));
    assert_eq!(call(&ipad, "sync", auth.clone())["needs"], "nothing");
    assert_eq!(call(&phone, "sync", auth.clone())["needs"], "nothing");
    call(&phone, "select_deck", json!({ "id": 1 }));
    assert_eq!(call(&phone, "next_card", json!({}))["card"], Value::Null);
}

#[test]
fn wrong_password_is_rejected() {
    let tmp = tempfile::tempdir().unwrap();
    let (_hub, endpoint) = start_hub(&tmp.path().join("hub"));
    let phone = device(&tmp.path().join("phone"));
    let err = phone
        .call("login", &json!({ "username": "tester", "password": "wrong", "endpoint": endpoint }))
        .unwrap_err();
    assert_eq!(err.kind, "SyncAuthError");
}

#[test]
fn adding_the_note_type_twice_keeps_one() {
    let tmp = tempfile::tempdir().unwrap();
    let engine = device(tmp.path());
    let a = call(&engine, "add_card_types", json!({}));
    let b = call(&engine, "add_card_types", json!({}));
    assert_eq!(a, b);
    let other = device(&tmp.path().join("other"));
    assert_eq!(a, call(&other, "add_card_types", json!({})), "same id everywhere");
}

#[test]
fn library_changes_sync_without_replacing_a_side() {
    let tmp = tempfile::tempdir().unwrap();
    let (_hub, endpoint) = start_hub(&tmp.path().join("hub"));
    let mac = device(&tmp.path().join("mac"));
    let phone = device(&tmp.path().join("phone"));
    call(&mac, "add_card_types", json!({}));
    let key = call(&mac, "login", json!({ "username": "tester", "password": "not-a-real-password", "endpoint": endpoint }));
    let auth = json!({ "key": key["key"], "endpoint": endpoint });
    let full = |e: &Engine, upload: bool| {
        let r = call(e, "sync", auth.clone());
        let mut a = auth.clone();
        a["upload"] = json!(upload);
        a["media_usn"] = r["media_usn"].clone();
        call(e, "full_sync", a);
        r["needs"].clone()
    };
    // Nobody has cards yet, so no device should ask which side to keep.
    assert_eq!(full(&mac, true), "download");
    assert_eq!(full(&phone, false), "download");

    // Work on the Mac.
    let types = call(&mac, "notetypes", json!({}));
    let named = |n: &str| types.as_array().unwrap().iter().find(|t| t["name"] == n).unwrap().clone();
    assert_eq!(named("Passage")["quiz"], "passage");
    let deck = call(&mac, "add_deck", json!({ "name": "Biochem" }))["id"].clone();
    let basic = named("Basic")["id"].clone();
    let image = call(&mac, "add_media", json!({ "name": "p.png", "base64": "iVBORw0KGgo=" }));
    let front = format!("Km <b>rises</b><img src=\"{}\">", image["name"].as_str().unwrap());
    let id = call(&mac, "save_note", json!({ "notetype": basic, "deck": deck, "fields": [front, "back"], "tags": "a b" }))["id"].clone();
    call(&mac, "set_deck_limits", json!({ "id": deck, "new": 7, "review": 80 }));
    let cloze = named("Cloze");
    let bad = mac.call("save_note", &json!({ "notetype": cloze["id"], "deck": deck, "fields": ["no blank", ""], "tags": "" }));
    assert!(bad.unwrap_err().message.contains("Cloze"));
    let empty = mac.call("save_note", &json!({ "notetype": basic, "deck": deck, "fields": ["", "x"], "tags": "" }));
    assert!(empty.unwrap_err().message.contains("Front"));
    assert_eq!(call(&mac, "sync", auth.clone())["needs"], "nothing");

    // It merges into the phone, which edits it.
    assert_eq!(call(&phone, "sync", auth.clone())["needs"], "nothing");
    let hits = call(&phone, "search", json!({ "text": "rises" }));
    assert_eq!((&hits["total"], &hits["notes"][0]["id"]), (&json!(1), &id));
    assert_eq!(call(&phone, "deck_limits", json!({ "id": deck }))["new"], 7);
    let note = call(&phone, "note", json!({ "id": id }));
    assert_eq!(note["tags"], "a b");
    call(&phone, "save_note", json!({ "id": id, "fields": ["Edited", "back"], "tags": "" }));
    call(&phone, "sync", auth.clone());
    call(&mac, "sync", auth.clone());
    assert_eq!(call(&mac, "note", json!({ "id": id }))["fields"][0], "Edited");
    call(&mac, "delete_note", json!({ "id": id }));
    assert_eq!(call(&mac, "search", json!({ "text": "" }))["total"], 0);
}

#[test]
fn cards_copy_from_an_anki_profile() {
    let tmp = tempfile::tempdir().unwrap();
    let profile = tmp.path().join("profile");
    let old = device(&profile);
    let sample: Value = serde_json::from_str(passage::SAMPLE).unwrap();
    call(&old, "add_passage", json!({ "deck": 1, "fields": sample }));
    std::fs::write(profile.join("collection.media/a.txt"), "x").unwrap();
    let card = call(&old, "next_card", json!({}))["card"].clone();
    call(&old, "answer", json!({ "card": card["id"], "states": card["states"], "rating": 4, "taken_ms": 1 }));
    call(&old, "close", json!({}));
    let before = std::fs::read(profile.join("collection.anki2")).unwrap();

    let new = device(&tmp.path().join("new"));
    call(&new, "add_card_types", json!({}));
    let out = call(&new, "copy_anki", json!({ "profile": profile, "folder": tmp.path().join("new") }));
    assert_eq!(out["added"], 1);
    assert_eq!(call(&new, "next_card", json!({}))["card"], Value::Null, "the review should come along");
    assert_eq!(call(&new, "copy_anki", json!({ "profile": profile, "folder": tmp.path().join("new") }))["added"], 0);
    let types = call(&new, "notetypes", json!({}));
    let ours = types.as_array().unwrap().iter().filter(|t| t["quiz"] != "").count();
    assert_eq!((ours, types.as_array().unwrap().len()), (3, 8), "{types}");
    let sample = concat!(env!("CARGO_MANIFEST_DIR"), "/../passages/Passages.apkg");
    assert_eq!(call(&new, "import", json!({ "path": sample }))["added"], 1);
    assert_eq!(call(&new, "notetypes", json!({})).as_array().unwrap().len(), 8);
    assert_eq!(std::fs::read(profile.join("collection.anki2")).unwrap(), before);
    assert!(tmp.path().join("new/collection.media/a.txt").exists());
    // A collection with cards of its own keeps them.
    let used = device(&tmp.path().join("used"));
    call(&used, "add_passage", json!({ "deck": 1, "fields": { "Title": "Mine" } }));
    let out = call(&used, "copy_anki", json!({ "profile": profile, "folder": tmp.path().join("used") }));
    assert_eq!(out["added"], 1);
    assert_eq!(call(&used, "search", json!({ "text": "" }))["total"], 2);
    let saved = tmp.path().join("backups");
    call(&new, "backup", json!({ "folder": saved }));
    assert_eq!(std::fs::read_dir(saved).unwrap().count(), 1);
}

/// An update of the app adds a type to collections that already sync.
#[test]
fn types_added_by_an_update_merge() {
    let tmp = tempfile::tempdir().unwrap();
    let (_hub, endpoint) = start_hub(&tmp.path().join("hub"));
    let mac = device(&tmp.path().join("mac"));
    let phone = device(&tmp.path().join("phone"));
    let login = json!({ "username": "tester", "password": "not-a-real-password", "endpoint": endpoint });
    let auth = json!({ "key": call(&mac, "login", login)["key"], "endpoint": endpoint });
    for (e, upload) in [(&mac, true), (&phone, false)] {
        let first = call(e, "sync", auth.clone());
        let mut args = auth.clone();
        args["upload"] = json!(upload);
        args["media_usn"] = first["media_usn"].clone();
        call(e, "full_sync", args);
    }

    let question = "Which organelle makes ATP?<br>A) Nucleus<br>B) Mitochondrion<br>Answer: B";
    for (e, source) in [(&mac, "mac"), (&phone, "phone")] {
        let id = call(e, "add_card_types", json!({}))["choice"].clone();
        let fields = [format!("{source}: {question}"), source.into()];
        call(e, "save_note", json!({ "notetype": id, "deck": 1, "fields": fields, "tags": "" }));
    }
    for e in [&mac, &phone, &mac] {
        assert_eq!(call(e, "sync", auth.clone())["needs"], "nothing", "no side should be replaced");
    }
    for e in [&mac, &phone] {
        let found = call(e, "search", json!({ "text": "\"note:Multiple Choice\"" }));
        assert_eq!(found["total"], 2);
        assert!(found["notes"][0]["title"].as_str().unwrap().ends_with("makes ATP?"), "{found}");
        assert_eq!(call(e, "notetypes", json!({})).as_array().unwrap().iter().filter(|t| t["quiz"] == "choice").count(), 1);
        call(e, "select_deck", json!({ "id": 1 }));
        let card = call(e, "next_card", json!({}))["card"].clone();
        assert!(card["question"].as_str().unwrap().contains("Mitochondrion"));
    }
}

#[test]
fn a_deck_lists_its_own_cards() {
    let tmp = tempfile::tempdir().unwrap();
    let e = device(tmp.path());
    let types = call(&e, "notetypes", json!({}));
    let basic = types.as_array().unwrap().iter().find(|t| t["name"] == "Basic").unwrap()["id"].clone();
    let deck = |name: &str| call(&e, "add_deck", json!({ "name": name }))["id"].clone();
    let (bio, cells, physics) = (deck("Bio"), deck("Bio::Cells"), deck("Physics"));
    let add = |deck: &Value, front: &str| {
        let args = json!({ "notetype": basic, "deck": deck, "fields": [front, "x"], "tags": "" });
        call(&e, "save_note", args)["id"].clone()
    };
    add(&bio, "enzyme");
    let nucleus = add(&cells, "nucleus");
    add(&physics, "force");
    let total = |deck: &Value, text: &str| call(&e, "search", json!({ "deck": deck, "text": text }))["total"].clone();
    assert_eq!((total(&bio, ""), total(&cells, ""), total(&physics, "")), (json!(2), json!(1), json!(1)));
    // An "or" must not reach outside the deck.
    assert_eq!(total(&bio, "enzyme or force"), 1);
    call(&e, "delete_note", json!({ "id": nucleus }));
    assert_eq!((total(&bio, ""), total(&cells, "")), (json!(1), json!(0)));
}

#[test]
fn classes_and_colors_reach_the_other_device() {
    let tmp = tempfile::tempdir().unwrap();
    let (_hub, endpoint) = start_hub(&tmp.path().join("hub"));
    let mac = device(&tmp.path().join("mac"));
    let phone = device(&tmp.path().join("phone"));
    let login = json!({ "username": "tester", "password": "not-a-real-password", "endpoint": endpoint });
    let auth = json!({ "key": call(&mac, "login", login)["key"], "endpoint": endpoint });
    for (e, upload) in [(&mac, true), (&phone, false)] {
        let first = call(e, "sync", auth.clone());
        let mut args = auth.clone();
        args["upload"] = json!(upload);
        args["media_usn"] = first["media_usn"].clone();
        call(e, "full_sync", args);
    }
    let sync = || for e in [&mac, &phone, &mac] {
        assert_eq!(call(e, "sync", auth.clone())["needs"], "nothing", "no side should be replaced");
    };
    let deck = |e: &Engine, id: &Value| {
        call(e, "decks", json!({})).as_array().unwrap().iter().find(|d| d["id"] == *id).cloned().unwrap_or_default()
    };
    let add = |e: &Engine, args: Value| call(e, "add_deck", args)["id"].clone();
    let card = |deck: &Value| {
        let types = call(&mac, "notetypes", json!({}));
        let basic = types.as_array().unwrap().iter().find(|t| t["name"] == "Basic").unwrap()["id"].clone();
        call(&mac, "save_note", json!({ "notetype": basic, "deck": deck, "fields": ["front", "back"], "tags": "" }));
    };

    let mcat = add(&mac, json!({ "name": "MCAT", "class": true }));
    let bio = add(&mac, json!({ "name": "Bio" }));
    let math = add(&mac, json!({ "name": "Math", "parent": mcat }));
    card(&bio);
    call(&mac, "move_deck", json!({ "id": bio, "to": mcat }));
    call(&mac, "color_deck", json!({ "id": mcat, "color": "green" }));
    call(&mac, "color_deck", json!({ "id": math, "color": "#0044ff" }));
    sync();
    let got = |id: &Value| {
        let d = deck(&phone, id);
        (d["path"].clone(), d["class"].clone(), d["color"].clone(), d["tint"].clone())
    };
    assert_eq!(got(&mcat), (json!("MCAT"), json!(true), json!("green"), json!("green")));
    assert_eq!(got(&bio), (json!("MCAT::Bio"), json!(false), json!(""), json!("green")), "colored like its class");
    assert_eq!(got(&math), (json!("MCAT::Math"), json!(false), json!("#0044ff"), json!("#0044ff")));
    assert_eq!(deck(&phone, &mcat)["total"], 1);

    // Studying a deck saves it again, which must not drop its color.
    call(&phone, "select_deck", json!({ "id": mcat }));
    let next = call(&phone, "next_card", json!({}))["card"].clone();
    call(&phone, "answer", json!({ "card": next["id"], "states": next["states"], "rating": 4, "taken_ms": 1 }));
    // A card in the wrong deck can move, and keeps the review it just had.
    let note = next["note"].clone();
    call(&phone, "move_notes", json!({ "ids": [note], "deck": math }));
    sync();
    let found = call(&mac, "search", json!({ "deck": math, "text": "" }));
    assert_eq!((&found["total"], &found["notes"][0]["deck"]), (&json!(1), &math));
    assert_eq!(call(&mac, "search", json!({ "text": "is:review" }))["total"], 1);
    call(&phone, "move_notes", json!({ "ids": [note], "deck": bio }));
    // Renaming keeps a deck where it is, and an emptied class stays a class.
    call(&phone, "rename_deck", json!({ "id": bio, "name": "Biology" }));
    call(&phone, "move_deck", json!({ "id": math, "to": 0 }));
    assert!(phone.call("move_deck", &json!({ "id": mcat, "to": bio })).is_err(), "not into itself");
    sync();
    assert_eq!(deck(&mac, &bio)["path"], "MCAT::Biology");
    assert_eq!((&deck(&mac, &math)["path"], &deck(&mac, &math)["color"]), (&json!("Math"), &json!("#0044ff")));
    assert_eq!(deck(&mac, &mcat)["color"], "green");
    call(&mac, "move_deck", json!({ "id": bio, "to": 0 }));
    assert_eq!(deck(&mac, &mcat)["class"], true);

    // Taking a class away keeps its decks and every card.
    call(&mac, "move_deck", json!({ "id": bio, "to": mcat }));
    call(&mac, "remove_class", json!({ "id": mcat }));
    call(&mac, "color_deck", json!({ "id": math, "color": "" }));
    sync();
    assert_eq!(deck(&phone, &mcat), Value::Null);
    assert_eq!((&deck(&phone, &bio)["path"], &deck(&phone, &bio)["total"]), (&json!("Biology"), &json!(1)));
    assert_eq!(deck(&phone, &math)["tint"], "");

    // Classes go inside classes, and decks with one name can be in each.
    let mcat = add(&mac, json!({ "name": "MCAT", "class": true }));
    call(&mac, "color_deck", json!({ "id": mcat, "color": "blue" }));
    let exam1 = add(&mac, json!({ "name": "Practice exam 1", "parent": mcat, "class": true }));
    let exam2 = add(&mac, json!({ "name": "Practice exam 2", "class": true }));
    let cars1 = add(&mac, json!({ "name": "CARS", "parent": exam1 }));
    let cars2 = add(&mac, json!({ "name": "CARS", "parent": exam2 }));
    card(&cars1);
    card(&cars2);
    call(&mac, "move_deck", json!({ "id": exam2, "to": mcat }));
    sync();
    let path = |id: &Value| deck(&phone, id)["path"].clone();
    assert_eq!(path(&cars1), "MCAT::Practice exam 1::CARS");
    assert_eq!(path(&cars2), "MCAT::Practice exam 2::CARS", "a class brings its decks");
    assert_eq!((&deck(&phone, &cars2)["tint"], &deck(&phone, &mcat)["total"]), (&json!("blue"), &json!(2)));
    assert_eq!(deck(&phone, &exam2)["class"], true);
    assert!(phone.call("move_deck", &json!({ "id": mcat, "to": exam1 })).is_err(), "not into a class inside it");
    call(&phone, "rename_deck", json!({ "id": mcat, "name": "Med school" }));
    call(&phone, "remove_class", json!({ "id": exam1 }));
    sync();
    assert_eq!(deck(&mac, &cars1)["path"], "Med school::CARS");
    assert_eq!(deck(&mac, &cars2)["path"], "Med school::Practice exam 2::CARS");
    // Two of the same name can't share a place, and neither is lost.
    call(&mac, "remove_class", json!({ "id": exam2 }));
    assert_eq!(deck(&mac, &mcat)["total"], 2);
    assert_ne!(deck(&mac, &cars1)["path"], deck(&mac, &cars2)["path"]);

    // One with cards of its own turns into an ordinary deck.
    let physics = add(&mac, json!({ "name": "Physics", "class": true }));
    card(&physics);
    call(&mac, "remove_class", json!({ "id": physics }));
    assert_eq!((&deck(&mac, &physics)["class"], &deck(&mac, &physics)["own"]), (&json!(false), &json!(1)));
}

#[test]
fn statistics_count_reviews_from_every_device() {
    let tmp = tempfile::tempdir().unwrap();
    let (_hub, endpoint) = start_hub(&tmp.path().join("hub"));
    let mac = device(&tmp.path().join("mac"));
    let phone = device(&tmp.path().join("phone"));
    let basic = call(&mac, "notetypes", json!({})).as_array().unwrap().iter().find(|t| t["name"] == "Basic").unwrap()["id"].clone();
    let class = call(&mac, "add_deck", json!({ "name": "MCAT", "class": true }))["id"].clone();
    let bio = call(&mac, "add_deck", json!({ "name": "Bio", "parent": class }))["id"].clone();
    let other = call(&mac, "add_deck", json!({ "name": "Other" }))["id"].clone();
    for (deck, front) in [(&bio, "a"), (&bio, "b"), (&other, "c")] {
        call(&mac, "save_note", json!({ "notetype": basic, "deck": deck, "fields": [front, "back"], "tags": "" }));
    }
    let empty = call(&mac, "stats", json!({ "deck": 0 }));
    assert_eq!((&empty["streak"], &empty["cards"]["new"]), (&json!(0), &json!(3)));
    assert_eq!(empty["history"], json!([]));

    let auth = call(&mac, "login", json!({ "username": "tester", "password": "not-a-real-password", "endpoint": endpoint }));
    let auth = json!({ "key": auth["key"], "endpoint": endpoint });
    let sync = |e: &Engine| {
        let r = call(e, "sync", auth.clone());
        if r["needs"] != "nothing" {
            call(e, "full_sync", json!({ "key": auth["key"], "endpoint": endpoint, "upload": r["needs"] == "upload", "media_usn": r["media_usn"] }));
        }
    };
    sync(&mac);
    sync(&phone);
    let study = |e: &Engine, deck: &Value, rating: i64| {
        call(e, "select_deck", json!({ "id": deck }));
        let card = call(e, "next_card", json!({}))["card"].clone();
        call(e, "answer", json!({ "card": card["id"], "states": card["states"], "rating": rating, "taken_ms": 3000 }));
    };
    study(&phone, &bio, 4);
    sync(&phone);
    sync(&mac);
    study(&mac, &other, 1);

    let all = call(&mac, "stats", json!({ "deck": 0 }));
    assert_eq!(all["today"], json!({ "answers": 2, "correct": 1, "seconds": 6 }));
    assert_eq!(all["streak"], 1);
    assert_eq!(all["history"], json!([{ "day": 0, "learning": 2, "review": 0, "seconds": 6 }]));
    assert_eq!(all["month"]["answers"], json!([1, 0, 0, 1]));
    assert_eq!(all["cards"], json!({ "new": 1, "learning": 1, "young": 1, "mature": 0, "paused": 0 }));
    let hours = all["all"]["hours"].as_array().unwrap();
    assert_eq!((hours.len(), hours.iter().map(|h| h["total"].as_i64().unwrap()).sum::<i64>()), (24, 2));
    // The learning card is due today, and the easy one in some days.
    let due: Vec<i64> = all["due"].as_array().unwrap().iter().map(|n| n.as_i64().unwrap()).collect();
    assert_eq!((due.len(), due[0], due.iter().sum::<i64>()), (30, 1, 2));

    // A class counts the decks in it, and nothing else.
    let class = call(&mac, "stats", json!({ "deck": class }));
    assert_eq!(class["today"], json!({ "answers": 1, "correct": 1, "seconds": 3 }));
    assert_eq!(class["cards"]["new"], 1);
}

#[test]
fn image_occlusion_makes_a_card_for_each_part() {
    let tmp = tempfile::tempdir().unwrap();
    let e = device(&tmp.path().join("mac"));
    call(&e, "add_card_types", json!({}));
    let types = call(&e, "notetypes", json!({}));
    let kinds: Vec<_> = types.as_array().unwrap().iter().filter(|t| t["quiz"] == "occlusion").collect();
    assert_eq!(kinds.len(), 1, "the type Anki comes with isn't added twice");
    assert_eq!((&kinds[0]["places"], &kinds[0]["cloze"]), (&json!([0, 1]), &json!(false)));
    let deck = call(&e, "add_deck", json!({ "name": "Heart" }))["id"].clone();
    let part = |n: i32, left: &str| format!("{{{{c{n}::image-occlusion:rect:left={left}:top=.1:width=.2:height=.1:oi=1}}}}<br>");
    let image = "<img src=\"heart.png\">";
    let save = |boxes: String, id: Value| {
        let mut args = json!({ "notetype": kinds[0]["id"], "deck": deck, "fields": [boxes, image, "", "", ""], "tags": "" });
        if !id.is_null() { args["id"] = id; }
        e.call("save_note", &args)
    };
    assert!(save("".into(), Value::Null).is_err(), "nothing is hidden");
    let note = save(part(1, ".1") + &part(2, ".4") + &part(2, ".7"), Value::Null).unwrap()["id"].clone();
    let total = || call(&e, "decks", json!({})).as_array().unwrap().iter().find(|d| d["id"] == deck).unwrap()["total"].clone();
    assert_eq!(total(), 2, "parts with the same number share a card");

    call(&e, "select_deck", json!({ "id": deck }));
    let card = call(&e, "next_card", json!({}))["card"].clone();
    let (question, answer) = (card["question"].as_str().unwrap(), card["answer"].as_str().unwrap());
    assert_eq!(question.matches(r#"class="cloze" data-ordinal="1" data-shape="rect""#).count(), 1);
    assert_eq!(question.matches("class=\"cloze-inactive\"").count(), 2);
    assert!(question.contains("anki.imageOcclusion.setup()") && question.contains("heart.png"));
    assert_eq!(answer.matches("class=\"cloze-highlight\"").count(), 1);
    call(&e, "answer", json!({ "card": card["id"], "states": card["states"], "rating": 4, "taken_ms": 1 }));

    // Lists name it by its text, never by the boxes.
    let title = || call(&e, "search", json!({ "text": "", "deck": deck }))["notes"][0]["title"].clone();
    assert_eq!(title(), "Image with hidden parts");
    // Taking a part away takes its card away, and the other keeps its review.
    save(part(1, ".2") + &part(3, ".7"), note.clone()).unwrap();
    assert_eq!(total(), 2);
    save(part(1, ".2"), note).unwrap();
    assert_eq!(total(), 1);
    assert_eq!(call(&e, "search", json!({ "text": "is:review" }))["total"], 1);
}

/// Earlier versions called the passage type "MCAT Passage".
#[test]
fn passages_from_earlier_versions_are_renamed() {
    let tmp = tempfile::tempdir().unwrap();
    let (_hub, endpoint) = start_hub(&tmp.path().join("hub"));
    let mac = device(&tmp.path().join("mac"));
    let phone = device(&tmp.path().join("phone"));
    let login = json!({ "username": "tester", "password": "not-a-real-password", "endpoint": endpoint });
    let auth = json!({ "key": call(&mac, "login", login)["key"], "endpoint": endpoint });

    let old = concat!(env!("CARGO_MANIFEST_DIR"), "/tests/passages-before-rename.apkg");
    assert_eq!(call(&mac, "import", json!({ "path": old }))["added"], 1);
    for (e, upload) in [(&mac, true), (&phone, false)] {
        let first = call(e, "sync", auth.clone());
        let mut args = auth.clone();
        args["upload"] = json!(upload);
        args["media_usn"] = first["media_usn"].clone();
        call(e, "full_sync", args);
    }
    let names = |e: &Engine| -> Vec<(String, String)> {
        let types = call(e, "notetypes", json!({}));
        types.as_array().unwrap().iter().filter(|t| t["name"].as_str().unwrap().contains("Passage"))
            .map(|t| (t["name"].as_str().unwrap().into(), t["quiz"].as_str().unwrap().into())).collect()
    };
    assert_eq!(names(&phone), [("MCAT Passage".to_string(), "passage".to_string())]);

    // Both devices get the update, in either order.
    for e in [&phone, &mac] {
        call(e, "add_card_types", json!({}));
        assert_eq!(names(e), [("Passage".to_string(), "passage".to_string())]);
    }
    for e in [&mac, &phone, &mac] {
        assert_eq!(call(e, "sync", auth.clone())["needs"], "nothing", "no side should be replaced");
    }
    for e in [&mac, &phone] {
        assert_eq!(names(e), [("Passage".to_string(), "passage".to_string())]);
        let found = call(e, "search", json!({ "text": "note:Passage" }));
        assert_eq!(found["total"], 1, "{found}");
    }
}
