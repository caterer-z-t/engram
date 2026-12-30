import XCTest

/// Needs a seeded hub on port 27998. Run with ios/test.sh.
final class StudyTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    /// First device: two passages are due. Study one.
    func testFirstDevice() { study(expectingNew: 2) }

    /// Second device: only the passage the first device didn't study is due.
    func testSecondDevice() { study(expectingNew: 1) }

    /// Either device, reopened: the other's review and the Mac's two new
    /// passages arrive without signing in again.
    func testSeesMacChanges() {
        app.launch()
        XCTAssert(app.descendants(matching: .any)["2 new"].firstMatch.waitForExistence(timeout: 20))
        capture("after-mac")
    }

    /// Write a passage in the editor, study it, and find it again.
    func testWritePassage() {
        app.launch()
        tap(app.buttons["Add"])
        tap(app.buttons["New card"])
        let web = app.webViews.firstMatch
        pickType("Passage")
        XCTAssert(field("Title").waitForExistence(timeout: 15))
        fill("Title", "Written on the phone")
        fill("Passage", "Glycolysis makes a net two ATP.")
        fill("Question 1", "How many ATP does glycolysis net?")
        fill("Choice A for question 1", "One")
        fill("Choice B for question 1", "Two")
        tap(app.navigationBars["New card"].buttons["Add"])
        XCTAssert(app.staticTexts["Mark the right answer for question 1."].waitForExistence(timeout: 5))
        tap(app.alerts.buttons["OK"])
        tap(web.descendants(matching: .any)["Mark B right for question 1"].firstMatch)
        capture("editor")
        tap(app.navigationBars["New card"].buttons["Add"])
        XCTAssert(app.staticTexts["Added."].waitForExistence(timeout: 5))
        tap(app.navigationBars["New card"].buttons["Done"])

        tap(app.buttons["Find cards"])
        tap(app.searchFields.firstMatch)
        app.typeText("glycolysis")
        let hit = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Written on the phone'")).firstMatch
        XCTAssert(hit.waitForExistence(timeout: 5))
        capture("browse")
        hit.tap()
        // What was saved reads back into the same boxes.
        XCTAssert(field("Choice B for question 1").waitForExistence(timeout: 10))
        XCTAssertEqual(field("Choice B for question 1").value as? String, "Two")
        capture("edit")
        tap(app.navigationBars["Edit card"].buttons["Cancel"])
        XCUIDevice.shared.press(.home)
        sleep(4) // let the closing sync finish
    }

    /// Write a multiple choice question, then get it right.
    func testWriteChoice() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        tap(app.buttons["Add"])
        tap(app.buttons["New card"])
        pickType("Multiple Choice")
        XCTAssert(field("Choice D").waitForExistence(timeout: 5))
        fill("Question", "Which organelle makes most ATP?")
        for (letter, text) in zip("ABCD", ["Nucleus", "Mitochondrion", "Ribosome", "Lysosome"]) {
            fill("Choice \(letter)", text)
        }
        let add = app.navigationBars["New card"].buttons["Add"]
        tap(add)
        XCTAssert(app.staticTexts["Mark the right answer."].waitForExistence(timeout: 5))
        tap(app.alerts.buttons["OK"])
        tap(app.webViews.descendants(matching: .any)["Mark B right"].firstMatch)
        capture("choice-editor")
        tap(add)
        XCTAssert(app.staticTexts["Added."].waitForExistence(timeout: 5))
        tap(app.navigationBars["New card"].buttons["Done"])

        tap(app.staticTexts["Default"].firstMatch)
        tap(app.buttons["Study"])
        // Passages from the earlier steps come first.
        for _ in 0..<5 where !choice("Mitochondrion").waitForExistence(timeout: 3) {
            tap(app.buttons["Show answer"])
            tap(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Easy'")).firstMatch)
        }
        tap(choice("Mitochondrion"))
        capture("choice-question")
        tap(app.buttons["Show answer"])
        XCTAssert(app.webViews.staticTexts["Correct"].waitForExistence(timeout: 5))
        XCTAssert(app.webViews.staticTexts["Suggested grade: Good"].exists)
        capture("choice-answer")
        tap(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Easy'")).firstMatch)
        XCUIDevice.shared.press(.home)
        sleep(4) // let the closing sync finish
    }

    /// Look at the statistics, for each stretch of time and as numbers.
    func testStatistics() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        tap(app.buttons["Statistics"])
        let today = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Answered today'")).firstMatch
        XCTAssert(today.waitForExistence(timeout: 15))
        XCTAssertFalse(today.label.hasSuffix(" 0"), "reviews done today should count: \(today.label)")
        sleep(1)
        capture("stats")
        // Holding a bar shows its value in place of the legend.
        let legend = app.staticTexts["Reviewing"].firstMatch
        legend.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 150, dy: 130)).press(forDuration: 2)
        tap(app.buttons["Year"])
        sleep(1)
        capture("stats-year")
        let numbers = app.descendants(matching: .any)["As numbers"].firstMatch
        let row = app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' reviewing' OR label CONTAINS ' learning'")).firstMatch
        tap(numbers)
        XCTAssert(row.waitForExistence(timeout: 5))
        capture("stats-numbers")
        tap(numbers)
        tap(app.buttons["All time"])
        app.scrollViews.firstMatch.swipeUp(velocity: .slow)
        sleep(1)
        capture("stats-all")
        app.scrollViews.firstMatch.swipeUp(velocity: .fast)
        sleep(1)
        capture("stats-end")
        tap(app.navigationBars["Statistics"].buttons["Done"])
    }

    /// Write a card with math and a photo from the library, then study it.
    func testMathAndPhoto() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        tap(app.buttons["Add"])
        tap(app.buttons["New deck"])
        app.typeText("Sketches")
        tap(app.alerts.buttons["Save"])
        tap(app.staticTexts["Sketches"].firstMatch)
        tap(app.buttons["Add to this deck"])
        pickType("Basic")
        let web = app.webViews.firstMatch
        XCTAssert(field("Front").waitForExistence(timeout: 10))
        tap(field("Front"))
        tap(web.buttons["Math"])
        app.typeText("\\frac{1}{2}mv")
        tap(web.buttons["Power"])
        app.typeText("2")
        XCTAssertEqual(field("Front").value as? String, "\\(\\frac{1}{2}mv^{2}\\)")
        capture("math-editor")
        tap(field("Back"))
        tap(web.buttons["Image"])
        choosePhoto()
        XCTAssert(web.images.firstMatch.waitForExistence(timeout: 15), "the photo should be in the box")
        tap(web.buttons["Table"])
        capture("photo-editor")
        tap(app.navigationBars["New card"].buttons["Add"])
        XCTAssert(app.staticTexts["Added."].waitForExistence(timeout: 5))
        tap(app.navigationBars["New card"].buttons["Done"])
        tap(app.buttons["Study"])
        tap(app.buttons["Show answer"])
        XCTAssert(app.webViews.images.firstMatch.waitForExistence(timeout: 10), "the photo should be on the card")
        sleep(2)
        XCTAssertFalse(app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS 'frac'")).firstMatch.exists, "math should be drawn")
        XCTAssertGreaterThan(app.webViews.staticTexts["Heading"].firstMatch.frame.minY, app.webViews.images.firstMatch.frame.maxY - 5, "the table should be under the photo")
        XCTAssert(app.webViews.staticTexts["Heading"].firstMatch.exists, "the table should be on the card")
        XCTAssertFalse(app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS '|'")).firstMatch.exists, "the table should be drawn")
        capture("math-answer")
        XCUIDevice.shared.press(.home)
        sleep(6) // let the closing sync finish, photo included
    }

    /// The other device: the card and its photo arrive.
    func testSeesPhoto() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        tap(app.staticTexts["Sketches"].firstMatch)
        tap(app.buttons["Study"])
        tap(app.buttons["Show answer"])
        let photo = app.webViews.images.firstMatch
        XCTAssert(photo.waitForExistence(timeout: 10), "the photo should be on the card")
        // A picture that didn't arrive is drawn as a small square.
        let there = expectation(for: NSPredicate { _, _ in photo.exists && photo.frame.height > 120 }, evaluatedWith: nil)
        wait(for: [there], timeout: 20)
        capture("synced-photo")
    }

    private func occlusionDeck(_ pad: Bool) -> String { pad ? "iPad parts" : "iPhone parts" }

    /// Hide parts of a photo by drawing on it, then study the cards.
    func testOcclusion() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let name = occlusionDeck(UIDevice.current.userInterfaceIdiom == .pad)
        make("New deck", named: name)
        tap(app.staticTexts[name].firstMatch)
        tap(app.buttons["Add to this deck"])
        pickType("Image Occlusion")
        let web = app.webViews.firstMatch, add = app.navigationBars["New card"].buttons["Add"]
        tap(web.buttons["Choose image"])
        choosePhoto()
        let image = web.images["The picture to cover parts of"].firstMatch
        XCTAssert(image.waitForExistence(timeout: 15), "the photo should be in the editor")
        sleep(1)
        tap(add)
        XCTAssert(app.alerts.staticTexts["Cover at least one part of the image by dragging across it."].waitForExistence(timeout: 5))
        tap(app.alerts.buttons["OK"])
        func draw(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
            image.coordinate(withNormalizedOffset: .init(dx: x1, dy: y1))
                .press(forDuration: 0.05, thenDragTo: image.coordinate(withNormalizedOffset: .init(dx: x2, dy: y2)), withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        func part(_ n: Int, _ card: Int) -> XCUIElement { web.buttons["Hidden part \(n), card \(card)"].firstMatch }
        // Downwards too, which must draw instead of scrolling the page or closing the sheet.
        draw(0.1, 0.1, 0.4, 0.3)
        XCTAssert(part(1, 1).waitForExistence(timeout: 5), "dragging should hide a part")
        tap(web.descendants(matching: .any)["Draw an oval"].firstMatch)
        draw(0.6, 0.6, 0.9, 0.85)
        XCTAssert(part(2, 2).waitForExistence(timeout: 5))
        XCTAssertEqual(part(1, 1).frame.width / image.frame.width, 0.3, accuracy: 0.06, "it should be as wide as the drag")
        XCTAssertEqual(part(1, 1).frame.height / image.frame.height, 0.2, accuracy: 0.03, "and as tall")
        capture("occlusion-editor")
        part(2, 2).coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
        XCTAssert(web.buttons["Remove"].waitForExistence(timeout: 5), "tapping a part should pick it")
        capture("occlusion-part")
        tap(add)
        XCTAssert(app.staticTexts["Added."].waitForExistence(timeout: 5))
        tap(app.navigationBars["New card"].buttons["Done"])
        XCTAssert(app.staticTexts["Image with hidden parts"].firstMatch.waitForExistence(timeout: 5))
        tap(app.buttons["Study"])
        XCTAssert(app.webViews.images.firstMatch.waitForExistence(timeout: 10))
        sleep(1)
        capture("occlusion-question")
        tap(app.buttons["Show answer"])
        tap(app.webViews.buttons["Show the other parts"])
        XCTAssert(app.webViews.buttons["Cover the other parts"].waitForExistence(timeout: 5))
        tap(app.webViews.buttons["Cover the other parts"])
        capture("occlusion-answer")
        tap(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Easy'")).firstMatch)
        // The other part is a card of its own.
        XCTAssert(app.buttons["Show answer"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(6) // let the closing sync finish, photo included
    }

    /// The part the other device didn't study, with its picture.
    func testSeesOcclusion() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let name = occlusionDeck(UIDevice.current.userInterfaceIdiom != .pad)
        XCTAssert(app.staticTexts[name].firstMatch.waitForExistence(timeout: 20), "the other device's deck should arrive")
        tap(app.staticTexts[name].firstMatch)
        tap(app.buttons["Study"])
        let image = app.webViews.images.firstMatch
        XCTAssert(image.waitForExistence(timeout: 20), "the picture should arrive")
        XCTAssert(image.frame.height > 120)
        capture("occlusion-synced")
        tap(app.buttons["Show answer"])
        XCTAssert(app.webViews.buttons["Show the other parts"].waitForExistence(timeout: 5))
    }

    /// Look through a deck, edit one of its cards and delete it.
    func testDeckCards() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        tap(app.staticTexts["Default"].firstMatch)
        tap(app.buttons["Add to this deck"])
        pickType("Basic")
        // Both devices do this at once and sync, so each needs a card of its own.
        let name = UIDevice.current.userInterfaceIdiom == .pad ? "iPad card" : "iPhone card"
        fill("Front", name)
        fill("Back", "Old answer")
        tap(app.navigationBars["New card"].buttons["Add"])
        XCTAssert(app.staticTexts["Added."].waitForExistence(timeout: 5))
        tap(app.navigationBars["New card"].buttons["Done"])

        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssert(row.waitForExistence(timeout: 10), "the new card should show up in its deck")
        capture("deck")
        tap(row)
        XCTAssert(field("Front").waitForExistence(timeout: 10))
        fill("Front", "Edited ")
        tap(app.navigationBars["Edit card"].buttons["Save"])
        XCTAssert(app.navigationBars["Edit card"].waitForNonExistence(timeout: 10))
        let edited = app.cells.containing(NSPredicate(format: "label CONTAINS 'Edited' AND label CONTAINS %@", name)).firstMatch
        XCTAssert(edited.waitForExistence(timeout: 10), "the list should show the edit")

        tap(edited.buttons["More"].firstMatch)
        capture("deck-menu")
        tap(app.buttons["Delete…"])
        tap(app.buttons["Delete"].firstMatch)
        XCTAssert(edited.waitForNonExistence(timeout: 10))
        // Studying starts from here and comes back here.
        tap(app.buttons["Study"])
        XCTAssert(app.buttons["Show answer"].waitForExistence(timeout: 10))
        tap(app.navigationBars.buttons["Default"].firstMatch)
        XCTAssert(app.buttons["Study"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(4) // let the closing sync finish
    }

    /// Change the colors, and find them still there after reopening.
    func testAppearance() {
        app.launch()
        tap(app.buttons["Appearance"])
        tap(app.buttons["Dark"])
        tap(app.buttons["Purple"])
        tap(app.buttons["Lavender"])
        capture("appearance")
        tap(app.navigationBars["Appearance"].buttons["Done"])
        app.terminate()
        app.launch()
        tap(app.staticTexts["Default"].firstMatch)
        XCTAssert(app.buttons["Study"].waitForExistence(timeout: 10))
        capture("look-deck")
        tap(app.buttons["Study"])
        XCTAssert(app.buttons["Show answer"].waitForExistence(timeout: 10))
        sleep(1)
        capture("look-study")
        app.terminate()
        app.launch()
        tap(app.buttons["Appearance"])
        XCTAssert(app.buttons["Purple"].waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Purple"].isSelected && app.buttons["Lavender"].isSelected && app.buttons["Dark"].isSelected)
        let reset = app.buttons["Back to the standard look"]
        for _ in 0..<4 where !reset.exists || !reset.isHittable { app.collectionViews.element(boundBy: app.collectionViews.count - 1).swipeUp() }
        tap(reset)
        for _ in 0..<4 where !app.buttons["Purple"].exists { app.collectionViews.element(boundBy: app.collectionViews.count - 1).swipeDown() }
        XCTAssertFalse(app.buttons["Purple"].isSelected)
        capture("look-reset")
    }

    /// Make a class, drag a new deck into it, and color the class.
    func testMakeClass() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        make("New class", named: "MCAT")
        XCTAssert(app.staticTexts["Drag decks here"].waitForExistence(timeout: 10))
        make("New deck", named: "Biology")
        drag("Biology", onto: "MCAT")
        XCTAssert(app.staticTexts["Drag decks here"].waitForNonExistence(timeout: 10), "the class should hold the deck")
        // Closing the class hides what is in it, and nothing else.
        tap(app.buttons["Hide decks in MCAT"])
        XCTAssert(app.staticTexts["Biology"].waitForNonExistence(timeout: 5))
        XCTAssert(app.staticTexts["Default"].exists)
        tap(app.buttons["Show decks in MCAT"])
        tap(app.staticTexts["MCAT"].firstMatch)
        tap(app.buttons["Deck options"])
        capture("class-menu")
        tap(app.buttons["Color…"])
        tap(app.buttons["Green"])
        capture("class-color")
        tap(app.buttons["Save"])
        XCTAssert(app.buttons["Save"].waitForNonExistence(timeout: 5))
        sleep(1)
        capture("class-page")
        // Renaming a class keeps its decks. Add to the name, then take that off again.
        for (typed, name) in [(" 2", "MCAT 2"), (String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2), "MCAT")] {
            tap(app.buttons["Deck options"])
            tap(app.buttons["Rename…"])
            let field = app.alerts.textFields.firstMatch
            XCTAssert(field.waitForExistence(timeout: 5))
            app.typeText(typed)
            tap(app.alerts.buttons["Save"])
            XCTAssert(app.navigationBars[name].waitForExistence(timeout: 10))
        }
        app.terminate()
        app.launch()
        XCTAssert(app.staticTexts["Biology"].waitForExistence(timeout: 10))
        capture("classes")
        sleep(3) // let the opening sync finish
    }

    /// The other device: the class is here. Take the deck out, use the menu to
    /// put it back, and drag a deck with cards in.
    func testUseClass() {
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()
        XCTAssert(app.staticTexts["Biology"].waitForExistence(timeout: 20), "the class should sync")
        drag("Biology", onto: "Default")
        XCTAssert(app.staticTexts["Drag decks here"].waitForExistence(timeout: 10), "the class should be empty")
        // Holding the row opens the same menu, but XCTest then waits for good
        // for an animation on the iPad.
        tap(app.staticTexts["Biology"].firstMatch)
        tap(app.buttons["Deck options"])
        tap(app.buttons["Move to class"])
        capture("move-menu")
        tap(app.buttons["MCAT"].firstMatch)
        XCTAssert(app.staticTexts["Drag decks here"].waitForNonExistence(timeout: 10))
        drag("Default", onto: "MCAT")
        XCTAssert(app.staticTexts["Drag a deck here to take it out of its class"].waitForExistence(timeout: 10))
        tap(app.staticTexts["MCAT"].firstMatch)
        sleep(1)
        capture("classes")
        // Studying the class brings up the cards of the decks in it.
        tap(app.buttons["Study"])
        XCTAssert(app.buttons["Show answer"].waitForExistence(timeout: 10) || app.staticTexts["Done for now"].exists)
        XCUIDevice.shared.press(.home)
        sleep(4) // let the closing sync finish
    }

    /// Move one card to another deck, then two more together.
    func testMoveCards() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        tap(app.staticTexts["Default"].firstMatch)
        func row(_ name: String) -> XCUIElement {
            app.cells.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        }
        XCTAssert(row("First passage").waitForExistence(timeout: 15))
        tap(row("First passage").buttons["More"].firstMatch)
        tap(app.buttons["Move to deck"])
        capture("move-card")
        tap(app.buttons["MCAT \u{203A} Biology"])
        XCTAssert(row("First passage").waitForNonExistence(timeout: 10), "it should leave this deck")

        tap(row("Second passage").buttons["More"].firstMatch)
        tap(app.buttons["Select several"])
        XCTAssert(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
        // The circle and the text both pick a card.
        let circle = row("Added on the Mac 1").coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: 26, dy: 0))
        circle.tap()
        XCTAssert(app.staticTexts["2 selected"].waitForExistence(timeout: 5), "the circle should pick it")
        circle.tap()
        XCTAssert(app.staticTexts["1 selected"].waitForExistence(timeout: 5), "and let go of it")
        tap(app.staticTexts["Added on the Mac 1"].firstMatch)
        XCTAssert(app.staticTexts["2 selected"].waitForExistence(timeout: 5), "the text should pick it too")
        capture("select-cards")
        tap(app.buttons["Move to deck"])
        tap(app.buttons["MCAT \u{203A} Biology"])
        XCTAssert(row("Second passage").waitForNonExistence(timeout: 10))
        XCTAssertFalse(row("Added on the Mac 1").exists)
        XCTAssert(row("Added on the Mac 2").exists)

        tap(app.navigationBars.buttons.firstMatch)
        tap(app.staticTexts["Biology"].firstMatch)
        XCTAssert(row("First passage").waitForExistence(timeout: 10), "it should be in the other deck")
        XCTAssert(row("Second passage").exists && row("Added on the Mac 1").exists)
        capture("moved-cards")
        XCUIDevice.shared.press(.home)
        sleep(4) // let the closing sync finish
    }

    /// Classes in classes: make one from a class's menu, and drag another in.
    func testNestClasses() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        tap(app.staticTexts["MCAT"].firstMatch)
        tap(app.buttons["Deck options"])
        tap(app.buttons["New class in this class…"])
        let field = app.alerts.textFields.firstMatch
        XCTAssert(field.waitForExistence(timeout: 5))
        type("Exam 1", into: field)
        tap(app.alerts.buttons["Save"])
        XCTAssert(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        tap(app.navigationBars.buttons.firstMatch)
        XCTAssert(app.staticTexts["Exam 1"].waitForExistence(timeout: 10))
        make("New deck", named: "CARS")
        drag("CARS", onto: "Exam 1")
        XCTAssert(app.staticTexts["Drag decks here"].waitForNonExistence(timeout: 10), "the inner class should hold the deck")
        make("New class", named: "Exam 2")
        drag("Exam 2", onto: "MCAT")
        sleep(2)
        capture("nested")
        // Each class hides only what is in it.
        tap(app.buttons["Hide decks in Exam 1"])
        XCTAssert(app.staticTexts["CARS"].waitForNonExistence(timeout: 5))
        XCTAssert(app.staticTexts["Exam 2"].exists)
        tap(app.buttons["Show decks in Exam 1"])
        XCTAssert(app.staticTexts["CARS"].waitForExistence(timeout: 5))
        tap(app.buttons["Hide decks in MCAT"])
        for name in ["Exam 1", "CARS", "Exam 2"] {
            XCTAssert(app.staticTexts[name].waitForNonExistence(timeout: 5), "\(name) should be in MCAT")
        }
        tap(app.buttons["Show decks in MCAT"])
        tap(app.staticTexts["CARS"].firstMatch)
        XCTAssert(app.staticTexts["MCAT \u{203A} Exam 1"].waitForExistence(timeout: 10), "the deck should say where it is")
        capture("nested-deck")
        XCUIDevice.shared.press(.home)
        sleep(4) // let the closing sync finish
    }

    /// The other device: the classes in classes are here, and one can come out.
    func testSeesNestedClasses() {
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()
        XCTAssert(app.staticTexts["CARS"].waitForExistence(timeout: 20), "the inner class should sync")
        tap(app.staticTexts["CARS"].firstMatch)
        let place = app.staticTexts["MCAT \u{203A} Exam 1"]
        XCTAssert(place.waitForExistence(timeout: 10))
        capture("nested")
        tap(app.staticTexts["Exam 1"].firstMatch)
        tap(app.buttons["Deck options"])
        tap(app.buttons["Move to class"])
        tap(app.buttons["Take out of MCAT"])
        sleep(2)
        tap(app.staticTexts["CARS"].firstMatch)
        XCTAssert(place.waitForNonExistence(timeout: 10), "Exam 1 should bring its deck out with it")
        XCUIDevice.shared.press(.home)
        sleep(4) // let the closing sync finish
    }

    /// Picks the newest photo, once the page has asked for an image.
    private func choosePhoto() {
        tap(app.buttons["Photo Library"])
        let photo = app.images.matching(NSPredicate(format: "identifier == 'PXGGridLayout-Info'")).firstMatch
        XCTAssert(photo.waitForExistence(timeout: 20), "the photo library should open")
        sleep(2) // the grid moves while it loads
        // By position, as the picker says its photos can't be tapped.
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        // The picker's button, not the app's own Add behind it.
        tap(app.buttons.matching(NSPredicate(format: "identifier == 'Add' AND label == 'Done'")).firstMatch)
    }

    private func make(_ button: String, named name: String) {
        tap(app.buttons["Add"])
        tap(app.buttons[button])
        let field = app.alerts.textFields.firstMatch
        XCTAssert(field.waitForExistence(timeout: 5))
        type(name, into: field)
        tap(app.alerts.buttons["Save"])
        XCTAssert(app.staticTexts[name].waitForExistence(timeout: 10))
    }

    private func drag(_ deck: String, onto target: String) {
        let from = app.staticTexts[deck].firstMatch, to = app.staticTexts[target].firstMatch
        XCTAssert(from.waitForExistence(timeout: 10) && to.waitForExistence(timeout: 10))
        // Move once the deck lifts. Holding on opens its menu, which then takes the finger.
        from.press(forDuration: 0.55, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.8)
    }

    private func pickType(_ name: String) {
        XCTAssert(app.webViews.textViews.firstMatch.waitForExistence(timeout: 15))
        // The editor remembers the type used last.
        let picker = NSPredicate(format: "label CONTAINS 'Image Occlusion' OR label CONTAINS 'Passage' OR label CONTAINS 'Basic' OR label CONTAINS 'Multiple Choice'")
        let current = app.buttons.matching(picker).firstMatch
        if current.waitForExistence(timeout: 5), current.label.contains(name) { return }
        tap(current)
        tap(app.buttons[name])
    }

    private func field(_ name: String) -> XCUIElement {
        app.webViews.textViews[name].firstMatch
    }

    private func fill(_ name: String, _ text: String) {
        let e = field(name)
        for _ in 0..<6 where !e.isHittable { app.webViews.firstMatch.swipeUp(velocity: .slow) }
        tap(e)
        app.typeText(text)
    }

    private func study(expectingNew: Int) {
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        app.launch()

        tap(app.buttons["Set up sync"])
        type("127.0.0.1:27998", into: app.textFields["Mac address, like my-mac.local"])
        type("tester", into: app.textFields["Username"])
        type("not-a-real-password", into: app.secureTextFields["Password"])
        tap(app.buttons["Connect"])

        XCTAssert(app.descendants(matching: .any)["\(expectingNew) new"].firstMatch.waitForExistence(timeout: 20))
        capture("decks")
        tap(app.staticTexts["Default"].firstMatch)
        tap(app.buttons["Study"])

        tap(choice("Competitive"))
        capture("question")
        tap(app.webViews.buttons["Next"])
        tap(choice("Only the active site"))
        tap(app.buttons["Show answer"])

        let score = app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS '1 of 5 correct'")).firstMatch
        XCTAssert(score.waitForExistence(timeout: 5), "picks should carry over to the answer")
        capture("answer")
        tap(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Easy'")).firstMatch)

        if expectingNew == 2 {
            // The next passage must start clean.
            tap(app.buttons["Show answer"])
            let none = app.webViews.staticTexts.containing(NSPredicate(format: "label CONTAINS '0 of 5 correct'")).firstMatch
            XCTAssert(none.waitForExistence(timeout: 5))
            XCUIDevice.shared.press(.home)
        } else {
            XCTAssert(app.staticTexts["Done for now"].waitForExistence(timeout: 5))
            capture("done")
        }
        sleep(3) // let the closing sync finish
    }

    private func choice(_ text: String) -> XCUIElement {
        app.webViews.buttons.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func tap(_ e: XCUIElement, line: UInt = #line) {
        XCTAssert(e.waitForExistence(timeout: 15), "missing \(e)", line: line)
        e.tap()
    }

    private func type(_ text: String, into e: XCUIElement) {
        tap(e)
        e.typeText(text)
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
