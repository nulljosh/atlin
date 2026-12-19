import StoreKitTest
import XCTest

/// Buys Pro in the real app from Apple's local test store: no card, no Apple ID, nothing charged.
/// The plans come from the .storekit file, so keep its price and trial the same as App Store Connect.
/// Needs a signed build (CODE_SIGN_IDENTITY=-) on iOS 26.2: from 26.3 to 26.5 the simulator ignores test stores outside Xcode.
@MainActor
final class PaywallTests: XCTestCase {
    // The app's own words and the way to its Get Pro button. The rest is the same in every app.
    private let proName = "Atlin Pro", plans = "Atlin", yearly = "com.nulljosh.brick.pro.yearly"

    /// A fresh launch, on the screen with the Get Pro button.
    private func openPro() { launch(["-openSaved", "YES", "-detent", "large", "-noLocate", "YES"] + homes) }

    private var store: SKTestSession!
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        store = try SKTestSession(configurationFileNamed: plans)
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
    }

    /// Locked, plans, buy, unlocked, still unlocked after a restart, locked again once the plan runs out.
    /// The "paywall" picture is also the App Review image.
    func testBuyUnlocksAndExpiryLocks() throws {
        openPro()
        waitFor("Get \(proName)")
        app.buttons["get-pro"].firstMatch.tap()
        let screen = waitFor("14.99")
        sleep(5)   // the plans fade in, and a sheet in the wrong place closes itself
        picture("paywall")
        for (what, pattern) in [("title", proName), ("yearly price", "14\\.99"), ("monthly price", "[^0-9]1\\.99"), ("3-day trial", "(3|three)[ -]?days?"), ("restore", "restore")] {
            XCTAssertNotNil(screen.range(of: pattern, options: [.regularExpression, .caseInsensitive]), "\(what) missing from: \(screen)")
        }
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Try It Free'")).firstMatch.tap()
        XCTAssert(waitFor("You have \(proName)").contains("$150 since you saved it"))
        picture("bought")
        XCTAssertEqual(store.allTransactions().map(\.productIdentifier), [yearly])

        openPro()
        waitFor("You have \(proName)")

        try store.expireSubscription(productIdentifier: yearly)
        openPro()
        waitFor("Get \(proName)")
        picture("expired")
    }

    /// Two saved homes, handed to the app as launch arguments, so the test needs no live feed.
    private var homes: [String] {
        let rows = [("t1", "1 Test Street", 2100), ("t2", "2 Test Street", 2400)].map { id, address, price in
            """
            {"id":"\(id)","address":"\(address)","currency":"CAD","mode":"rent","price":\(price),"beds":2,"baths":1,"sqft":800,"type":"condo","lat":49.28,"lng":-123.12,"photos":[]}
            """
        }
        func plist(_ json: String) -> String { "<" + json.utf8.map { String(format: "%02x", $0) }.joined() + ">" }
        // The app has since seen the first home $150 cheaper.
        return ["-saved", plist("[" + rows.joined(separator: ",") + "]"), "-latest", plist("{\"t1\":1950}")]
    }

    /// Saved homes are free; a note opens the plans.
    func testNotesAskForPro() {
        openPro()
        let screen = waitFor("Add a private note")
        XCTAssert(screen.contains("1 Test Street"))
        XCTAssertFalse(screen.contains("since you saved it"))
        app.buttons["Add a private note"].firstMatch.tap()
        waitFor("Compare saved homes side by side")
    }

    /// Homes, Saved and Settings along the bottom; signing in is under Settings.
    func testTabs() {
        launch(["-detent", "large", "-noLocate", "YES"] + homes)
        let first = waitFor("Settings")
        for name in ["Homes", "Saved"] { XCTAssert(first.contains(name), "\(name) tab missing from: \(first)") }
        picture("homes")
        app.tabBars.buttons["Saved"].firstMatch.tap()
        waitFor("1 Test Street")
        picture("saved")
        app.tabBars.buttons["Settings"].firstMatch.tap()
        waitFor("Continue with Apple")
        picture("settings")
    }

    private func launch(_ arguments: [String]) {
        app.terminate()
        app.launchArguments = arguments
        app.launch()
    }

    /// One whole snapshot every few seconds: a live query times out on a slow CI simulator.
    @discardableResult
    private func waitFor(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        var screen = ""
        for _ in 0..<15 {
            sleep(3)
            if let now = try? app.snapshot() { screen = labels(in: now).joined(separator: " | ") }
            if screen.contains(text) { return screen }
        }
        picture("missing")
        XCTFail("\(text) missing from: \(screen)", file: file, line: line)
        return screen
    }

    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func labels(in element: XCUIElementSnapshot) -> [String] {
        (element.label.isEmpty ? [] : [element.label]) + element.children.flatMap { labels(in: $0) }
    }
}
