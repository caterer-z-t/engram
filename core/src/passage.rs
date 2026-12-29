//! lueur's own note types: a passage with its questions, and a single
//! multiple choice question. Either way one note is one card.

use anki_proto::generic;
use anki_proto::notes;
use anki_proto::notetypes;
use serde_json::json;
use serde_json::Value;

use crate::Engine;
use crate::Error;
use crate::Result;

/// A note type this app adds to every collection.
pub struct Quiz {
    /// What the editor calls it.
    pub kind: &'static str,
    pub name: &'static str,
    /// What earlier versions called it. Collections that have it are renamed.
    old_name: &'static str,
    /// The same on every device and in every file, so that copies are recognised
    /// as one type when they meet instead of being duplicated. Its fields use
    /// the numbers right after it.
    id: i64,
    fields: &'static [&'static str],
    template_name: &'static str,
    html: &'static str,
}

pub const PASSAGE: Quiz = Quiz {
    kind: "passage",
    name: "Passage",
    old_name: "MCAT Passage",
    id: 1_766_880_000_000,
    fields: &[
        "Title", "Passage", "Question 1", "Question 2", "Question 3", "Question 4", "Question 5",
        "Question 6", "Question 7", "Source",
    ],
    template_name: "Passage set",
    html: include_str!("../../passages/passage.html"),
};
pub const CHOICE: Quiz = Quiz {
    kind: "choice",
    name: "Multiple Choice",
    old_name: "",
    id: 1_766_880_000_100,
    fields: &["Question", "Source"],
    template_name: "Question",
    html: include_str!("../../passages/choice.html"),
};
pub const SAMPLE: &str = include_str!("../../passages/sample.json");

impl Quiz {
    /// "Passage" is a name that someone's own type may have too, so ours is
    /// known by its number and fields first.
    fn is(&self, nt: &notetypes::Notetype) -> bool {
        (nt.id == self.id || nt.name == self.name || nt.name == self.old_name)
            && nt.fields.iter().map(|f| f.name.as_str()).eq(self.fields.iter().copied())
    }
}

/// The editor's name for one of our note types, or "" for any other.
pub fn kind(nt: &notetypes::Notetype) -> &'static str {
    [PASSAGE, CHOICE].iter().find(|q| q.is(nt)).map_or("", |q| q.kind)
}

fn template(quiz: &Quiz, mode: &str) -> String {
    quiz.html.replace("__MODE__", mode).replace(
        "__SCRIPT__",
        concat!(
            include_str!("../../passages/parse.js"),
            include_str!("../../passages/passage.js")
        ),
    )
}

fn find(engine: &Engine, quiz: &Quiz) -> Result<Option<notetypes::Notetype>> {
    let names: notetypes::NotetypeNames =
        engine.anki("Notetypes.get_notetype_names", generic::Empty {})?;
    let mut found = None;
    for entry in names.entries {
        let nt: notetypes::Notetype =
            engine.anki("Notetypes.get_notetype", notetypes::NotetypeId { ntid: entry.id })?;
        if quiz.is(&nt) && (found.is_none() || nt.id == quiz.id) {
            found = Some(nt);
        }
    }
    Ok(found)
}

/// Add whichever of our note types the collection lacks.
pub fn ensure_notetypes(engine: &Engine) -> Result<Value> {
    ensure_occlusion(engine)?;
    Ok(json!({
        "passage": ensure_notetype(engine, &PASSAGE)?,
        "choice": ensure_notetype(engine, &CHOICE)?,
    }))
}

/// New collections come with Anki's image occlusion type, but older ones lack it.
fn ensure_occlusion(engine: &Engine) -> Result<()> {
    use notetypes::stock_notetype::OriginalStockKind::ImageOcclusion;
    let names: notetypes::NotetypeNames =
        engine.anki("Notetypes.get_notetype_names", generic::Empty {})?;
    for entry in names.entries {
        let nt: notetypes::Notetype =
            engine.anki("Notetypes.get_notetype", notetypes::NotetypeId { ntid: entry.id })?;
        if nt.config.is_some_and(|c| c.original_stock_kind == ImageOcclusion as i32) {
            return Ok(());
        }
    }
    let _ = engine.anki::<anki_proto::collection::OpChanges>(
        "ImageOcclusion.add_image_occlusion_notetype",
        generic::Empty {},
    )?;
    Ok(())
}

/// Return the note type, adding it if the collection lacks it.
fn ensure_notetype(engine: &Engine, quiz: &Quiz) -> Result<i64> {
    if let Some(mut nt) = find(engine, quiz)? {
        let id = nt.id;
        if nt.name == quiz.old_name {
            nt.name = quiz.name.into();
            let _ = engine.anki::<anki_proto::collection::OpChanges>("Notetypes.update_notetype", nt)?;
        }
        return Ok(id);
    }
    let base: generic::Json = engine.anki(
        "Notetypes.get_stock_notetype_legacy",
        notetypes::StockNotetype {
            kind: notetypes::stock_notetype::Kind::Basic as i32,
        },
    )?;
    let mut nt: Value =
        serde_json::from_slice(&base.json).map_err(|e| Error::input(e.to_string()))?;
    let field = nt["flds"][0].clone();
    nt["name"] = json!(quiz.name);
    nt["css"] = json!(include_str!("../../passages/passage.css"));
    nt["flds"] = quiz
        .fields
        .iter()
        .enumerate()
        .map(|(ord, name)| {
            let mut f = field.clone();
            f["name"] = json!(name);
            f["ord"] = json!(ord);
            f["id"] = json!(quiz.id + ord as i64 + 1);
            f
        })
        .collect();
    nt["tmpls"][0]["name"] = json!(quiz.template_name);
    nt["tmpls"][0]["id"] = json!(quiz.id);
    nt["tmpls"][0]["qfmt"] = json!(template(quiz, "test"));
    nt["tmpls"][0]["afmt"] = json!(template(quiz, "review"));
    nt["id"] = json!(quiz.id);
    nt["mod"] = json!(std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_secs());
    nt["usn"] = json!(-1); // not synced yet
    let added: notetypes::NotetypeId = engine.anki(
        "Notetypes.add_or_update_notetype",
        notetypes::AddOrUpdateNotetypeRequest {
            json: serde_json::to_vec(&nt).unwrap(),
            preserve_usn_and_mtime: true,
            skip_checks: false,
        },
    )?;
    Ok(added.ntid)
}

/// Add a passage. `fields` maps field names to HTML.
pub fn add(engine: &Engine, deck_id: i64, fields: &Value) -> Result<Value> {
    let notetype_id = ensure_notetype(engine, &PASSAGE)?;
    let values = PASSAGE
        .fields
        .iter()
        .map(|name| fields[*name].as_str().unwrap_or_default().to_string())
        .collect();
    let mut note: notes::Note =
        engine.anki("Notes.new_note", notetypes::NotetypeId { ntid: notetype_id })?;
    note.fields = values;
    let out: notes::AddNoteResponse = engine.anki(
        "Notes.add_note",
        notes::AddNoteRequest {
            note: Some(note),
            deck_id,
        },
    )?;
    Ok(json!({ "note": out.note_id }))
}

/// Write a deck file holding the note type and one sample passage, for
/// importing into the desktop app.
pub fn export_sample(engine: &Engine, out_path: &str) -> Result<()> {
    use anki_proto::import_export as ie;
    let mut deck: anki_proto::decks::Deck =
        engine.anki("Decks.new_deck", generic::Empty {})?;
    deck.name = "Passages".into();
    let deck: anki_proto::collection::OpChangesWithId = engine.anki("Decks.add_deck", deck)?;
    let sample: Value = serde_json::from_str(SAMPLE).unwrap();
    add(engine, deck.id, &sample)?;
    let _ = engine.anki::<generic::UInt32>(
        "ImportExport.export_anki_package",
        ie::ExportAnkiPackageRequest {
            out_path: out_path.into(),
            options: Some(ie::ExportAnkiPackageOptions {
                with_media: true,
                ..Default::default()
            }),
            limit: Some(ie::ExportLimit {
                limit: Some(ie::export_limit::Limit::DeckId(deck.id)),
            }),
        },
    )?;
    Ok(())
}
