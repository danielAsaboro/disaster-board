import XCTest

// Runs against a real board instead of mock data. Start a peer first
// (`node bin/board.js -s ./data/mac`), then:
// TEST_RUNNER_BOARD_KEY=<key> xcodebuild test ... -only-testing:DisasterBoardUITests/LiveTests
final class LiveTests: XCTestCase {
  func testPostReachesThePeer() throws {
    let key = try XCTUnwrap(ProcessInfo.processInfo.environment["BOARD_KEY"], "set TEST_RUNNER_BOARD_KEY")
    let person = ProcessInfo.processInfo.environment["POST_NAME"] ?? "Emeka Okafor"
    let app = XCUIApplication()
    app.launchArguments = ["-onboarded", "YES", "-boardKey", key, "-displayName", UIDevice.current.name]
    app.launch()

    XCTAssertTrue(app.staticTexts["Ada Obi"].waitForExistence(timeout: 60), "never synced the peer's posts")
    app.buttons["New post"].tap()
    let name = app.textFields["name"]
    name.tap()
    name.typeText(person)
    let place = app.textFields["place"]
    place.tap()
    place.typeText("Ikorodu garage")
    app.buttons["Post"].tap()
    XCTAssertTrue(app.staticTexts["On the board"].waitForExistence(timeout: 30), "no phone took the post")
    app.buttons["Done"].tap()
    XCTAssertTrue(app.staticTexts[person].waitForExistence(timeout: 5))
  }
}
