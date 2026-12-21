import XCTest
@testable import Runner

final class RunnerTests: XCTestCase {
  func testTemporaryInterruptionsAndRetryLimit() {
    var retry = SyncRetry()
    let idle = ["autoSync": true, "syncing": false]
    XCTAssertEqual(retry.observe(1, nil), .wait)
    XCTAssertEqual(retry.observe(1, idle), .reconnect)
    XCTAssertEqual(retry.observe(1, ["syncing": true]), .active)
    XCTAssertEqual(retry.observe(1, idle), .wait)
    XCTAssertEqual(retry.observe(2, idle), .wait)
    XCTAssertEqual(retry.observe(2, ["synced": true]), .complete)
    XCTAssertEqual(retry.observe(1, ["autoSync": false]), .stopped)
    for _ in 1...7 { XCTAssertEqual(retry.observe(3, nil), .wait) }
    XCTAssertEqual(retry.observe(3, nil), .failed)
  }

  func testRescanKeepsSyncedWalletActive() {
    let status: [String: Any] = [
      "synced": true, "rescanning": true, "syncProgressUnits": 35000, "peers": 2,
    ]
    var retry = SyncRetry()
    XCTAssertEqual(retry.observe(1, status), .active)
    var display = SyncDisplay()
    display.add(status)
    XCTAssertEqual(display.completed, 35000)
    XCTAssertEqual(retry.observe(1, ["synced": true, "rescanning": false]), .complete)
  }

  func testLockScreenProgress() {
    var display = SyncDisplay()
    display.add(["peers": 2, "syncProgressUnits": 9250, "syncRemainingSeconds": 360])
    XCTAssertEqual(display.completed, 9250)
    XCTAssertEqual(display.subtitle, "9% completed, 6 min remaining.")
    display.add(["synced": true])
    XCTAssertEqual(display.completed, 54625)
    XCTAssertEqual(display.subtitle, "54% completed, 6 min remaining.")
  }

  func testParallelWalletETA() {
    var display = SyncDisplay()
    display.add(["peers": 1, "syncProgressUnits": 50000, "syncRemainingSeconds": 41])
    XCTAssertEqual(display.subtitle, "50% completed, less than 1 min remaining.")
    display.add(["peers": 1, "syncProgressUnits": 10000, "syncRemainingSeconds": 121])
    XCTAssertEqual(display.subtitle, "30% completed, 3 min remaining.")
    display.add(["peers": 1])
    XCTAssertTrue(display.subtitle.contains("estimating time"))
    display.add(["peers": 0])
    XCTAssertTrue(display.subtitle.contains("connecting to peers"))
  }

  func testReserveCompletionForSyncedWallet() {
    var display = SyncDisplay()
    display.add(["syncProgressUnits": 100000, "peers": 1])
    XCTAssertEqual(display.completed, 99999)
    var done = SyncDisplay()
    done.add(["synced": true])
    XCTAssertEqual(done.completed, SyncDisplay.total)
    XCTAssertEqual(done.subtitle, "100% completed.")
  }
}
