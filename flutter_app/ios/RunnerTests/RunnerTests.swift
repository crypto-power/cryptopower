import XCTest
@testable import Runner

final class RunnerTests: XCTestCase {
  func testMonitoringAloneDoesNotReportSubmissionFailure() {
    XCTAssertNil(SyncRequestState.idle.status)
    XCTAssertEqual(SyncRequestState.pending.status, "pending")
    XCTAssertEqual(SyncRequestState.submitted.status, "pending")
    XCTAssertEqual(SyncRequestState.failed.status, "failed")
  }

  func testBackgroundSyncDefaultsOnAndPersistsOptOut() throws {
    let name = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let pref = BackgroundSyncPreference(defaults: defaults)
    XCTAssertTrue(pref.enabled)
    pref.enabled = false
    XCTAssertFalse(BackgroundSyncPreference(defaults: defaults).enabled)
    pref.enabled = true
    XCTAssertTrue(BackgroundSyncPreference(defaults: defaults).enabled)
  }

  func testManualRescanAcknowledgements() {
    let start = #"{"id":"a","method":"startRescan","params":{"walletId":7}}"#
    let stop = #"{"id":"b","method":"cancelRescan","params":{"walletId":7}}"#
    XCTAssertEqual(SyncObservation.parse(start, #"{"version":1,"id":"a"}"#), .start(7))
    XCTAssertEqual(SyncObservation.parse(stop, #"{"version":1,"id":"b"}"#), .stop(7))
    XCTAssertNil(SyncObservation.parse(start, #"{"id":"a","error":"sync first"}"#))
    XCTAssertNil(SyncObservation.parse(stop, #"{"id":"b","error":"failed"}"#))
    XCTAssertNil(SyncObservation.parse(start, #"{"id":"b"}"#))
    XCTAssertNil(SyncObservation.parse(start, ""))
  }

  func testMonitoringDoesNotStartAnotherTask() {
    let poll = #"{"id":"p","method":"walletActivity","params":{"walletId":8}}"#
    let active = #"{"id":"p","result":{"autoSync":false,"synced":true,"rescanning":true}}"#
    XCTAssertEqual(SyncObservation.parse(poll, active), .monitor(8))
    XCTAssertNil(SyncObservation.parse(poll, #"{"id":"p","result":{"synced":true}}"#))
    let toggle = #"{"id":"p","method":"setWalletAutoSync","params":{"walletId":8}}"#
    let sync = #"{"id":"p","result":{"autoSync":true,"synced":false,"syncing":true}}"#
    XCTAssertEqual(SyncObservation.parse(toggle, sync), .start(8))
    XCTAssertEqual(SyncObservation.parse(poll, sync), .monitor(8))
    XCTAssertEqual(SyncObservation.parse(toggle, #"{"id":"p","result":{"autoSync":false}}"#), .stop(8))
  }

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
    for _ in 1...29 { XCTAssertEqual(retry.observe(3, nil), .wait) }
    XCTAssertEqual(retry.observe(3, nil), .failed)
  }

  func testRescanKeepsSyncedWalletActive() {
    let status: [String: Any] = [
      "synced": true, "autoSync": false, "rescanning": true, "syncProgressUnits": 35000, "peers": 2,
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

  func testOtherWalletAdvancesDuringDisconnectAndRecovery() {
    var batch = SyncBatch()
    batch.poll([1, 2]) { _, _ in ["syncing": true, "syncProgressUnits": 10000] }
    for step in 1...30 {
      batch.poll([1, 2]) { id, _ in
        id == 1 ? nil : ["syncing": true, "syncProgressUnits": 10000 + step * 1000]
      }
      XCTAssertEqual(batch.display.completed, 10000 + step * 500)
    }
    XCTAssertEqual(batch.exhausted, [1])
    batch.poll([1, 2]) { _, _ in ["synced": true] }
    XCTAssertTrue(batch.exhausted.isEmpty)
    XCTAssertEqual(batch.finished, [1, 2])
    XCTAssertEqual(batch.display.completed, SyncDisplay.total)
  }

  func testReconnectAndExplicitRestart() {
    var batch = SyncBatch()
    batch.poll([1]) { _, _ in ["autoSync": true] }
    batch.poll([1]) { _, method in
      method == "resumeSync" ? ["synced": true] : ["autoSync": true]
    }
    XCTAssertEqual(batch.finished, [1])
    batch.reset(1)
    batch.poll([1]) { _, _ in ["autoSync": false] }
    XCTAssertEqual(batch.exhausted, [1])
    XCTAssertTrue(batch.finished.isEmpty)
    batch.reset(1)
    batch.poll([1]) { _, _ in nil }
    XCTAssertTrue(batch.exhausted.isEmpty)
    XCTAssertEqual(batch.display.completed, 0)
  }

  func testExhaustionDoesNotCountAsCompletion() {
    var batch = SyncBatch()
    var attempts = 0
    for _ in 1...30 {
      batch.poll([1, 2]) { id, method in
        if method == "resumeSync" { attempts += 1 }
        return id == 1 ? ["autoSync": true] : ["synced": true]
      }
    }
    XCTAssertEqual(attempts, 4)
    XCTAssertEqual(batch.finished, [2])
    XCTAssertEqual(batch.exhausted, [1])
    XCTAssertEqual(batch.display.completed, 50000)
  }
}
