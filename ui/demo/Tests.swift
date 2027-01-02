import XCTest

/// Touches the interface like a person, on simulators and without the engine. Each step leaves a picture in the folder PICTURES.
final class Tests: XCTestCase {
    private var app: XCUIApplication!
    private var number = 0
    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() { continueAfterFailure = true; XCUIDevice.shared.orientation = .portrait }

    // MARK: Helpers

    private func start(_ scene: String = "plain", landscape: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-SolenFastMode", "none"] + (scene == "welcome" ? [] : ["-SolenWelcomed", "YES"])
        app.launchEnvironment = ["SCENE": scene, "SOLEN_FAST_MODE": "off", "LANDSCAPE": "0"]
        app.launch()
        if landscape { XCUIDevice.shared.orientation = .landscapeLeft }
        _ = menu.waitForExistence(timeout: 20)
        sleep(7)
    }

    private var menu: XCUIElement { app.buttons["Menu"].firstMatch }

    private func picture(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["PICTURES"] else { return }
        number += 1
        let test = self.name.split(separator: " ").last.map { $0.dropLast() } ?? "", file = "\(folder)/\(pad ? "iPad" : "iPhone")-\(test)-\(String(format: "%02d", number))-\(name.replacingOccurrences(of: "/", with: "_"))"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: file + ".png"))
    }

    private func check(_ good: Bool, _ what: String, line: UInt = #line) {
        if !good {
            picture("FAILED " + what)
            print("TREE \(what)\n" + app.debugDescription)
        }
        XCTAssertTrue(good, what, line: line)
    }

    /// Anything with this name that can be touched.
    private func thing(_ name: String) -> XCUIElement {
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + ","))
        return all.allElementsBoundByIndex.first { $0.isHittable && $0.elementType != .staticText } ?? all.allElementsBoundByIndex.first { $0.isHittable } ?? all.firstMatch
    }

    private func appears(_ name: String, within seconds: Double = 6) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@ OR placeholderValue CONTAINS[c] %@", name, name)).firstMatch.waitForExistence(timeout: seconds)
    }

    @discardableResult private func tap(_ name: String, line: UInt = #line) -> Bool {
        guard appears(name) else { check(false, "“\(name)” is there", line: line); return false }
        let one = thing(name)
        guard one.exists else { check(false, "“\(name)” can be touched", line: line); return false }
        one.isHittable ? one.tap() : one.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
        usleep(900_000)
        return true
    }

    private func openMenu() { menu.tap(); usleep(1_200_000) }

    /// Taps an entry of the page menu, wherever it is.
    private func choose(_ name: String, line: UInt = #line) {
        openMenu()
        if !thing(name).exists || !thing(name).isHittable { tap("More Tools", line: line) }
        // An entry at the lower edge gets the tap of its neighbour while the list still moves.
        if thing(name).exists, thing(name).frame.maxY > app.frame.maxY - 80 { app.swipeUp(); usleep(1_200_000) }
        tap(name, line: line)
        sleep(1)
    }

    /// Closes what is on top: its own button first, then what a person would do.
    private func leave() {
        for name in ["Done", "Cancel", "Close"] { let one = thing(name); if one.exists, one.isHittable { one.tap(); usleep(1_200_000); return } }
        app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.07)).tap()
        usleep(1_200_000)
    }

    private var isFree: Bool { menu.exists && menu.isHittable }

    // MARK: Tests

    func testEveryMenuEntryOpensAndCloses() {
        start()
        openMenu(); picture("menu"); tap("More Tools"); picture("menu more"); leave()
        if !isFree { leave() }
        for (entry, sign) in [("Bookmarks", "Trips"), ("Reading List", "Wikipedia"), ("History", "Wikipedia"), ("Downloads", "No downloads"), ("Notifications", "No notifications"), ("Settings", "Search Engine"), ("Clear Data", "Clear Data"), ("Passwords", "Passwords"), ("Add to Home Screen", "Add to Home Screen")] {
            choose(entry)
            check(appears(sign), "\(entry) shows its content")
            picture(entry)
            leave()
            check(isFree, "\(entry) closes")
        }
        // The page of the demo is a bookmark already.
        choose("Remove Bookmark"); choose("Add Bookmark"); check(appears("Edit", within: 3), "a bookmark is added at once, and the note offers to edit it")
        // At once: the note goes away after a few seconds.
        app.buttons["Edit"].firstMatch.tap(); check(appears("Folder"), "the editor of the bookmark"); picture("Add Bookmark"); leave(); check(isFree, "the editor closes")
        choose("Share"); sleep(2); picture("Share")
        app.terminate()
    }

    func testMenuEditor() {
        start()
        choose("Edit Menu"); picture("editor")
        let moves = app.buttons.matching(NSPredicate(format: "label == %@", "Move to"))
        check(moves.count > 5, "every row has its button")
        moves.element(boundBy: 0).tap(); sleep(1); picture("editor move")
        tap("More Tools"); picture("editor moved")
        check(pad || !app.staticTexts["Split View"].exists, "no split view on a phone")
        for _ in 0..<6 where !app.buttons["Reset"].isHittable { app.swipeUp() }
        tap("Reset")
        // iOS hides the upper bar of an iPhone Duo while one reads on.
        for _ in 0..<6 where !app.buttons["Done"].exists { app.swipeDown() }
        tap("Done"); picture("menu after the editor")
    }

    func testZoomAndFullScreen() {
        start()
        openMenu(); tap("Larger"); tap("Larger"); picture("larger"); tap("Smaller")
        tap("Full Screen"); sleep(1); picture("full screen")
        check(!isFree, "the bar is gone in full screen")
        app.swipeUp(); sleep(1)
        check(!isFree, "scrolling keeps full screen"); picture("full screen scrolled")
        // Not over the whole screen: a finger beside the island of an iPhone belongs to iOS.
        let page = app.webViews.firstMatch
        page.pinch(withScale: 0.5, velocity: -1.5); usleep(600_000); picture("after one pinch")
        page.pinch(withScale: 0.5, velocity: -1.5); sleep(2); picture("after two pinches")
        // A page that still scrolls takes the large bar with it.
        if !isFree { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "wikipedia.org")).firstMatch.tap(); sleep(1) }
        check(isFree, "two pinches leave full screen")
        // Escape cannot be tried here: XCTest sends the code of the letter x for it.
        openMenu(); tap("Full Screen"); sleep(1)
        XCUIDevice.shared.orientation = .landscapeLeft; sleep(2); picture("full screen landscape")
        check(!isFree, "turning keeps full screen")
    }

    func testReader() {
        start()
        choose("Reader"); sleep(3); picture("reader")
        check(appears("Close Reader"), "the bar shows that the reader is on")
        tap("Close Reader"); sleep(2); picture("reader closed")
        check(!app.buttons["Close Reader"].exists || !app.buttons["Close Reader"].isHittable, "the sign goes away")
        choose("Reader"); sleep(2)
        app.swipeUp(); sleep(1); picture("reader scrolled")
    }

    private func swipe(_ from: Double, _ to: Double) {
        // The arrow is there only as long as the finger.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.6) { self.picture("while swiping") }
        app.coordinate(withNormalizedOffset: .init(dx: from, dy: 0.5)).press(forDuration: 0, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: to, dy: 0.5)), withVelocity: 90, thenHoldForDuration: 1)
        sleep(3)
    }

    func testAddressBar() {
        start()
        // A page that never came is not one to go back to.
        check(appears("browser engine", within: 60), "the first page is there")
        let bar = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "wikipedia.org")).allElementsBoundByIndex.first { $0.isHittable }
        bar?.tap(); sleep(1); picture("editing")
        check(app.textFields.firstMatch.exists && app.keyboards.firstMatch.waitForExistence(timeout: 4) || app.textFields.firstMatch.exists, "the field is there")
        app.typeText("git"); sleep(2); picture("suggestions")
        check(appears("GitHub"), "a page of the history is suggested")
        check(appears("Switch to Tab"), "it is open, and its tab is offered")
        app.typeText("\u{8}\u{8}\u{8}example.com\n"); sleep(4); picture("example")
        check(appears("example.com"), "the address was opened")
        if app.buttons["Back"].firstMatch.exists { tap("Back"); sleep(3); picture("back"); tap("Forward"); sleep(3); picture("forward")
            app.buttons["Back"].firstMatch.press(forDuration: 1); sleep(1); picture("pages behind Back")
            let behind = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Wikipedia")).allElementsBoundByIndex.last { $0.isHittable }
            check(behind != nil, "a long press on Back lists the pages"); behind?.tap(); sleep(3); picture("went to a page of the list")
            check(app.buttons["Forward"].firstMatch.isEnabled, "a page of the list was opened"); tap("Forward"); sleep(3)
            swipe(0.002, 0.6); picture("swiped back"); check(app.buttons["Forward"].firstMatch.isEnabled, "a swipe from the left edge goes back")
            // Touches beside the clock of an iPhone Duo go to iOS.
            swipe(!pad && app.frame.width > app.frame.height * 0.6 ? 0.81 : 0.998, 0.4); picture("swiped forward"); check(!app.buttons["Forward"].firstMatch.exists || !app.buttons["Forward"].firstMatch.isEnabled, "a swipe from the right edge goes forward") }
        tap("Reload"); sleep(2)
        check(isFree, "the bar is there after a reload")
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "example.com")).allElementsBoundByIndex.first { $0.isHittable }
        field?.press(forDuration: 1.5); sleep(1); picture("menu of the address"); check(appears("Copy Link", within: 2), "a long press on the address offers its link")
        if app.buttons["Copy Link"].firstMatch.exists { tap("Copy Link"); sleep(1); field?.press(forDuration: 1); sleep(1); picture("with something to paste") }
    }

    /// Long presses on the buttons for tabs, the plus of an iPhone, and a swipe along the address.
    func testLongPresses() {
        start()
        app.buttons["Tabs"].firstMatch.press(forDuration: 1); sleep(1); picture("menu of Tabs")
        check(appears("Close All Tabs", within: 2), "tabs can be closed from the button"); tap("New Private Tab"); sleep(2); picture("a private tab"); check(appears("Private Mode", within: 3), "a private tab from the menu")
        if app.buttons["Cancel"].firstMatch.exists { tap("Cancel"); sleep(1) }
        app.buttons["Tabs"].firstMatch.press(forDuration: 1); sleep(1); picture("menu of Tabs, private"); tap("Leave Private Mode"); sleep(2); check(appears("wikipedia.org", within: 3) || isFree, "back at the normal tabs")
        if pad { return }
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "wikipedia.org")).allElementsBoundByIndex.first { $0.isHittable }
        check(field != nil, "the address is there")
        if let field {
            let from = field.coordinate(withNormalizedOffset: .init(dx: 0.8, dy: 0.5))
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.9) { for n in 0..<4 { self.picture("sliding \(n)") } }
            from.press(forDuration: 0, thenDragTo: field.coordinate(withNormalizedOffset: .init(dx: 0.1, dy: 0.5)), withVelocity: .fast, thenHoldForDuration: 0); sleep(2); picture("the next tab")
            check(!app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "wikipedia.org")).allElementsBoundByIndex.contains { $0.isHittable }, "a swipe along the address changes the tab")
        }
        check(app.buttons["New Tab"].firstMatch.isHittable, "the plus is in the lower row"); tap("New Tab"); sleep(2); picture("new tab by the plus")
    }

    /// The buttons of the bar, the two rows of an iPhone held upright, and what pulling them up does.
    func testLowBar() {
        start()
        picture(pad ? "one row" : "two rows")
        for name in ["Back", "Forward", "Tabs", "Menu"] {
            let button = app.buttons[name].firstMatch
            check(button.exists && button.frame.width >= 44 && button.frame.height >= 44, "\(name) is large enough")
        }
        if pad { return }
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "wikipedia.org")).allElementsBoundByIndex.first { $0.isHittable }!
        check(field.frame.maxY <= menu.frame.minY, "the address is above the buttons")
        let from = field.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        func pull(_ way: Double, _ name: String) {
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.8) { self.picture(name) }
            from.press(forDuration: 0, thenDragTo: from.withOffset(.init(dx: 0, dy: -way)), withVelocity: 200, thenHoldForDuration: 1)
            sleep(2)
        }
        pull(50, "pulled a little"); check(isFree, "a little is not enough"); picture("fallen back")
        pull(260, "pulled far"); check(appears("New Tab"), "pulling the bar up shows the tabs"); picture("tabs after pulling")
        app.buttons.matching(NSPredicate(format: "label == %@", "Close Tab")).firstMatch.tap(); sleep(1); picture("with a closed tab")
        let top = ["Select", "Done"].map { app.buttons[$0].firstMatch.frame } + app.segmentedControls.allElementsBoundByIndex.map(\.frame)
        for (index, one) in top.enumerated() { for other in top.dropFirst(index + 1) { check(!one.intersects(other), "nothing overlaps above the tabs") } }
        tap("Recently Closed"); picture("recently closed"); app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.4)).tap(); sleep(1)
        tap("Done"); sleep(1); check(isFree, "the overview closes")
        field.tap(); sleep(1); picture("typing"); tap("Cancel"); sleep(1); check(isFree, "the cross ends typing"); picture("typing ended")
        app.terminate()
        start("adding"); sleep(5); picture("an extension came"); check(appears("Extensions"), "its button is there"); check(isFree, "the bar is there after an extension came")
    }

    func testSmallBar() {
        start()
        for _ in 0..<3 { app.swipeUp(velocity: .slow) }; sleep(1); picture("small")
        check(!isFree, "the bar shrinks")
        // A tap on it.
        let chip = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "wikipedia.org")).allElementsBoundByIndex.first { $0.frame.height > 0 }
        // On an iPad it lies in the line with the clock, where XCTest sees nothing to touch.
        check(chip != nil, "the small bar is there"); chip?.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap(); sleep(2); picture("grown by a tap")
        check(isFree, "a tap brings the bar back")
        app.swipeUp(); app.swipeUp(); sleep(1); app.swipeDown(); sleep(1); picture("grown by scrolling")
        check(isFree, "scrolling up brings the bar back")
    }

    func testFind() {
        start()
        choose("Find on Page"); app.typeText("engine"); sleep(2); picture("find")
        tap("Next"); tap("Previous"); picture("find next"); tap("Done"); sleep(1)
        check(isFree, "find closes")
    }

    func testTabs() {
        start()
        func overview() { if app.buttons["Tabs"].firstMatch.isHittable { app.buttons["Tabs"].firstMatch.tap() } else { choose("Tabs") }; sleep(2) }
        overview(); picture("overview")
        check(appears("GitHub"), "the overview shows the tabs")
        // Moving a card. The page behind has buttons with such names too.
        let cards = app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@ OR label CONTAINS %@", "Wikipedia", "GitHub", "MDN")).allElementsBoundByIndex.filter { $0.isHittable && $0.frame.height > 80 }
        // To the right half of the next card: its middle still belongs to the place before it.
        // Not held for long: after half a second its menu opens instead, and a simulator is slow.
        // iOS 16 lifts a card only then, and gives up the menu when the finger moves.
        let old = ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 17
        if cards.count > 1 {
            let name = cards[0].label, place = cards[0].frame
            cards[0].coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).press(forDuration: old ? 0.7 : 0.25, thenDragTo: cards[1].coordinate(withNormalizedOffset: .init(dx: 0.85, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.5); sleep(old ? 4 : 1); picture("moved")
            check(app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch.frame != place, "a held card goes to another place")
        }
        if let card = cards.first { card.press(forDuration: 3); sleep(1); picture("menu of a card"); app.coordinate(withNormalizedOffset: .init(dx: 0.02, dy: 0.5)).tap(); sleep(1) }
        tap("Select"); picture("select")
        for card in cards.prefix(2) where card.isHittable { card.tap() }
        sleep(1); picture("two selected")
        if app.buttons["More"].firstMatch.exists { tap("More"); picture("more"); check(app.buttons["Show Side by Side"].exists == pad, "side by side only where it fits"); tap("Add Bookmarks"); sleep(1); picture("add bookmarks"); if app.buttons["Cancel"].exists { leave() } }  // No sheet if both are bookmarks already.
        if app.buttons["Select"].firstMatch.exists { tap("Select"); for card in cards.prefix(2) where card.isHittable { card.tap() } }
        tap("Add to Group"); tap("New Group"); sleep(1); picture("name of the group"); check(app.alerts.firstMatch.exists, "the name is asked at once"); app.alerts.buttons.allElementsBoundByIndex.last?.tap(); sleep(1); picture("group")
        tap("Private"); sleep(1); picture("private side"); check(appears("No Private Tabs"), "the private side is empty")
        tap("New Tab"); sleep(2); picture("private start page"); check(appears("Private Mode"), "a private tab opens")
        overview(); app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", " Tabs")).firstMatch.tap(); sleep(1); picture("normal side again"); tap("Done"); sleep(1)
        check(isFree, "the overview closes")
    }

    /// Apart from moving a card, which uses the same finger.
    func testMenuOfACard() {
        start(); app.buttons["Tabs"].firstMatch.tap(); sleep(3)
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "GitHub")).allElementsBoundByIndex.first { $0.isHittable && $0.frame.height > 80 }
        card?.press(forDuration: 2); sleep(2); picture("menu of a card"); check(appears("Duplicate"), "a card that is held shows its menu")
        tap("Duplicate"); sleep(2); picture("duplicated")
    }

    func testStartPage() {
        start("start"); picture("start page")
        let mark = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "GitHub")).firstMatch
        if mark.exists { mark.press(forDuration: 3); sleep(1); picture("menu of a page"); tap("Open in New Tab"); sleep(3); picture("opened") } else { check(false, "bookmarks are on the start page") }
    }

    func testSplitView() {
        start(landscape: true); sleep(2)
        openMenu(); picture("menu landscape")
        if !pad {
            tap("More Tools"); check(!app.buttons["Split View"].exists, "no split view on a phone"); picture("no split view"); return
        }
        tap("Split View"); sleep(1); picture("split choices"); app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "GitHub")).allElementsBoundByIndex.first { $0.isHittable }?.tap(); sleep(3); picture("split")
        let button = app.buttons["Split View"].firstMatch
        check(button.exists && button.isHittable, "one button for both halves")
        let divider = app.descendants(matching: .any)["Divider"].firstMatch
        if divider.exists { divider.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: 0.5))); sleep(1); picture("divider") }
        for n in 0..<8 { app.coordinate(withNormalizedOffset: .init(dx: n % 2 == 0 ? 0.25 : 0.8, dy: 0.6)).tap() }
        button.tap(); sleep(1); picture("split menu"); tap("Swap Sides"); sleep(1); picture("swapped")
        button.tap(); sleep(1); tap("End Split View"); sleep(1); picture("split ended")
        check(!button.isHittable, "the button goes away")
    }

    /// All keys with ⌘ are here: after a start of the simulator only the first test that uses ⌘ gets it, later ones send the bare letter.
    func testKeys() throws {
        // There the keys of a test arrive nowhere, not even a letter in a text field.
        try XCTSkipIf(ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 17, "only by hand before iOS 17")
        start(landscape: pad)
        func key(_ key: String, _ flags: XCUIElement.KeyModifierFlags, _ name: String) { app.typeKey(key, modifierFlags: flags); usleep(1_500_000); picture("key " + name) }
        key("f", .command, "find"); check(appears("Find on Page", within: 3), "⌘F"); tap("Done")
        key("+", .command, "larger"); key("-", .command, "smaller"); key("0", .command, "actual size")
        key("t", .command, "new tab"); check(app.textFields.firstMatch.exists, "⌘T")
        app.typeText("example.com\n"); sleep(3)
        key("r", .command, "reload"); key("[", .command, "back"); key("]", .command, "forward")
        key("w", .command, "close"); key("t", [.command, .shift], "reopen"); check(appears("example.com"), "⇧⌘T")
        key("\t", .control, "next tab"); key("\t", [.control, .shift], "previous tab")
        key("1", .command, "first tab"); check(appears("mozilla.org", within: 3), "⌘1"); key("y", .command, "history"); check(appears("Today", within: 3), "⌘Y"); leave(); key(",", .command, "settings"); check(appears("Search Engine", within: 3), "⌘,"); leave()
        key("l", .command, "address"); check(app.textFields.firstMatch.exists, "⌘L"); leave()
        key("n", [.command, .shift], "private tab"); check(appears("Private Mode", within: 2) || app.textFields.firstMatch.exists, "⇧⌘N"); picture("private")
        check((app.textFields.firstMatch.value as? String)?.contains("example") != true, "a new tab does not take the address of the old one")
        key("w", .command, "close while typing")
        check(!app.keyboards.firstMatch.exists, "the keyboard leaves with the tab whose address was typed")
        openMenu(); tap("Full Screen"); sleep(1); check(!isFree, "the bar is gone in full screen")
        // In the menu of an iPhone held sideways one has to scroll first.
        if !pad { XCUIDevice.shared.orientation = .landscapeLeft; sleep(2) }
        key("l", .command, "address after full screen"); check(app.keyboards.firstMatch.exists, "⌘L leaves full screen")
    }

    func testBookmarksPanel() {
        start()
        choose("Bookmarks"); tap("Trips"); picture("folder")
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        tap("Edit"); picture("editing"); tap("Done"); picture("after editing")
        if thing("More").isHittable { tap("More"); picture("more") }
    }

    func testSettings() {
        start()
        choose("Settings"); picture("settings")
        for name in ["Search Engine", "Passwords", "My Details", "Clear Data", "Set Up Fast Mode", "Licenses"] {
            var tries = 0
            // A row at the lower edge counts as hittable, but a touch there belongs to iOS.
            while !(thing(name).exists && thing(name).isHittable && thing(name).frame.midY < app.frame.maxY - 60), tries < 4 { app.swipeUp(velocity: .slow); tries += 1; usleep(500_000) }
            tap(name); sleep(1); picture(name)
            if name == "Set Up Fast Mode" { check(appears("Choose Certificate (.p12)"), "the certificate can be chosen from the settings") }
            // On an iPhone Duo it stands beside the clock on the right.
            let beside = app.buttons["BackButton"].firstMatch
            let back = beside.exists && beside.isHittable ? beside : app.navigationBars.buttons.allElementsBoundByIndex.first { $0.isHittable && $0.label != "Done" && $0.frame.minX < app.frame.midX }
            if let back { back.tap() } else { leave() }
            sleep(1)
            check(appears("Memory Available") || appears("Search Engine"), "back from \(name)")
        }
    }

    func testExtensions() {
        start("extensions"); picture("extensions")
        // Not one whose button is in the bar, too: that has the same name.
        tap("Clipper"); sleep(1); check(appears("Pin to the Address Bar"), "the details of an extension open"); picture("one extension"); app.swipeUp(); picture("one extension, lower part")
        app.terminate()
        start("extensionmenu"); picture("extension menu")
        app.terminate()
        start("popup"); picture("popup")
        app.terminate()
        start("install"); picture("install"); tap("Cancel")
    }

    /// An installed website: from the start page, a page outside of it, the overview and back, the list, and its end.
    func testWebApps() {
        start("app"); picture("start page with apps")
        check(appears("Apps"), "the start page shows the apps")
        tap("Wikipedia"); sleep(6); picture("app")
        check(!menu.isHittable, "an app has no bar")
        app.links["Apple"].firstMatch.exists ? app.links["Apple"].firstMatch.tap() : app.swipeUp()
        sleep(3); picture("app after a link")
        check(!menu.isHittable, "a page of the app has no bar either")
        app.coordinate(withNormalizedOffset: .init(dx: 0, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.7, dy: 0.5))); sleep(3); picture("back")
        for _ in 0..<2 where !app.buttons["Done"].exists { app.coordinate(withNormalizedOffset: .init(dx: 0, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.7, dy: 0.5))); sleep(3) }
        check(app.buttons["Done"].exists, "swiping back from the first page shows the overview"); picture("overview with an app")
        check(appears("Apps"), "the overview has a part for apps")
        tap("New Tab"); sleep(1); check(isFree, "a new tab has its bar"); picture("new tab")
        choose("Apps"); picture("list"); check(appears("MDN"), "the list shows all apps")
        thing("MDN").press(forDuration: 1.2); sleep(1); picture("menu of an app"); tap("Remove"); sleep(1); picture("removing")
        check(appears("The icon stays on the Home Screen"), "Solen says who removes the icon")
        app.alerts.buttons["Remove"].firstMatch.tap(); sleep(1); check(!app.collectionViews.staticTexts["developer.mozilla.org"].exists, "the app is gone"); leave()
        app.terminate()
    }

    /// The bell is in the bar only while something waits to be read.
    func testNotifications() {
        start("notices"); sleep(3); picture("bell")
        check(app.buttons["Notifications"].exists, "an unread notification puts the bell into the bar")
        tap("Notifications"); check(appears("Your watchlist"), "the list shows it"); picture("notifications"); leave()
        check(!app.buttons["Notifications"].exists, "the bell goes back into the menu")
        choose("Notifications"); check(appears("New message"), "what was read stays in the list"); tap("Clear"); check(appears("No notifications"), "the list can be cleared"); leave()
        app.terminate()
    }

    /// The demo is an app of its own: nothing may be handed to LiveContainer.
    func testOutsideLiveContainer() {
        start("fast")
        check(appears("Get It from SideStore", within: 15), "the stores are offered"); picture("fast mode")
        check(!appears("LiveContainer", within: 1), "an app of its own does not speak of LiveContainer")
        app.terminate()
    }

    func testWelcome() {
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-SolenFastMode", "none"]
        app.launchEnvironment = ["SCENE": "welcome", "SOLEN_FAST_MODE": "off", "LANDSCAPE": "0"]
        app.launch()
        usleep(600_000); app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.3)).tap(); usleep(700_000); picture("skipped")
        check(app.buttons["Start"].firstMatch.isHittable, "a tap ends the writing of the mark")
        XCTAssert(app.buttons["Start"].waitForExistence(timeout: 10))
        sleep(3)
        picture("welcome")
        app.buttons["Start"].tap()
        XCTAssert(app.staticTexts["Choose Your Search Engine"].waitForExistence(timeout: 5))
        tap("DuckDuckGo")
        XCTAssert(thing("DuckDuckGo").isSelected)
        picture("welcome-search")
        app.buttons["Continue"].tap()
        XCTAssert(app.staticTexts["Choose Your Search Engine"].waitForNonExistence(timeout: 5))
        // Nobody was asked about fast mode yet: the last step has to let everyone through.
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(en)"]
        app.launch(); sleep(12)
        app.buttons["Start"].tap(); sleep(2); app.buttons["Continue"].tap()
        check(appears("Choose Certificate (.p12)", within: 5), "fast mode is offered at the first start"); picture("welcome-fast")
        app.buttons["Continue Without Fast Mode"].tap(); sleep(2); picture("welcomed")
        check(!appears("Choose Certificate (.p12)", within: 1), "the first start ends without a certificate")
        app.terminate()
    }

    /// The two sides turn into each other while things are open.
    func testTurning() {
        start()
        picture("page upright"); XCUIDevice.shared.orientation = .landscapeLeft; sleep(2); picture("page turned"); XCUIDevice.shared.orientation = .portrait; sleep(2)
        openMenu(); XCUIDevice.shared.orientation = .landscapeLeft; sleep(2); picture("menu turned"); leave(); if !isFree { leave() }
        XCUIDevice.shared.orientation = .portrait; sleep(2); picture("turned back")
        check(isFree, "the bar is there after turning")
        app.buttons["Tabs"].firstMatch.tap(); sleep(2); XCUIDevice.shared.orientation = .landscapeLeft; sleep(2); picture("overview turned")
        XCUIDevice.shared.orientation = .portrait; sleep(2); picture("overview turned back")
    }
}
