# lueur

A personal version of Anki for Mac, iPhone and iPad, with MCAT passage sets.

| Folder | What it is |
| --- | --- |
| `anki/` | Anki's source, unmodified, so updates can be pulled |
| `core/` | Anki's engine wrapped so Swift can call it, plus the sync hub |
| `ios/` | The Mac, iPhone and iPad apps, which share most of their code |
| `passages/` | The MCAT passage and multiple choice cards, and a sample passage |

## Put the app on the Mac

Run `ios/install-mac.sh`. It builds lueur and puts it in Applications. Run it
again after changing the code; your cards are stored separately and are kept.

The first time, choose File > Copy Cards from Anki to bring in existing cards.
Anki has to be closed, and its own copy isn't changed. After that, Anki isn't needed.

## Set up syncing

1. In lueur on the Mac, open lueur > Sync Settings, make up a username and
   password, and choose **Turn on syncing**.
2. In lueur on the iPhone or iPad, tap the sync button and enter the address
   shown on the Mac with the same sign-in.

The Mac runs a small sync hub that keeps going when lueur is closed. Devices
sync when the app opens, closes, or finishes a deck, whenever they are on the
same network as the Mac and it is awake. Studying works offline. Traffic to the
hub is not encrypted, so use it on your home network only.

## Put the app on an iPhone or iPad

1. Run `cd ios && xcodegen generate`, then open `ios/lueur.xcodeproj`.
2. Select the lueur target > Signing & Capabilities and choose your team.
3. Plug in the device, pick it at the top of the window and press Run. The
   device asks for Developer Mode and to trust the developer the first time.

With a free Apple ID the app stops opening after 7 days. Press Run again to
renew it; the cards stay on the device.

## Look through and change cards

Choosing a deck lists its cards. Pick one to edit it, use its ... menu to delete
it or **Move to deck**, or press **Study** to be quizzed. **Select several** in that
menu moves cards together. **Appearance**, at the bottom of the deck
list, sets light or dark, colors and card size for that device.

## Sort decks into classes and color them

Add > **New Class** makes a folder for decks. Drag a deck onto a class to put it in,
or onto the Decks section to take it out; on an iPhone or iPad, hold the deck
until it lifts, then move right away, before its menu opens.
**Move to Class**, in a deck's menu, does the same. Choosing a class shows and
studies the cards of all its decks, and its arrow hides them from the list.

**Color** is in the same menu. A class's color also applies to its decks, unless a
deck has its own. Classes and colors sync. Underneath, a class is an Anki parent
deck, so decks named like `MCAT::Biology` show up as a class by themselves.

## Add MCAT passages

Choose New Card and the **MCAT Passage** type on any device. Each question has
boxes for its choices, a letter to press for the right answer, and an
explanation. Pasting a question together with its A) to D) choices fills in the
boxes. The passage and its questions are one card, so they always come up together.

`passages/MCAT-Passages.apkg` has a sample to import. The question fields are
stored as plain lines, so passages also work in desktop Anki:

    Which type of inhibition does compound X show?
    A) Competitive
    B) Noncompetitive
    Answer: A
    Explanation: The apparent Km rises but Vmax does not change.

## Add multiple choice questions

The **Multiple Choice** type is one question on its own, with the same boxes as a
passage question. Fill in two to five choices, so it also does for true or false.

## Tests

- `cd core && cargo test --release`: the engine, syncing and copying from Anki
- `ios/test.sh`: the Mac app, a simulated iPhone and a simulated iPad syncing with
  each other, on a separate test profile

## License

Anki is licensed under the GNU AGPL v3 or later, and so is the code built on it here.
