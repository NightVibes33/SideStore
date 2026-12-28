import XCTest
import UIKit

// Metadata-only tests. No account, pairing, signing, installation or IPA requests.
final class DisposableUpgradeSmoke: XCTestCase {
    private let count = 120
    private let batch = 12
    private let origin = "http://127.0.0.1:8765"
    private let favoriteName = "Upgrade App 001-001"
    private let themeName = "Upgrade Regression"

    private func sourceName(_ i: Int) -> String { String(format: "Upgrade Source %03d", i) }
    private func start(_ app: XCUIApplication, fresh: Bool) {
        continueAfterFailure = false
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        if fresh && !app.tabBars.buttons["Browse"].exists {
            let start = app.buttons["Get Started"]
            XCTAssertTrue(start.waitForExistence(timeout: 45))
            start.tap()
            for _ in 0..<3 {
                let later = app.buttons["Set Up Later"]
                XCTAssertTrue(later.waitForExistence(timeout: 15))
                later.tap()
            }
            let open = app.buttons["Open SideStore"]
            XCTAssertTrue(open.waitForExistence(timeout: 15)); open.tap()
        }
        XCTAssertTrue(app.tabBars.buttons["Browse"].waitForExistence(timeout: 45), "Main interface unavailable; no fake session or storage fallback")
    }

    private func capture(_ label: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = label; shot.lifetime = .keepAlways; add(shot)
    }

    private func element(_ id: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func reveal(_ e: XCUIElement, in scroller: XCUIElement, name: String, upFirst: Bool = true, limit: Int = 45) {
        for direction in [upFirst, !upFirst] {
            for _ in 0..<limit {
                if e.exists && e.isHittable { return }
                XCTAssertTrue(scroller.exists, "Missing scroll container: \(name)")
                if direction { scroller.swipeUp() } else { scroller.swipeDown() }
            }
        }
        XCTAssertTrue(e.exists && e.isHittable, "Unreachable \(name)")
    }

    private func tab(_ title: String, _ app: XCUIApplication) {
        let b = app.tabBars.buttons[title]
        XCTAssertTrue(b.waitForExistence(timeout: 20), "Missing \(title) tab")
        b.tap()
        XCTAssertEqual(app.state, .runningForeground)
    }

    private func source(_ i: Int, _ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", sourceName(i))).firstMatch
    }

    private func closeSettingsPage(_ app: XCUIApplication, parent: String) {
        let back = app.navigationBars.buttons[parent].firstMatch
        if back.exists && back.isHittable { back.tap() }
        else {
            let generic = app.navigationBars.buttons["Back"].firstMatch
            XCTAssertTrue(generic.exists && generic.isHittable); generic.tap()
        }
    }

    private func sourceBatch(_ indices: Range<Int>, _ app: XCUIApplication) {
        let plus = app.navigationBars["Sources"].buttons["Add"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20)); plus.tap()
        let input = app.textFields["apps.sidestore.io"]
        XCTAssertTrue(input.waitForExistence(timeout: 20))
        // Use the ordinary bulk paste route, not directly written Core Data.
        UIPasteboard.general.string = indices.map { "\(origin)/source/\($0).json" }.joined(separator: "\n")
        input.tap(); input.tap()
        let paste = app.collectionViews.staticTexts["Paste"].firstMatch
        if paste.waitForExistence(timeout: 3) { paste.tap() }
        else {
            input.press(forDuration: 1)
            let menu = app.menuItems["Paste"].firstMatch
            if menu.waitForExistence(timeout: 5) { menu.tap() }
            else {
                let button = app.buttons["Paste"].firstMatch
                XCTAssertTrue(button.waitForExistence(timeout: 5), "Bulk paste action missing"); button.tap()
            }
        }
        if app.keyboards.count > 0 { input.typeText("\n") }
        let collection = app.collectionViews.firstMatch
        for i in indices {
            let cell = collection.cells.containing(NSPredicate(format: "label CONTAINS %@", sourceName(i))).firstMatch
            if i == indices.lowerBound {
                XCTAssertTrue(cell.waitForExistence(timeout: 60), "Synthetic source previews did not load")
            }
            let add = cell.buttons["add"]
            reveal(add, in: collection, name: sourceName(i), limit: 18)
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: add)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed)
            add.tap()
        }
        let done = app.navigationBars["Add Source"].buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 15)); done.tap()
        var confirmed = Set<Int>()
        for _ in indices {
            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 30), "Missing source confirmation")
            let matches = indices.filter { alert.label.contains(sourceName($0)) || alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", sourceName($0))).firstMatch.exists }
            XCTAssertEqual(matches.count, 1, "Only synthetic fixture sources may be approved")
            XCTAssertTrue(confirmed.insert(matches[0]).inserted, "Duplicate source confirmation")
            let approve = alert.buttons["Add Source"]
            XCTAssertTrue(approve.exists); approve.tap()
        }
        XCTAssertEqual(confirmed.count, indices.count)
        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 35))
    }

    private func openTheme(_ app: XCUIApplication) {
        tab("Settings", app)
        let settings = element("settings.userCustomizations", app)
        reveal(settings, in: app.tables.firstMatch, name: "User Customizations")
        settings.tap()
        let open = app.buttons["appearance.openThemeEditor"]
        XCTAssertTrue(open.waitForExistence(timeout: 20)); open.tap()
        XCTAssertTrue(element("theme.appearance", app).waitForExistence(timeout: 20))
    }

    private func themeScroll(_ app: XCUIApplication) -> XCUIElement {
        let editor = app.scrollViews["theme.editor"]
        return editor.exists ? editor : app.scrollViews.firstMatch
    }

    private func themeMenu(_ id: String, _ title: String, _ app: XCUIApplication) {
        let control = element(id, app)
        reveal(control, in: themeScroll(app), name: id)
        control.tap()
        let option = app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 12)); option.tap()
    }

    private func collapsePreview(_ app: XCUIApplication) {
        let toggle = app.buttons["theme.preview.toggle"]
        reveal(toggle, in: themeScroll(app), name: "Preview")
        if toggle.label == "Hide screen preview" { toggle.tap() }
        XCTAssertEqual(toggle.label, "Show screen preview")
    }

    private func setTheme(_ app: XCUIApplication) {
        openTheme(app); collapsePreview(app)
        themeMenu("theme.appearance", "Light", app)
        let field = app.textFields["theme.hex.background"]
        reveal(field, in: themeScroll(app), name: "Background HEX")
        field.tap()
        let text = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: text.count) + "D8F2DA")
        let apply = app.buttons["theme.commit.background"]
        reveal(apply, in: themeScroll(app), name: "Apply background")
        XCTAssertTrue(apply.isEnabled); apply.tap()
        XCTAssertEqual(field.value as? String, "#D8F2DA")
        let name = app.textFields["theme.saved.name"]
        reveal(name, in: themeScroll(app), name: "Named theme")
        name.tap(); name.typeText(themeName)
        let save = app.buttons["theme.saved.save"]
        reveal(save, in: themeScroll(app), name: "Save theme")
        save.tap()
        let stored = app.buttons["Apply " + themeName]
        reveal(stored, in: themeScroll(app), name: "Saved theme")
        capture("baseline-theme")
        app.buttons["appearance.dismissThemeEditor"].tap()
        closeSettingsPage(app, parent: "Settings")
    }

    private func verifyTheme(_ app: XCUIApplication, label: String) {
        openTheme(app); collapsePreview(app)
        let field = app.textFields["theme.hex.background"]
        reveal(field, in: themeScroll(app), name: "Persisted background")
        XCTAssertEqual(field.value as? String, "#D8F2DA", "Palette lost during upgrade")
        let saved = app.buttons["Apply " + themeName]
        reveal(saved, in: themeScroll(app), name: "Persisted theme")
        capture(label)
        app.buttons["appearance.dismissThemeEditor"].tap()
        closeSettingsPage(app, parent: "Settings")
    }

    private func favorite(_ app: XCUIApplication, save: Bool) {
        if save {
            tab("Sources", app)
            let row = source(1, app)
            reveal(row, in: app.collectionViews.firstMatch, name: sourceName(1), upFirst: false)
            row.tap()
            let heart = app.buttons.matching(identifier: "FavoriteHeartButton").matching(NSPredicate(format: "label == %@", "Add \(favoriteName) to Favorites")).firstMatch
            reveal(heart, in: app.collectionViews.firstMatch, name: "Fixture favorite heart")
            heart.tap()
            let filled = app.buttons.matching(identifier: "FavoriteHeartButton").matching(NSPredicate(format: "label == %@", "Remove \(favoriteName) from Favorites")).firstMatch
            XCTAssertTrue(filled.waitForExistence(timeout: 20)); XCTAssertEqual(filled.value as? String, "Saved")
            capture("baseline-source-favorite")
        }
        tab("Settings", app)
        let row = element("settings.favorites", app)
        reveal(row, in: app.tables.firstMatch, name: "Favorites settings row")
        row.tap()
        let item = app.staticTexts[favoriteName]
        XCTAssertTrue(item.waitForExistence(timeout: 20), "Favorite lost")
        XCTAssertTrue(app.buttons["favorites.openDetails"].waitForExistence(timeout: 15))
        capture(save ? "baseline-favorites" : "upgraded-favorites")
        closeSettingsPage(app, parent: "Settings")
    }

    private func browse(_ app: XCUIApplication, label: String) {
        tab("Browse", app)
        let col = app.collectionViews.firstMatch
        XCTAssertTrue(col.waitForExistence(timeout: 25))
        XCTAssertTrue(col.cells.firstMatch.waitForExistence(timeout: 35), "Populated Browse must display actual cells")
        capture(label + "-browse-top")
        for _ in 0..<5 {
            col.swipeUp()
            XCTAssertEqual(app.state, .runningForeground, "Browse crashed during scroll")
        }
        XCTAssertTrue(col.cells.firstMatch.exists)
        capture(label + "-browse-scroll")
    }

    private func sort(_ app: XCUIApplication, choose: String) {
        let menu = app.buttons["SourcesSortMenu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 20))
        menu.tap()
        let choice = app.buttons[choose].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 15)); choice.tap()
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", choose), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 20), .completed)
    }

    func test01PopulatePublishedRelease() {
        #if targetEnvironment(simulator)
        let app = XCUIApplication()
        let token = addUIInterruptionMonitor(withDescription: "Notifications only") { alert in
            guard alert.label.contains("SideStore"), alert.label.contains("Notifications") else { return false }
            let b = alert.buttons["Don’t Allow"]; guard b.exists else { return false }; b.tap(); return true
        }
        defer { removeUIInterruptionMonitor(token) }
        start(app, fresh: true)
        tab("Sources", app)
        for i in stride(from: 1, through: count, by: batch) {
            sourceBatch(i..<min(count + 1, i + batch), app)
            print("Saved fixture sources through \(min(count, i + batch - 1)) of \(count)")
        }
        let last = source(count, app)
        reveal(last, in: app.collectionViews.firstMatch, name: sourceName(count), limit: 65)
        capture("baseline-sources-populated")
        favorite(app, save: true)
        setTheme(app)
        browse(app, label: "baseline")
        app.terminate()
        #else
        XCTFail("Must run on a disposable simulator")
        #endif
    }

    func test02VerifyUpgradeWithUnavailableFeed() {
        #if targetEnvironment(simulator)
        let app = XCUIApplication(); start(app, fresh: false)
        favorite(app, save: false)
        verifyTheme(app, label: "upgraded-theme")
        browse(app, label: "upgraded-unavailable-feed")
        tab("Sources", app)
        sort(app, choose: "Name Z–A")
        let last = source(count, app)
        reveal(last, in: app.collectionViews.firstMatch, name: sourceName(count), upFirst: false)
        let visibleDescending = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Upgrade Source ")).allElementsBoundByIndex.filter { $0.isHittable }.sorted { $0.frame.minY < $1.frame.minY }
        XCTAssertTrue(visibleDescending.first?.label.hasPrefix(sourceName(count)) == true, "Descending list did not place the last fixture first")
        capture("upgraded-sources-descending")
        last.tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 15))
        let exact = app.staticTexts[sourceName(count)]
        let appRow = app.staticTexts["Upgrade App 120-001"]
        XCTAssertTrue(exact.exists || appRow.waitForExistence(timeout: 20), "Wrong repository opened after sorting")
        capture("upgraded-correct-source-detail")
        app.terminate(); start(app, fresh: false)
        tab("Sources", app)
        let menu = app.buttons["SourcesSortMenu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 20))
        XCTAssertEqual(menu.value as? String, "Name Z–A")
        capture("upgraded-sort-relaunch")
        app.terminate()
        #else
        XCTFail("Must run on a disposable simulator")
        #endif
    }

    func test03SlowRefreshAndSort() {
        #if targetEnvironment(simulator)
        let app = XCUIApplication(); start(app, fresh: false); tab("Sources", app)
        let col = app.collectionViews.firstMatch
        XCTAssertTrue(col.waitForExistence(timeout: 25))
        // Actual refresh gesture, while fixture server deliberately delays requests.
        col.swipeDown()
        sort(app, choose: "Name A–Z")
        let first = source(1, app)
        reveal(first, in: col, name: sourceName(1), upFirst: false)
        let visibleAscending = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Upgrade Source ")).allElementsBoundByIndex.filter { $0.isHittable }.sorted { $0.frame.minY < $1.frame.minY }
        XCTAssertTrue(visibleAscending.first?.label.hasPrefix(sourceName(1)) == true, "Ascending list did not place the first fixture first")
        capture("slow-refresh-sort")
        first.tap()
        let exact = app.staticTexts[sourceName(1)]
        let row = app.staticTexts[favoriteName]
        XCTAssertTrue(exact.exists || row.waitForExistence(timeout: 20), "Sort changed repo identity")
        capture("slow-refresh-correct-source")
        app.terminate(); start(app, fresh: false); tab("Sources", app)
        XCTAssertEqual(app.buttons["SourcesSortMenu"].value as? String, "Name A–Z")
        favorite(app, save: false)
        app.terminate()
        #else
        XCTFail("Must run on a disposable simulator")
        #endif
    }
}
