import Flutter
import UIKit
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {

  func testExample() {
    // If you add code to the Runner application, consider adding tests here.
    // See https://developer.apple.com/documentation/xctest for more information about using XCTest.
  }

  func testOldDownloadExpiryCannotTakeReplacementTask() {
    let old = UIBackgroundTaskIdentifier(rawValue: 1)
    let replacement = UIBackgroundTaskIdentifier(rawValue: 2)
    var slot = DownloadTaskSlot(id: old, generation: 1)

    // 旧任务到期后，Dart 回到前台结束它，接着又进入后台。
    XCTAssertEqual(slot.take(old, generation: 1), old)
    slot = DownloadTaskSlot(id: replacement, generation: 2)

    // 旧的 Dart 回复和延迟兜底都不能结束新任务。
    XCTAssertNil(slot.identifier(for: 1))
    XCTAssertNil(slot.take(old, generation: 1))
    XCTAssertNil(slot.take(old, generation: 1))
    XCTAssertNil(slot.take(replacement, generation: 1))
    XCTAssertEqual(slot.take(replacement, generation: 2), replacement)
    XCTAssertNil(slot.take(replacement, generation: 2))
  }

}
