# lueur

A personal version of Anki for Mac, iPhone and iPad, with sets of questions about one passage, as in the MCAT, ACT and SAT.

**[See it and try the demo](https://caterer-z-t.github.io/lueur/)** ·
[Download](https://caterer-z-t.github.io/lueur/install.html) ·
[Guide](https://caterer-z-t.github.io/lueur/guide.html)

lueur is a work in progress. With a free Apple ID, the iPhone and iPad apps have to be
renewed every 7 days, which the Mac can do by itself (the cards stay). A template editor and
typed answers are still missing.

| Folder | What it is |
| --- | --- |
| `anki/` | Anki's source, unmodified. Not kept here: `core/get-anki.sh` downloads it |
| `core/` | Anki's engine wrapped so Swift can call it, plus the sync hub |
| `ios/` | The Mac, iPhone and iPad apps, which share most of their code |
| `passages/` | The passage and multiple choice cards, and a sample passage |
| `docs/` | The website, plain HTML that GitHub Pages serves as it is |

## Put the app on the Mac

You need a Mac with Apple silicon, Xcode and [Homebrew](https://brew.sh). Once:

    brew install rustup protobuf xcodegen
    core/get-anki.sh

Then run `ios/install-mac.sh`. It builds lueur and puts it in Applications. Run it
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

## Make the downloads

People without Xcode use the [install page](https://caterer-z-t.github.io/lueur/install.html),
whose buttons take the files from the newest GitHub release. `ios/release.sh` makes
them in `dist/`: `lueur-mac.zip`, which macOS asks people to allow because Apple hasn't
checked it, and `lueur-iphone-ipad.ipa`, which AltStore signs with their own Apple
account. Add the files to a new release under the same names.

The iPhone and iPad download is marked "coming soon" on the website. As of December
2026, AltServer 1.8.7 [rejects correct Apple passwords](https://github.com/altstoreio/AltStore/issues/1922),
so installing the `.ipa` with it hasn't been tested. Until it has, leave that file out
of releases.

## Put the app on an iPhone or iPad

1. If you aren't the owner of this repository, put an app ID of your own in
   `ios/Local.xcconfig`: `PRODUCT_BUNDLE_IDENTIFIER = com.yourname.lueur`.
   Then run `cd ios && xcodegen generate` and open `ios/lueur.xcodeproj`.
2. Select the lueur target > Signing & Capabilities and choose your team.
3. Plug in the device, pick it at the top of the window and press Run. The
   device asks for Developer Mode and to trust the developer the first time.

With a free Apple ID the app stops opening after 7 days. After that first time,
`ios/phone.sh install` followed by `ios/phone.sh on` makes the Mac renew it over
Wi-Fi before then; the cards stay on the device. `ios/phone.sh status` shows how
long is left, and `ios/phone.sh off` stops it.

## Look through and change cards

Choosing a deck lists its cards. Pick one to edit it, use its ... menu to delete
it or **Move to deck**, or press **Study** to be quizzed. **Select several** in that
menu moves cards together. **Statistics**, at the bottom of
the deck list, shows your reviews, streak and what is due, for everything or one deck.
**Appearance**, below it, sets light or dark, colors and card size for that device.

## Sort decks into classes and color them

Add > **New Class** makes a folder for decks. Drag a deck onto a class to put it in,
or onto the Decks section to take it out; on an iPhone or iPad, hold the deck
until it lifts, then move right away, before its menu opens.
**Move to Class**, in a deck's menu, does the same. Choosing a class shows and
studies the cards of all its decks, and its arrow hides them from the list.

**Color** is in the same menu. A class's color also applies to its decks, unless a
deck has its own. Classes can hold other classes: choose **New Class in This Class**
in a class's menu, or drag one class onto another. Classes and colors sync. Underneath, a class is an Anki parent
deck, so decks named like `MCAT::Biology` show up as a class by themselves.

## Add passages

Choose New Card and the **Passage** type on any device. It suits
any exam that asks several questions about one text, such as the MCAT, ACT or SAT. Each question has
boxes for its choices, a letter to press for the right answer, and an
explanation. Pasting a question together with its A) to D) choices fills in the
boxes. The passage and its questions are one card, so they always come up together.

`passages/Passages.apkg` has a sample to import. The question fields are
stored as plain lines, so passages also work in desktop Anki:

    Which type of inhibition does compound X show?
    A) Competitive
    B) Noncompetitive
    Answer: A
    Explanation: The apparent Km rises but Vmax does not change.

## Add multiple choice questions

The **Multiple Choice** type is one question on its own, with the same boxes as a
passage question. Fill in two to five choices, so it also does for true or false.

## Add math and images

Every card can hold LaTeX. **Math** in the editor adds the brackets, `\( \)`, and a
row of buttons for common pieces; `$x^2$` works too and is saved as `\(x^2\)`. A
preview draws it while you type. `\ce{H2SO4}` writes chemistry. It is Anki's
notation, so these cards also work in Anki.

**Image** adds a photo or file. Pasting works too, and so does dragging on the Mac.
Images over 1600 pixels are made smaller before they are stored.

MathJax draws the math, on the device. The apps and the website share the copy in
`docs/mathjax/`; `math.js` there is this project's.

## Tests

- `docs/markdown/test.html`, opened in a browser: how Markdown is drawn, and text that has to stay as it is
- `cd core && cargo test --release`: the engine, syncing and copying from Anki
- `ios/test.sh`: the Mac app, a simulated iPhone and a simulated iPad syncing with
  each other, on a separate test profile

## The website

`docs/` has no build step. To look at it, run `python3 -m http.server -d docs` and
open the address it prints. The demo in `docs/demo.js` imitates the apps, so change
it when they change. `ios/Mac/SitePictures.swift` takes the Mac pictures.

## License

Copyright (c) 2026 Zachary Caterer. lueur is free software under the GNU AGPL, version 3
or later: see `LICENSE`. Anki, which it is built on, uses the same license.
MathJax 3.2.2, in `docs/mathjax/`, is under the Apache License 2.0.
