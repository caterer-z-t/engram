//! Adding, editing, finding and importing cards.

use std::path::Path;

use anki_proto::cards;
use anki_proto::collection as col;
use anki_proto::deck_config as dconf;
use anki_proto::decks;
use anki_proto::generic;
use anki_proto::image_occlusion as io;
use anki_proto::import_export as ie;
use anki_proto::media;
use anki_proto::notes;
use anki_proto::notes::note_fields_check_response::State;
use anki_proto::notetypes;
use anki_proto::notetypes::notetype::config::Kind;
use anki_proto::notetypes::stock_notetype::OriginalStockKind;
use anki_proto::search;
use serde_json::json;
use serde_json::Value;

use crate::int;
use crate::passage;
use crate::text;
use crate::Engine;
use crate::Error;
use crate::Result;

/// Run one of this module's operations, or return None if `op` isn't one.
pub(crate) fn call(e: &Engine, op: &str, args: &Value) -> Option<Result<Value>> {
    Some(match op {
        "notetypes" => notetypes(e),
        "note" => note(e, args),
        "save_note" => save_note(e, args),
        "delete_note" => delete_note(e, args),
        "move_notes" => move_notes(e, args),
        "search" => search(e, args),
        "add_media" => add_media(e, args),
        "delete_deck" => delete_deck(e, args),
        "deck_limits" => deck_limits(e, args),
        "set_deck_limits" => set_deck_limits(e, args),
        "import" => import(e, args),
        "copy_anki" => copy_anki(e, args),
        "backup" => backup(e, args),
        _ => return None,
    })
}

fn get_notetype(e: &Engine, ntid: i64) -> Result<notetypes::Notetype> {
    e.anki("Notetypes.get_notetype", notetypes::NotetypeId { ntid })
}

fn field_names(nt: &notetypes::Notetype) -> Vec<&str> {
    nt.fields.iter().map(|f| f.name.as_str()).collect()
}

fn notetypes(e: &Engine) -> Result<Value> {
    let names: notetypes::NotetypeNames =
        e.anki("Notetypes.get_notetype_names", generic::Empty {})?;
    let mut out = vec![];
    for entry in names.entries {
        let nt = get_notetype(e, entry.id)?;
        let config = nt.config.clone().unwrap_or_default();
        // Drawing boxes on an image has an editor of its own.
        let places = occlusion_places(e, &nt)?;
        out.push(json!({
            "id": nt.id, "name": nt.name, "fields": field_names(&nt),
            "cloze": config.kind == Kind::Cloze as i32 && places.is_none(),
            "quiz": if places.is_some() { "occlusion" } else { passage::kind(&nt) },
            "places": places,
        }));
    }
    Ok(Value::Array(out))
}

/// Which fields of an image occlusion type hold the boxes and the image, or
/// None for any other type.
fn occlusion_places(e: &Engine, nt: &notetypes::Notetype) -> Result<Option<[usize; 2]>> {
    let kind = nt.config.as_ref().map(|c| c.original_stock_kind);
    if kind != Some(OriginalStockKind::ImageOcclusion as i32) {
        return Ok(None);
    }
    let out: io::GetImageOcclusionFieldsResponse = e.anki(
        "ImageOcclusion.get_image_occlusion_fields",
        io::GetImageOcclusionFieldsRequest { notetype_id: nt.id },
    )?;
    let f = out.fields.unwrap_or_default();
    Ok(Some([f.occlusions as usize, f.image as usize]))
}

/// Remove the cards of boxes that were taken off an image. Anki would keep them
/// and ask about nothing.
fn drop_unused_cards(e: &Engine, note: notes::Note) -> Result<()> {
    let nid = note.id;
    let used: notes::ClozeNumbersInNoteResponse = e.anki("Notes.cloze_numbers_in_note", note)?;
    let mut unused = vec![];
    for cid in card_ids(e, format!("nid:{nid}"))? {
        let card: cards::Card = e.anki("Cards.get_card", cards::CardId { cid })?;
        if !used.numbers.contains(&(card.template_idx + 1)) {
            unused.push(cid);
        }
    }
    if !unused.is_empty() && !used.numbers.is_empty() {
        let _ = e.anki::<col::OpChangesWithCount>(
            "Cards.remove_cards",
            cards::RemoveCardsRequest { card_ids: unused },
        )?;
    }
    Ok(())
}

fn note(e: &Engine, args: &Value) -> Result<Value> {
    let note: notes::Note = e.anki("Notes.get_note", notes::NoteId { nid: int(args, "id")? })?;
    let nt = get_notetype(e, note.notetype_id)?;
    Ok(json!({
        "id": note.id, "notetype": nt.id, "names": field_names(&nt),
        "fields": note.fields, "tags": note.tags.join(" "),
    }))
}

/// Add a note, or change one when "id" is given.
fn save_note(e: &Engine, args: &Value) -> Result<Value> {
    let editing = args["id"].as_i64();
    let mut note: notes::Note = match editing {
        Some(nid) => e.anki("Notes.get_note", notes::NoteId { nid })?,
        None => e.anki("Notes.new_note", notetypes::NotetypeId { ntid: int(args, "notetype")? })?,
    };
    let fields: Vec<String> = serde_json::from_value(args["fields"].clone())
        .map_err(|err| Error::input(err.to_string()))?;
    if fields.len() != note.fields.len() {
        return Err(Error::input("The card type changed. Close this card and open it again."));
    }
    note.fields = fields;
    note.tags = text(args, "tags")?.split_whitespace().map(String::from).collect();

    let check: notes::NoteFieldsCheckResponse = e.anki("Notes.note_fields_check", note.clone())?;
    match check.state() {
        State::Empty => {
            let nt = get_notetype(e, note.notetype_id)?;
            let first = field_names(&nt).first().copied().unwrap_or("first field").to_string();
            return Err(Error::input(format!("Fill in \"{first}\" first.")));
        }
        State::MissingCloze => {
            return Err(Error::input("Hide at least one word: select it, then press Cloze."))
        }
        State::NotetypeNotCloze | State::FieldNotCloze => {
            return Err(Error::input("Cloze blanks only work in the Text field of a Cloze card."))
        }
        State::Normal | State::Duplicate => {}
    }
    let duplicate = check.state() == State::Duplicate;
    if editing.is_some() {
        let _ = e.anki::<col::OpChanges>(
            "Notes.update_notes",
            notes::UpdateNotesRequest { notes: vec![note.clone()], skip_undo_entry: false },
        )?;
        if occlusion_places(e, &get_notetype(e, note.notetype_id)?)?.is_some() {
            drop_unused_cards(e, note)?;
        }
        return Ok(json!({ "id": editing, "duplicate": duplicate }));
    }
    let out: notes::AddNoteResponse = e.anki(
        "Notes.add_note",
        notes::AddNoteRequest { note: Some(note), deck_id: int(args, "deck")? },
    )?;
    Ok(json!({ "id": out.note_id, "duplicate": duplicate }))
}

fn delete_note(e: &Engine, args: &Value) -> Result<Value> {
    let _ = e.anki::<col::OpChangesWithCount>(
        "Notes.remove_notes",
        notes::RemoveNotesRequest { note_ids: vec![int(args, "id")?], card_ids: vec![] },
    )?;
    Ok(Value::Null)
}

fn card_ids(e: &Engine, search: String) -> Result<Vec<i64>> {
    let found: search::SearchResponse =
        e.anki("Search.search_cards", search::SearchRequest { search, order: None })?;
    Ok(found.ids)
}

/// Move all cards of the notes "ids" to "deck". They keep their schedule.
fn move_notes(e: &Engine, args: &Value) -> Result<Value> {
    let ids: Vec<i64> = serde_json::from_value(args["ids"].clone())
        .map_err(|err| Error::input(err.to_string()))?;
    if ids.is_empty() {
        return Ok(Value::Null);
    }
    let ids = ids.iter().map(i64::to_string).collect::<Vec<_>>().join(",");
    let _ = e.anki::<col::OpChangesWithCount>(
        "Cards.set_deck",
        cards::SetDeckRequest { card_ids: card_ids(e, format!("nid:{ids}"))?, deck_id: int(args, "deck")? },
    )?;
    Ok(Value::Null)
}

/// Find notes using Anki's search language, newest first. "deck" limits it to
/// one deck and the decks inside it.
fn search(e: &Engine, args: &Value) -> Result<Value> {
    const LIMIT: usize = 300;
    let mut query = text(args, "text")?.trim().to_string();
    if let Some(did) = args["deck"].as_i64() {
        let ids = family(&e.decks()?, did);
        query = if query.is_empty() { format!("did:{ids}") } else { format!("did:{ids} ({query})") };
    }
    let found: search::SearchResponse = e.anki(
        "Search.search_notes",
        search::SearchRequest { search: query, order: None },
    )?;
    let mut ids = found.ids;
    ids.sort_unstable_by(|a, b| b.cmp(a));
    let total = ids.len();
    let mut types = std::collections::HashMap::new();
    let mut out = vec![];
    for nid in ids.into_iter().take(LIMIT) {
        let note: notes::Note = e.anki("Notes.get_note", notes::NoteId { nid })?;
        if !types.contains_key(&note.notetype_id) {
            let nt = get_notetype(e, note.notetype_id)?;
            types.insert(note.notetype_id, (nt.name.clone(), passage::kind(&nt), occlusion_places(e, &nt)?));
        }
        let (kind, quiz, places) = &types[&note.notetype_id];
        // A question's choices are on the lines after it.
        let question = *quiz == passage::CHOICE.kind;
        let first = |f: &str| if question { f.split("<br>").next().unwrap_or(f).to_string() } else { f.to_string() };
        let hidden = |i: usize| places.is_some_and(|p| p.contains(&i));
        let title = (note.fields.iter().enumerate())
            .filter(|(i, _)| !hidden(*i))
            .map(|(_, f)| plain(&first(f)))
            .find(|t| !t.is_empty())
            .or_else(|| places.map(|_| "Image with hidden parts".to_string()));
        let deck = match card_ids(e, format!("nid:{nid}"))?.first() {
            Some(&cid) => {
                let card: cards::Card = e.anki("Cards.get_card", cards::CardId { cid })?;
                // A card on loan to a filtered deck still belongs to its own.
                if card.original_deck_id != 0 { card.original_deck_id } else { card.deck_id }
            }
            None => 0,
        };
        out.push(json!({ "id": nid, "title": title.unwrap_or_default(), "kind": kind, "deck": deck }));
    }
    Ok(json!({ "total": total, "notes": out }))
}

/// The IDs of a deck and the decks inside it, separated by commas.
pub(crate) fn family(decks: &Value, did: i64) -> String {
    let decks = decks.as_array().map(Vec::as_slice).unwrap_or_default();
    let level = |d: &Value| d["level"].as_i64().unwrap_or_default();
    // Decks are listed with their children right after them, one level deeper.
    let mut rest = decks.iter().skip_while(|d| d["id"].as_i64() != Some(did));
    let top = rest.next().map(level).unwrap_or_default();
    let mut ids = vec![did.to_string()];
    ids.extend(rest.take_while(|d| level(d) > top).map(|d| d["id"].to_string()));
    ids.join(",")
}

/// A field's text on one line, for lists.
fn plain(html: &str) -> String {
    let html = anki::text::html_to_text_line(html, true);
    // A list shows LaTeX and Markdown as typed, but these marks would only be in the way.
    let html = ["\\(", "\\)", "\\[", "\\]", "**"].iter().fold(html.into_owned(), |s, mark| s.replace(mark, ""));
    html.split_whitespace().collect::<Vec<_>>().join(" ").chars().take(200).collect()
}

fn add_media(e: &Engine, args: &Value) -> Result<Value> {
    let data: Vec<u8> = anki_base64(text(args, "base64")?)?;
    let name: generic::String = e.anki(
        "Media.add_media_file",
        media::AddMediaFileRequest { desired_name: text(args, "name")?.into(), data },
    )?;
    Ok(json!({ "name": name.val }))
}

fn anki_base64(s: &str) -> Result<Vec<u8>> {
    use base64::Engine as _;
    base64::prelude::BASE64_STANDARD.decode(s).map_err(|e| Error::input(e.to_string()))
}

fn delete_deck(e: &Engine, args: &Value) -> Result<Value> {
    let _ = e.anki::<col::OpChangesWithCount>(
        "Decks.remove_decks",
        decks::DeckIds { dids: vec![int(args, "id")?] },
    )?;
    Ok(Value::Null)
}

/// The settings group a deck uses, in Anki's older JSON form.
fn deck_config(e: &Engine, args: &Value) -> Result<Value> {
    let parse = |j: generic::Json| {
        serde_json::from_slice::<Value>(&j.json).map_err(|err| Error::input(err.to_string()))
    };
    let deck = parse(e.anki("Decks.get_deck_legacy", decks::DeckId { did: int(args, "id")? })?)?;
    let dcid = deck["conf"].as_i64().ok_or_else(|| Error::input("This deck has no limits."))?;
    parse(e.anki("DeckConfig.get_deck_config_legacy", dconf::DeckConfigId { dcid })?)
}

fn deck_limits(e: &Engine, args: &Value) -> Result<Value> {
    let c = deck_config(e, args)?;
    Ok(json!({ "group": c["name"], "new": c["new"]["perDay"], "review": c["rev"]["perDay"] }))
}

fn set_deck_limits(e: &Engine, args: &Value) -> Result<Value> {
    let mut c = deck_config(e, args)?;
    c["new"]["perDay"] = json!(int(args, "new")?.clamp(0, 9999));
    c["rev"]["perDay"] = json!(int(args, "review")?.clamp(0, 9999));
    let json = serde_json::to_vec(&c).unwrap();
    let _ = e.anki::<dconf::DeckConfigId>(
        "DeckConfig.add_or_update_deck_config_legacy",
        generic::Json { json },
    )?;
    Ok(Value::Null)
}

/// Add the cards in an .apkg file, keeping their schedule.
fn import(e: &Engine, args: &Value) -> Result<Value> {
    let out: ie::ImportResponse = e.anki(
        "ImportExport.import_anki_package",
        ie::ImportAnkiPackageRequest {
            package_path: text(args, "path")?.into(),
            options: Some(ie::ImportAnkiPackageOptions {
                with_scheduling: true,
                with_deck_configs: true,
                ..Default::default()
            }),
        },
    )?;
    let log = out.log.unwrap_or_default();
    Ok(json!({ "found": log.found_notes, "added": log.new.len() }))
}

/// Bring in the cards of a desktop Anki profile. Only reads from the profile:
/// it is copied first. The copy is merged into this collection, or simply takes
/// its place when there is nothing here yet, which keeps every Anki setting.
fn copy_anki(e: &Engine, args: &Value) -> Result<Value> {
    let profile = Path::new(text(args, "profile")?);
    let busy = profile.join("collection.anki2-wal");
    if busy.metadata().is_ok_and(|m| m.len() > 0) {
        return Err(Error::input("Anki is open. Quit it, then try again."));
    }
    let io = |err: std::io::Error| Error::input(err.to_string());
    let tmp = std::env::temp_dir().join(format!("lueur-copy-{}", std::process::id()));
    let work = || {
        let media = tmp.join("collection.media");
        std::fs::create_dir_all(&media).map_err(io)?;
        std::fs::copy(profile.join("collection.anki2"), tmp.join("collection.anki2")).map_err(io)?;
        if let Ok(files) = std::fs::read_dir(profile.join("collection.media")) {
            for file in files.flatten().filter(|f| f.path().is_file()) {
                std::fs::copy(file.path(), media.join(file.file_name())).map_err(io)?;
            }
        }
        let copy = Engine::new("en")?;
        copy.call("open", &json!({ "folder": tmp }))?;
        if e.is_empty()? && e.decks()?.as_array().is_some_and(|d| d.len() <= 1) {
            passage::ensure_notetypes(&copy)?;
            let cards = copy.call("search", &json!({ "text": "" }))?["total"].clone();
            copy.call("close", &Value::Null)?;
            let folder = Path::new(text(args, "folder")?);
            e.call("close", &Value::Null)?;
            let replace = || {
                let target = folder.join("collection.media");
                std::fs::create_dir_all(&target)?;
                for file in std::fs::read_dir(&media)? {
                    let file = file?;
                    std::fs::copy(file.path(), target.join(file.file_name()))?;
                }
                std::fs::copy(tmp.join("collection.anki2"), folder.join("collection.anki2"))
            };
            let replaced = replace().map_err(io);
            e.open(folder)?;
            replaced?;
            return Ok(json!({ "found": cards, "added": cards }));
        }
        let package = tmp.join("cards.apkg").to_string_lossy().into_owned();
        let _ = copy.anki::<generic::UInt32>(
            "ImportExport.export_anki_package",
            ie::ExportAnkiPackageRequest {
                out_path: package.clone(),
                options: Some(ie::ExportAnkiPackageOptions {
                    with_scheduling: true,
                    with_deck_configs: true,
                    with_media: true,
                    legacy: false,
                }),
                limit: Some(ie::ExportLimit {
                    limit: Some(ie::export_limit::Limit::WholeCollection(generic::Empty {})),
                }),
            },
        )?;
        copy.call("close", &Value::Null)?;
        import(e, &json!({ "path": package }))
    };
    let result = work();
    let _ = std::fs::remove_dir_all(&tmp);
    result
}

/// Save a dated copy, at most one per half hour. Anki thins out old ones.
fn backup(e: &Engine, args: &Value) -> Result<Value> {
    let folder = text(args, "folder")?;
    std::fs::create_dir_all(folder).map_err(|err| Error::input(err.to_string()))?;
    let made: generic::Bool = e.anki(
        "Collection.create_backup",
        col::CreateBackupRequest {
            backup_folder: folder.into(),
            force: false,
            wait_for_completion: true,
        },
    )?;
    Ok(json!({ "made": made.val }))
}
