//! Classes, which are decks that hold other decks and classes, and deck colors.
//!
//! Both are kept as extra entries on the deck itself. Anki stores and syncs
//! entries it doesn't know, so they reach every device with the deck.

use anki_proto::collection as col;
use anki_proto::decks;
use anki_proto::generic;
use anki_proto::search;
use serde_json::json;
use serde_json::Value;

use crate::int;
use crate::library::family;
use crate::text;
use crate::Engine;
use crate::Error;
use crate::Result;

// From the app's first name, Engram. Decks already carry these.
const CLASS: &str = "engramClass";
const COLOR: &str = "engramColor";
/// Anki's first deck, which can't be deleted.
const DEFAULT: i64 = 1;

/// Run one of this module's operations, or return None if `op` isn't one.
pub(crate) fn call(e: &Engine, op: &str, args: &Value) -> Option<Result<Value>> {
    Some(match op {
        "add_deck" => add(e, args),
        "rename_deck" => rename(e, args),
        "move_deck" => move_deck(e, args),
        "color_deck" => color(e, args),
        "remove_class" => remove_class(e, args),
        _ => return None,
    })
}

/// The extra entries of every deck.
pub(crate) struct Marks(Value);

impl Marks {
    pub(crate) fn load(e: &Engine) -> Result<Self> {
        parse(e.anki("Decks.get_all_decks_legacy", generic::Empty {})?).map(Marks)
    }

    pub(crate) fn class(&self, did: i64) -> bool {
        self.0[did.to_string()][CLASS] == true
    }

    pub(crate) fn color(&self, did: i64) -> &str {
        self.0[did.to_string()][COLOR].as_str().unwrap_or_default()
    }
}

fn parse(j: generic::Json) -> Result<Value> {
    serde_json::from_slice(&j.json).map_err(|err| Error::input(err.to_string()))
}

/// Set one of a deck's extra entries, or remove it when `value` is null.
fn mark(e: &Engine, did: i64, key: &str, value: Value) -> Result<()> {
    let mut deck = parse(e.anki("Decks.get_deck_legacy", decks::DeckId { did })?)?;
    if deck[key] == value {
        return Ok(());
    }
    let entries = deck.as_object_mut().ok_or_else(|| Error::input("unreadable deck"))?;
    if value.is_null() {
        entries.remove(key);
    } else {
        entries.insert(key.into(), value);
    }
    let json = serde_json::to_vec(&deck).unwrap();
    let _ = e.anki::<col::OpChanges>("Decks.update_deck_legacy", generic::Json { json })?;
    Ok(())
}

fn find(decks: &Value, did: i64) -> Result<&Value> {
    let mut all = decks.as_array().into_iter().flatten();
    all.find(|d| d["id"] == did).ok_or_else(|| Error::input("That deck is no longer there."))
}

/// A name inside the given deck, or at the top level when `parent` is 0.
fn name_in(decks: &Value, parent: i64, name: &str) -> Result<String> {
    Ok(match parent {
        0 => name.into(),
        _ => format!("{}::{name}", find(decks, parent)?["path"].as_str().unwrap_or_default()),
    })
}

fn typed_name(args: &Value) -> Result<&str> {
    match text(args, "name")?.trim() {
        "" => Err(Error::input("Give it a name.")),
        name => Ok(name),
    }
}

/// Add a deck, inside "parent" if given. With "class" true it is made to hold decks.
fn add(e: &Engine, args: &Value) -> Result<Value> {
    let parent = args["parent"].as_i64().unwrap_or_default();
    let mut deck: decks::Deck = e.anki("Decks.new_deck", generic::Empty {})?;
    deck.name = name_in(&e.decks()?, parent, typed_name(args)?)?;
    let out: col::OpChangesWithId = e.anki("Decks.add_deck", deck)?;
    if args["class"] == true {
        mark(e, out.id, CLASS, json!(true))?;
    }
    Ok(json!({ "id": out.id }))
}

fn set_name(e: &Engine, deck_id: i64, new_name: String) -> Result<()> {
    let _ = e.anki::<col::OpChanges>("Decks.rename_deck", decks::RenameDeckRequest { deck_id, new_name })?;
    Ok(())
}

/// Rename a deck, leaving it in the class it is in.
fn rename(e: &Engine, args: &Value) -> Result<Value> {
    let (id, all) = (int(args, "id")?, e.decks()?);
    let parent = find(&all, id)?["parent"].as_i64().unwrap_or_default();
    set_name(e, id, name_in(&all, parent, typed_name(args)?)?)?;
    Ok(Value::Null)
}

/// Put a deck in the class "to", or in none when it is 0.
fn move_deck(e: &Engine, args: &Value) -> Result<Value> {
    let (id, to, all) = (int(args, "id")?, int(args, "to")?, e.decks()?);
    let deck = find(&all, id)?;
    let from = deck["parent"].as_i64().unwrap_or_default();
    if from == to || id == to {
        return Ok(Value::Null);
    }
    if family(&all, id).split(',').any(|d| d == to.to_string()) {
        return Err(Error::input("A class can't go inside itself."));
    }
    let name = name_in(&all, to, deck["name"].as_str().unwrap_or_default())?;
    // Remember both as classes, so that one stays a class when its last deck leaves.
    for class in [from, to] {
        if class != 0 && class != DEFAULT {
            mark(e, class, CLASS, json!(true))?;
        }
    }
    set_name(e, id, name)?;
    Ok(Value::Null)
}

/// Color a deck with a swatch's name or "#rrggbb". Empty takes the color away.
fn color(e: &Engine, args: &Value) -> Result<Value> {
    let color = match text(args, "color")? {
        "" => Value::Null,
        color => json!(color),
    };
    mark(e, int(args, "id")?, COLOR, color)?;
    Ok(Value::Null)
}

/// Take a class away and keep its decks, which move to where the class was. If
/// it has cards of its own, it stays as an ordinary deck so none are lost.
fn remove_class(e: &Engine, args: &Value) -> Result<Value> {
    let (id, all) = (int(args, "id")?, e.decks()?);
    let to = find(&all, id)?["parent"].as_i64().unwrap_or_default();
    for deck in all.as_array().into_iter().flatten().filter(|d| d["parent"] == id) {
        set_name(e, deck["id"].as_i64().unwrap_or_default(),
            name_in(&all, to, deck["name"].as_str().unwrap_or_default())?)?;
    }
    let own: search::SearchResponse = e.anki(
        "Search.search_cards",
        search::SearchRequest { search: format!("did:{id}"), order: None },
    )?;
    if own.ids.is_empty() && id != DEFAULT {
        let _ = e.anki::<col::OpChangesWithCount>("Decks.remove_decks", decks::DeckIds { dids: vec![id] })?;
    } else {
        mark(e, id, CLASS, Value::Null)?;
    }
    Ok(Value::Null)
}
