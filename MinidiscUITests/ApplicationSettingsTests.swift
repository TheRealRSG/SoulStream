import XCTest

@MainActor
final class ApplicationSettingsTests: XCTestCase {
    func testApplicationSettingsOpensWithoutCrashing() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let local = app.buttons["onboarding.localFiles"]
        if local.waitForExistence(timeout: 5) {
            local.tap()
            let open = app.buttons["onboarding.openLocalLibrary"]
            XCTAssertTrue(open.waitForExistence(timeout: 5))
            open.tap()
        }

        let home = app.tabBars.buttons["Home"]
        XCTAssertTrue(home.waitForExistence(timeout: 10), "Home should appear after launch")
        home.tap()

        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()

        let application = app.buttons["settings.application"].exists
            ? app.buttons["settings.application"]
            : app.buttons["Application"]
        XCTAssertTrue(application.waitForExistence(timeout: 5))
        application.tap()

        XCTAssertTrue(
            app.navigationBars["Application"].waitForExistence(timeout: 5),
            "Settings › Application should open"
        )
        XCTAssertTrue(app.staticTexts["Appearance"].waitForExistence(timeout: 5) || app.buttons["Navigation bar"].exists)
        XCTAssertEqual(app.state, .runningForeground, "Opening Application settings must not crash")

        // Free installs hide the Siri prompt; entitled installs show it. Either is fine
        // as long as the screen stays up.
        let siriUnavailable = app.staticTexts["siri-unavailable"]
        let siriButton = app.buttons["siri-authorization"]
        if siriUnavailable.waitForExistence(timeout: 2) {
            XCTAssertFalse(siriButton.exists)
        }

        XCTAssertTrue(app.navigationBars["Application"].exists)
        XCTAssertEqual(app.state, .runningForeground)
    }
}
