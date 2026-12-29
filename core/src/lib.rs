//! Anki's engine behind a small JSON interface that Swift can call.

mod classes;
mod ffi;
mod library;
pub mod passage;
mod stats;

use std::path::Path;

use anki::backend::init_backend;
use anki::backend::Backend;
use anki_proto::backend::backend_error::Kind;
use anki_proto::backend::BackendError;
use anki_proto::backend::BackendInit;
use anki_proto::card_rendering as render;
use anki_proto::card_rendering::av_tag;
use anki_proto::card_rendering::rendered_template_node;
use anki_proto::collection as col;
use anki_proto::decks;
use anki_proto::generic;
use anki_proto::scheduler as sched;
use anki_proto::scheduler::card_answer::Rating;
use anki_proto::sync;
use prost::Message;
use serde_json::json;
use serde_json::Value;

mod methods {
    include!(concat!(env!("OUT_DIR"), "/methods.rs"));
}

#[derive(Debug)]
pub struct Error {
    pub message: String,
    pub kind: String,
}

impl Error {
    fn input(message: impl Into<String>) -> Self {
        Error {
            message: message.into(),
            kind: "InvalidInput".into(),
        }
    }
}

pub type Result<T, E = Error> = std::result::Result<T, E>;

pub struct Engine {
    backend: Backend,
}

impl Engine {
    pub fn new(language: &str) -> Result<Self> {
        let init = BackendInit {
            preferred_langs: vec![language.into()],
            ..Default::default()
        };
        let backend = init_backend(&init.encode_to_vec()).map_err(Error::input)?;
        Ok(Engine { backend })
    }

    /// Call one of Anki's own methods, e.g. "Scheduler.get_queued_cards".
    pub(crate) fn anki<O: Message + Default>(&self, method: &str, input: impl Message) -> Result<O> {
        let (service, index) =
            methods::index(method).ok_or_else(|| Error::input(format!("no method {method}")))?;
        let out = self
            .backend
            .run_service_method(service, index, &input.encode_to_vec())
            .map_err(|bytes| {
                let err = BackendError::decode(bytes.as_slice()).unwrap_or_default();
                Error {
                    kind: format!("{:?}", Kind::try_from(err.kind).unwrap_or_default()),
                    message: err.message,
                }
            })?;
        O::decode(out.as_slice()).map_err(|e| Error::input(e.to_string()))
    }

    pub fn call(&self, op: &str, args: &Value) -> Result<Value> {
        match op {
            "open" => self.open(Path::new(text(args, "folder")?)),
            "close" => {
                self.anki::<generic::Empty>(
                    "Collection.close_collection",
                    col::CloseCollectionRequest::default(),
                )?;
                Ok(Value::Null)
            }
            "decks" => self.decks(),
            "select_deck" => {
                let did = decks::DeckId { did: int(args, "id")? };
                let _ = self.anki::<col::OpChanges>("Decks.set_current_deck", did)?;
                Ok(Value::Null)
            }
            "next_card" => self.next_card(),
            "answer" => self.answer(args),
            "undo" => {
                let _ = self.anki::<col::OpChangesAfterUndo>("Collection.undo", generic::Empty {})?;
                Ok(Value::Null)
            }
            "stats" => stats::stats(self, args),
            "add_card_types" => passage::ensure_notetypes(self),
            "add_passage" => passage::add(self, int(args, "deck")?, &args["fields"]),
            "login" => {
                let auth: sync::SyncAuth = self.anki(
                    "Sync.sync_login",
                    sync::SyncLoginRequest {
                        username: text(args, "username")?.into(),
                        password: text(args, "password")?.into(),
                        endpoint: Some(text(args, "endpoint")?.into()),
                    },
                )?;
                Ok(json!({ "key": auth.hkey }))
            }
            "sync" => self.sync(args),
            "full_sync" => {
                self.anki::<generic::Empty>(
                    "Sync.full_upload_or_download",
                    sync::FullUploadOrDownloadRequest {
                        auth: Some(auth(args)?),
                        upload: args["upload"]
                            .as_bool()
                            .ok_or_else(|| Error::input("missing upload"))?,
                        server_usn: Some(int(args, "media_usn")? as i32),
                    },
                )?;
                Ok(Value::Null)
            }
            "media_status" => {
                let s: sync::MediaSyncStatusResponse =
                    self.anki("Sync.media_sync_status", generic::Empty {})?;
                Ok(json!({ "active": s.active }))
            }
            _ => classes::call(self, op, args)
                .or_else(|| library::call(self, op, args))
                .unwrap_or_else(|| Err(Error::input(format!("unknown operation {op}")))),
        }
    }

    pub(crate) fn open(&self, folder: &Path) -> Result<Value> {
        let media = folder.join("collection.media");
        std::fs::create_dir_all(&media).map_err(|e| Error::input(e.to_string()))?;
        let path = |name: &str| folder.join(name).to_string_lossy().into_owned();
        self.anki::<generic::Empty>(
            "Collection.open_collection",
            col::OpenCollectionRequest {
                collection_path: path("collection.anki2"),
                media_folder_path: path("collection.media"),
                media_db_path: path("collection.media.db2"),
            },
        )?;
        Ok(Value::Null)
    }

    pub(crate) fn decks(&self) -> Result<Value> {
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_secs() as i64;
        let root: decks::DeckTreeNode = self.anki("Decks.deck_tree", decks::DeckTreeRequest { now })?;
        let marks = classes::Marks::load(self)?;
        fn flatten(node: &decks::DeckTreeNode, parent: &str, tint: &str, marks: &classes::Marks, out: &mut Vec<Value>) {
            for d in &node.children {
                let path = format!("{parent}{}", d.name);
                let color = marks.color(d.deck_id);
                let tint = if color.is_empty() { tint } else { color };
                out.push(json!({
                    "id": d.deck_id, "name": d.name, "level": d.level,
                    "new": d.new_count, "learning": d.learn_count, "review": d.review_count,
                    "total": d.total_including_children, "path": path,
                    // Cards in the deck itself, not in the decks inside it.
                    "own": d.total_in_deck, "parent": node.deck_id,
                    "class": marks.class(d.deck_id) || !d.children.is_empty(),
                    // The deck's own color, and the one to show, which may be its class's.
                    "color": color, "tint": tint,
                }));
                flatten(d, &format!("{path}::"), tint, marks, out);
            }
        }
        let mut out = vec![];
        flatten(&root, "", "", &marks, &mut out);
        Ok(Value::Array(out))
    }

    fn queue(&self) -> Result<sched::QueuedCards> {
        self.anki(
            "Scheduler.get_queued_cards",
            sched::GetQueuedCardsRequest {
                fetch_limit: 1,
                intraday_learning_only: false,
            },
        )
    }

    fn next_card(&self) -> Result<Value> {
        let queue = self.queue()?;
        let counts = json!({
            "new": queue.new_count, "learning": queue.learning_count, "review": queue.review_count,
        });
        let Some(next) = queue.cards.into_iter().next() else {
            return Ok(json!({ "counts": counts, "card": null }));
        };
        let card = next.card.unwrap_or_default();
        let states = next.states.unwrap_or_default();
        let labels: generic::StringList =
            self.anki("Scheduler.describe_next_states", states.clone())?;
        let html: render::RenderCardResponse = self.anki(
            "CardRendering.render_existing_card",
            render::RenderExistingCardRequest {
                card_id: card.id,
                browser: false,
                partial_render: false,
            },
        )?;
        let (question, question_audio) = self.side(&html.question_nodes, true)?;
        let (answer, answer_audio) = self.side(&html.answer_nodes, false)?;
        Ok(json!({
            "counts": counts,
            "card": {
                "id": card.id,
                "note": card.note_id,
                "ordinal": card.template_idx,
                // Handed back unchanged in "answer", so that a card changed by a
                // sync in the meantime is rejected instead of misgraded.
                "states": states.encode_to_vec(),
                "labels": labels.vals,
                "question": question, "answer": answer, "css": html.css,
                "question_audio": question_audio, "answer_audio": answer_audio,
            },
        }))
    }

    fn side(
        &self,
        nodes: &[render::RenderedTemplateNode],
        question_side: bool,
    ) -> Result<(String, Vec<String>)> {
        use rendered_template_node::Value::*;
        let text: String = nodes
            .iter()
            .filter_map(|n| match n.value.as_ref()? {
                Text(t) => Some(t.as_str()),
                Replacement(r) => Some(r.current_text.as_str()),
            })
            .collect();
        let out: render::ExtractAvTagsResponse = self.anki(
            "CardRendering.extract_av_tags",
            render::ExtractAvTagsRequest { text, question_side },
        )?;
        // Keep one entry per tag, since the page refers to them by position.
        let audio = out
            .av_tags
            .into_iter()
            .map(|t| match t.value {
                Some(av_tag::Value::SoundOrVideo(name)) => name,
                _ => String::new(),
            })
            .collect();
        Ok((out.text, audio))
    }

    fn answer(&self, args: &Value) -> Result<Value> {
        let bytes: Vec<u8> = serde_json::from_value(args["states"].clone())
            .map_err(|e| Error::input(e.to_string()))?;
        let states = sched::SchedulingStates::decode(bytes.as_slice())
            .map_err(|e| Error::input(e.to_string()))?;
        let (rating, new_state) = match int(args, "rating")? {
            1 => (Rating::Again, states.again),
            2 => (Rating::Hard, states.hard),
            3 => (Rating::Good, states.good),
            4 => (Rating::Easy, states.easy),
            other => return Err(Error::input(format!("invalid rating {other}"))),
        };
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_millis() as i64;
        let _ = self.anki::<col::OpChanges>(
            "Scheduler.answer_card",
            sched::CardAnswer {
                card_id: int(args, "card")?,
                current_state: states.current,
                new_state,
                rating: rating as i32,
                answered_at_millis: now,
                milliseconds_taken: int(args, "taken_ms")?.clamp(0, u32::MAX as i64) as u32,
            },
        )?;
        Ok(Value::Null)
    }

    pub(crate) fn is_empty(&self) -> Result<bool> {
        let notes: anki_proto::search::SearchResponse = self.anki(
            "Search.search_notes",
            anki_proto::search::SearchRequest::default(),
        )?;
        Ok(notes.ids.is_empty())
    }

    fn sync(&self, args: &Value) -> Result<Value> {
        use sync::sync_collection_response::ChangesRequired::*;
        let out: sync::SyncCollectionResponse = self.anki(
            "Sync.sync_collection",
            sync::SyncCollectionRequest {
                auth: Some(auth(args)?),
                sync_media: true,
            },
        )?;
        let needs = match out.required() {
            NoChanges | NormalSync => "nothing",
            // With no cards here, there is nothing to lose by taking the hub's.
            FullSync if self.is_empty()? => "download",
            FullSync => "choice",
            FullDownload => "download",
            FullUpload => "upload",
        };
        Ok(json!({
            "needs": needs, "message": out.server_message, "media_usn": out.server_media_usn,
        }))
    }
}

fn auth(args: &Value) -> Result<sync::SyncAuth> {
    Ok(sync::SyncAuth {
        hkey: text(args, "key")?.into(),
        endpoint: Some(text(args, "endpoint")?.into()),
        io_timeout_secs: None,
    })
}

fn text<'a>(args: &'a Value, key: &str) -> Result<&'a str> {
    args[key].as_str().ok_or_else(|| Error::input(format!("missing {key}")))
}

fn int(args: &Value, key: &str) -> Result<i64> {
    args[key].as_i64().ok_or_else(|| Error::input(format!("missing {key}")))
}
