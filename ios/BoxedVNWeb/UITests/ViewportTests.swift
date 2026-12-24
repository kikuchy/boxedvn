import XCTest

final class ViewportTests: XCTestCase {
    func testSAILaunchAndRotation() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--viewport-self-test"]
        app.launch()
        let log = app.staticTexts["runtime-status"]
        let portrait = NSPredicate(format: "label CONTAINS %@", "BVNVIEW requested=820x1180")
        expectation(for: portrait, evaluatedWith: log)
        waitForExpectations(timeout: 100)
        // Confirm SAI's own restricted-mode dialog, in the middle of its canvas.
        // The guest reports its viewport before Wine has drawn/centered the dialog.
        let ready = NSPredicate(format: "label CONTAINS %@", "window=820x1180")
        Thread.sleep(forTimeInterval: 4)
        for _ in 0..<3 where !ready.evaluate(with: log) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.526)).tap()
            let check = XCTNSPredicateExpectation(predicate: ready, object: log)
            if XCTWaiter.wait(for: [check], timeout: 6) == .completed { break }
        }
        XCTAssertTrue(ready.evaluate(with: log), log.label)
        XCUIDevice.shared.orientation = .landscapeLeft
        let rotated = NSPredicate(format: "label CONTAINS %@", "BVNVIEW requested=1180x820 window=1180x820")
        expectation(for: rotated, evaluatedWith: log)
        waitForExpectations(timeout: 40)
        print("BVN rotation result: \(log.label)")
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "SAI on rotated iPad Simulator"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCUIDevice.shared.orientation = .portrait
        expectation(for: NSPredicate(format: "label CONTAINS %@", "BVNVIEW requested=820x1180 window=820x1180"), evaluatedWith: log)
        waitForExpectations(timeout: 20)
    }
}
