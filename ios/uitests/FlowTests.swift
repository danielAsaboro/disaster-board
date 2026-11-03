import XCTest

// Taps through every flow the way a person would. Runs on mock data until the
// P2P layer is wired in, then the same flows run against real peers.
final class FlowTests: XCTestCase {
  private let key = "c0b3f0bc82f98b17deee97e6b3fa26dfe97e04ae9a080279dcb5c69b9f82ed66"
  private var app: XCUIApplication!

  override func setUp() {
    continueAfterFailure = false
  }

  private func launch(_ args: String...) {
    app = XCUIApplication()
    app.launchArguments = ["-mock", "YES"] + args
    app.launch()
  }

  private func onBoard() {
    launch("-onboarded", "YES")
    XCTAssertTrue(app.staticTexts["Ada Obi"].waitForExistence(timeout: 8), "board never loaded")
  }

  private func tab(_ name: String) {
    let inBar = app.tabBars.buttons[name]
    (inBar.exists ? inBar : app.buttons[name].firstMatch).tap()
  }

  private func type(_ text: String, into id: String) {
    let field = app.textFields[id].exists ? app.textFields[id] : app.textViews[id]
    XCTAssertTrue(field.waitForExistence(timeout: 4), "no field \(id)")
    field.tap()
    field.typeText(text)
  }

  func testJoinRejectsBadKeyThenJoins() {
    launch("-onboarded", "NO")
    app.buttons["Join a board"].tap()
    type("abc123", into: "boardKey")
    app.buttons["Join"].tap()
    XCTAssertTrue(app.staticTexts["That isn't a board key. Scan the code again or paste the full key"].waitForExistence(timeout: 5))

    let field = app.textFields["boardKey"].exists ? app.textFields["boardKey"] : app.textViews["boardKey"]
    field.tap()
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + key)
    app.buttons["Join"].tap()

    XCTAssertTrue(app.navigationBars["Before you start"].waitForExistence(timeout: 5))
    app.buttons["Allow"].firstMatch.tap()
    app.buttons["Allow"].firstMatch.tap()
    XCTAssertEqual(app.buttons.matching(identifier: "Allow").count, 0)
    app.buttons["Open the board"].tap()
    XCTAssertTrue(app.staticTexts["Ada Obi"].waitForExistence(timeout: 8))
  }

  func testStartBoardAndShare() {
    launch("-onboarded", "NO")
    app.buttons["Start a new board"].tap()
    XCTAssertFalse(app.buttons["Create board"].isEnabled)
    type("Lekki flood", into: "boardName")
    app.buttons["Create board"].tap()
    XCTAssertTrue(app.staticTexts["Lekki flood"].waitForExistence(timeout: 4))
    XCTAssertTrue(app.buttons["Copy key"].exists)
    app.buttons["Continue"].tap()
    app.buttons["Open the board"].tap()
    XCTAssertTrue(app.navigationBars["Lekki flood"].waitForExistence(timeout: 8) || app.staticTexts["Lekki flood"].exists)
  }

  func testReportMissingShowsOnBoard() {
    onBoard()
    app.buttons["New post"].tap()
    XCTAssertFalse(app.buttons["Post"].isEnabled)
    type("Emeka Okafor", into: "name")
    type("Ikorodu garage", into: "place")
    app.buttons["Post"].tap()
    XCTAssertTrue(app.staticTexts["On the board"].waitForExistence(timeout: 6) || app.staticTexts["Saved on your phone"].exists)
    app.buttons["Done"].tap()
    XCTAssertTrue(app.staticTexts["Emeka Okafor"].waitForExistence(timeout: 4))
  }

  func testReviewMatchMarksFound() {
    onBoard()
    app.buttons["Review"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["Same person?"].waitForExistence(timeout: 4))
    app.buttons["Yes, mark found"].tap()
    XCTAssertFalse(app.buttons["Review"].waitForExistence(timeout: 2))
    XCTAssertTrue(app.buttons["Found 2"].exists || app.staticTexts["Found 2"].exists)
  }

  func testNotThemDismissesMatch() {
    onBoard()
    app.buttons["Review"].firstMatch.tap()
    app.buttons["Not them"].tap()
    XCTAssertFalse(app.buttons["Review"].waitForExistence(timeout: 2))
    XCTAssertTrue(app.staticTexts["Ada Obi"].exists)
  }

  func testMarkPersonFoundFromDetail() {
    onBoard()
    app.staticTexts["Tunde Bakare"].tap()
    app.buttons["Mark found"].tap()
    type("At the Red Cross desk", into: "updateNote")
    app.buttons["Post"].tap()
    XCTAssertTrue(app.staticTexts["Found"].waitForExistence(timeout: 4))
    XCTAssertTrue(app.staticTexts["At the Red Cross desk"].exists)
  }

  func testSearchFiltersPeople() {
    onBoard()
    let search = app.searchFields.firstMatch
    if !search.exists { app.buttons["Search"].firstMatch.tap() }
    XCTAssertTrue(search.waitForExistence(timeout: 4))
    search.tap()
    search.typeText("Tunde")
    XCTAssertTrue(app.staticTexts["Tunde Bakare"].waitForExistence(timeout: 3))
    XCTAssertFalse(app.staticTexts["Mama Iyabo Lawal"].exists)
  }

  func testHelpFilterAndOffer() {
    onBoard()
    tab("Help")
    XCTAssertTrue(app.staticTexts["Two canoes going out"].waitForExistence(timeout: 4))
    app.buttons["Food"].tap()
    XCTAssertTrue(app.staticTexts["Hot meals"].waitForExistence(timeout: 2))
    XCTAssertFalse(app.staticTexts["Two canoes going out"].exists)
    app.buttons["All"].tap()
    app.buttons["Offer help"].firstMatch.tap()
    type("Pickup truck to Mile 12", into: "helpTitle")
    type("Ikorodu roundabout", into: "helpPlace")
    app.buttons["Post"].tap()
    app.buttons["Done"].tap()
    XCTAssertTrue(app.staticTexts["Pickup truck to Mile 12"].waitForExistence(timeout: 4))
  }

  func testNearbyAndShare() {
    onBoard()
    tab("Nearby")
    XCTAssertTrue(app.staticTexts["Met earlier"].waitForExistence(timeout: 4))
    app.buttons["Share board"].tap()
    XCTAssertTrue(app.buttons["Copy key"].waitForExistence(timeout: 4))
    app.buttons["Close"].tap()
    XCTAssertFalse(app.buttons["Copy key"].waitForExistence(timeout: 2))
  }

  func testEmptyFailedAndAloneStates() {
    launch("-onboarded", "YES", "-previewLoad", "empty")
    XCTAssertTrue(app.staticTexts["No one reported missing"].waitForExistence(timeout: 8))

    launch("-onboarded", "YES", "-previewLoad", "failed")
    XCTAssertTrue(app.staticTexts["Couldn't open the board"].waitForExistence(timeout: 8))
    app.buttons["Try again"].tap()
    XCTAssertTrue(app.staticTexts["Ada Obi"].waitForExistence(timeout: 8))

    launch("-onboarded", "YES", "-tab", "nearby", "-previewSync", "alone")
    XCTAssertTrue(app.staticTexts["You're on your own for now"].waitForExistence(timeout: 8))
  }

  func testLeaveBoardReturnsToWelcome() {
    onBoard()
    tab("You")
    app.buttons["Leave board"].tap()
    app.buttons["Leave and delete posts on this phone"].tap()
    XCTAssertTrue(app.buttons["Join a board"].waitForExistence(timeout: 4))
  }
}
