//! What the statistics screen shows. Anki does the counting; this picks from it.

use anki_proto::stats;
use anki_proto::stats::graphs_response::buttons::ButtonCounts;
use anki_proto::stats::graphs_response::hours::Hour;
use anki_proto::stats::graphs_response::true_retention_stats::TrueRetention;
use serde_json::json;
use serde_json::Value;

use crate::int;
use crate::Engine;
use crate::Result;

/// Statistics for a deck and the decks inside it, or for everything when `deck` is 0.
/// Days are counted from today, so yesterday is -1.
pub(crate) fn stats(e: &Engine, args: &Value) -> Result<Value> {
    let search = match int(args, "deck")? {
        0 => String::new(),
        deck => format!("did:{}", crate::library::family(&e.decks()?, deck)),
    };
    let all: stats::GraphsResponse =
        e.anki("Stats.graphs", stats::GraphsRequest { search, days: 0 })?;

    let reviews = all.reviews.unwrap_or_default();
    let mut days: Vec<i32> = reviews.count.keys().copied().collect();
    days.sort_unstable();
    let history: Vec<Value> = days
        .iter()
        .map(|day| {
            let (n, t) = (&reviews.count[day], reviews.time.get(day).copied().unwrap_or_default());
            json!({
                "day": day,
                "learning": n.learn + n.relearn, "review": n.young + n.mature + n.filtered,
                "seconds": (t.learn + t.relearn + t.young + t.mature + t.filtered) / 1000,
            })
        })
        .collect();

    // Overdue cards can be studied today, so they count as today's.
    let mut due = vec![0u32; 30];
    for (day, n) in all.future_due.unwrap_or_default().future_due {
        if let Some(slot) = due.get_mut(day.max(0) as usize) {
            *slot += n;
        }
    }

    let today = all.today.unwrap_or_default();
    let cards = all.card_counts.unwrap_or_default().excluding_inactive.unwrap_or_default();
    let hours = all.hours.unwrap_or_default();
    let buttons = all.buttons.unwrap_or_default();
    let kept = all.true_retention.unwrap_or_default();
    let range = |hours: &[Hour], pressed: Option<ButtonCounts>, kept: Option<TrueRetention>| {
        let (b, k) = (pressed.unwrap_or_default(), kept.unwrap_or_default());
        let button = |i: usize| -> u32 { [&b.learning, &b.young, &b.mature].iter().filter_map(|v| v.get(i)).sum() };
        json!({
            "hours": hours.iter().map(|h| json!({ "total": h.total, "correct": h.correct })).collect::<Vec<_>>(),
            "answers": (0..4).map(button).collect::<Vec<_>>(),
            "remembered": k.young_passed + k.mature_passed,
            "forgotten": k.young_failed + k.mature_failed,
        })
    };
    Ok(json!({
        "today": {
            "answers": today.answer_count, "correct": today.correct_count,
            "seconds": today.answer_millis / 1000,
        },
        "streak": streak(&days),
        "history": history,
        "due": due,
        "cards": {
            "new": cards.new_cards, "learning": cards.learn + cards.relearn,
            "young": cards.young, "mature": cards.mature, "paused": cards.suspended + cards.buried,
        },
        "month": range(&hours.one_month, buttons.one_month, kept.month),
        "year": range(&hours.one_year, buttons.one_year, kept.year),
        "all": range(&hours.all_time, buttons.all_time, kept.all_time),
        "rollover": all.rollover_hour,
    }))
}

/// Days in a row with a review. Today only counts once something was studied,
/// but not having started yet doesn't end a streak.
fn streak(days: &[i32]) -> u32 {
    let has = |day: i32| days.binary_search(&day).is_ok();
    let start = if has(0) { 0 } else { -1 };
    (0..).take_while(|back| has(start - back)).count() as u32
}

#[cfg(test)]
mod tests {
    use super::streak;

    #[test]
    fn streaks() {
        assert_eq!(streak(&[]), 0);
        assert_eq!(streak(&[-2]), 0);
        assert_eq!(streak(&[-5, -3, -2, -1]), 3);
        assert_eq!(streak(&[-3, -1, 0]), 2);
    }
}
