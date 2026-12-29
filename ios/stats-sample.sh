#!/bin/bash
# Fill a test profile with a made-up year of studying and open its statistics.
# Real cards are kept elsewhere. Needs a debug build of the Mac app (see test.sh).
#   LUEUR_OUT=folder ios/stats-sample.sh     also saves pictures there
#   KEEP=1                                   leaves the profile in place
set -euo pipefail
cd "$(dirname "$0")"
folder="$HOME/Library/Application Support/Engram-statstest"
clean() { rm -rf "$folder"; defaults delete lueur-statstest > /dev/null 2>&1 || true; }
run() { LUEUR_PROFILE=statstest LUEUR_TEST=stats build/mac/Build/Products/Debug/lueur.app/Contents/MacOS/lueur 2>/dev/null; }
clean
[ -n "${KEEP:-}" ] || trap clean EXIT
run
python3 - "$folder/collection.anki2" <<'PY'
import random, sqlite3, sys, time
random.seed(7)
db = sqlite3.connect(sys.argv[1])
cards = [r[0] for r in db.execute("select id from cards order by id")]
now = int(time.time())
used = set()
state = {}
for back in range(400, -1, -1):
    # Busier lately, with days off now and then, and none in the last 12 days.
    if back > 12 and random.random() < 0.22: continue
    per_day = int((14 + (400 - back) / 12) * random.uniform(0.5, 1.3))
    pool = cards[: max(20, len(cards) * (420 - back) // 440)]
    for card in random.sample(pool, min(per_day, len(pool))):
        hour = random.choice([1, 2, 3, 3, 4, 5, 10, 11, 12, 12, 13])
        at = (now - back * 86400 - hour * 3600 // (6 if back == 0 else 1) - random.randrange(600)) * 1000
        while at in used: at += 1
        used.add(at)
        last = state.get(card, 0)
        ease = random.choices([1, 2, 3, 4], [9, 12, 66, 13])[0]
        new = 0 if ease == 1 else max(1, int((last or 1) * random.uniform(1.6, 2.6)))
        kind = 0 if last == 0 else 1
        db.execute("insert into revlog values (?,?,-1,?,?,?,2500,?,?)",
                   (at, card, ease, new or -600, last or -60, random.randrange(3000, 16000), kind))
        state[card] = min(new, 200)
today = db.execute("select (? - crt) / 86400 from col", (now,)).fetchone()[0]
for card, ivl in state.items():
    if ivl == 0:
        db.execute("update cards set type=1, queue=1, due=?, ivl=0 where id=?", (now + 300, card))
    else:
        db.execute("update cards set type=2, queue=2, due=?, ivl=?, factor=2500 where id=?", (today + random.randrange(ivl), ivl, card))
for card in cards[-4:]:
    db.execute("update cards set queue=-1 where id=?", (card,))
db.commit()
PY
run
