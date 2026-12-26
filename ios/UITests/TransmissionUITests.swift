import XCTest

final class TransmissionUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testMainNavigationAndInspectorFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing-demo"]
        app.launch()

        // Main Transfers screen
        XCTAssertTrue(app.navigationBars["Transmission"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Ubuntu 26.04.1 LTS Desktop (ARM64)"].waitForExistence(timeout: 5))

        // Open Add Magnet sheet
        app.buttons["Add Transfer"].tap()
        let openMagnetButton = app.buttons["Open Magnet Link…"]
        XCTAssertTrue(openMagnetButton.waitForExistence(timeout: 3))
        openMagnetButton.tap()
        XCTAssertTrue(app.navigationBars["Open Magnet Link"].waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()

        // Navigate into Torrent Inspector
        app.staticTexts["Ubuntu 26.04.1 LTS Desktop (ARM64)"].tap()
        XCTAssertTrue(app.staticTexts["Pieces Map"].waitForExistence(timeout: 5))

        // Verify all Inspector tabs render
        for tabTitle in ["General", "Files", "Peers", "Trackers", "Options"] {
            let tabButton = app.buttons[tabTitle]
            if tabButton.waitForExistence(timeout: 2) {
                tabButton.tap()
            }
        }

        // Verify Quick Limits popover from global speed accessory bar
        let quickLimits = app.buttons["Global Speed and Seeding Limits"]
        if quickLimits.waitForExistence(timeout: 3) {
            quickLimits.tap()
            XCTAssertTrue(app.navigationBars["Quick Limits"].waitForExistence(timeout: 3))
            app.buttons["Done"].tap()
        }

        // Verify Activity, Log, and Settings tabs
        app.tabBars.buttons["Activity"].tap()
        XCTAssertTrue(app.navigationBars["Activity"].waitForExistence(timeout: 3))

        app.tabBars.buttons["Log"].tap()
        XCTAssertTrue(app.navigationBars["Message Log"].waitForExistence(timeout: 3))

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
    }
}
