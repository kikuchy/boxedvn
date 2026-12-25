import XCTest

final class ViewportTests: XCTestCase {
    func testSAILaunchAndRotation() { checkRotation(lightweight: false) }

    func testLightweightSAILaunchAndRotation() { checkRotation(lightweight: true) }

    private func checkRotation(lightweight: Bool) {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--viewport-self-test"] + (lightweight ? ["--lightweight-display"] : [])
        app.launch()
        let log = app.staticTexts["runtime-status"]
        let portraitSize = lightweight ? "683x983" : "820x1180"
        let landscapeSize = lightweight ? "983x683" : "1180x820"
        let portrait = NSPredicate(format: "label CONTAINS %@", "BVNVIEW requested=\(portraitSize)")
        expectation(for: portrait, evaluatedWith: log)
        waitForExpectations(timeout: 100)
        // Confirm SAI's own restricted-mode dialog, in the middle of its canvas.
        // The guest reports its viewport before Wine has drawn/centered the dialog.
        let ready = NSPredicate(format: "label CONTAINS %@", "window=\(portraitSize)")
        Thread.sleep(forTimeInterval: 4)
        for _ in 0..<3 where !ready.evaluate(with: log) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: lightweight ? 0.533 : 0.526)).tap()
            let check = XCTNSPredicateExpectation(predicate: ready, object: log)
            if XCTWaiter.wait(for: [check], timeout: 6) == .completed { break }
        }
        XCTAssertTrue(ready.evaluate(with: log), log.label)
        XCUIDevice.shared.orientation = .landscapeLeft
        let rotated = NSPredicate(format: "label CONTAINS %@", "BVNVIEW requested=\(landscapeSize) window=\(landscapeSize)")
        expectation(for: rotated, evaluatedWith: log)
        waitForExpectations(timeout: 40)
        print("BVN rotation result: \(log.label)")
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "SAI on rotated iPad Simulator"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCUIDevice.shared.orientation = .portrait
        expectation(for: NSPredicate(format: "label CONTAINS %@", "BVNVIEW requested=\(portraitSize) window=\(portraitSize)"), evaluatedWith: log)
        waitForExpectations(timeout: 20)
    }
}

extension ViewportTests {
    func testDetachAsksBeforeRestart() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--viewport-self-test", "--drive-self-test"]
        app.launch()
        let log = app.staticTexts["runtime-status"]
        let ready = NSPredicate(format: "label CONTAINS %@", "BVNDRIVE")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: log)], timeout: 100), .completed)
        let drive = app.buttons["D: ドライブ設定"]
        let detach = app.buttons["割り当てを解除"]
        let warning = app.alerts["D: の割り当てを解除しますか？"]
        drive.tap()
        XCTAssertTrue(detach.waitForExistence(timeout: 10))
        detach.tap()
        XCTAssertTrue(warning.waitForExistence(timeout: 10))
        XCTAssertTrue(warning.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "未保存の作業は失われます")).firstMatch.exists)
        warning.buttons["キャンセル"].tap()
        drive.tap()
        XCTAssertTrue(detach.waitForExistence(timeout: 10), "Cancel must preserve the mounted folder")
        detach.tap()
        XCTAssertTrue(warning.waitForExistence(timeout: 10))
        warning.buttons["解除して再起動"].tap()
        let restarting = NSPredicate(format: "label CONTAINS %@", "SAIを起動しています")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restarting, object: log)], timeout: 35), .completed)
        drive.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "まだフォルダを割り当てていません")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(detach.exists)
    }
}
