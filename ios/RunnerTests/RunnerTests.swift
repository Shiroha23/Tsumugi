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

  func testUprightNeedsHalfSecondNearVertical() {
    var detector = UprightDetector()
    // 横着、平放都不算。
    XCTAssertFalse(detector.update(x: -1, y: 0, z: 0, time: 0))
    XCTAssertFalse(detector.update(x: -1, y: 0, z: 0, time: 1))
    XCTAssertFalse(detector.update(x: 0, y: -0.2, z: -0.98, time: 2))
    XCTAssertFalse(detector.update(x: 0, y: -0.2, z: -0.98, time: 3))
    // 竖起来不到 0.5 s 又转走，重新计时。
    XCTAssertFalse(detector.update(x: 0, y: -1, z: 0, time: 4))
    XCTAssertFalse(detector.update(x: 1, y: 0, z: 0, time: 4.4))
    XCTAssertFalse(detector.update(x: 0, y: -1, z: 0, time: 4.5))
    // 向后仰着拿也算竖着。
    XCTAssertFalse(detector.update(x: 0.1, y: -0.7, z: -0.7, time: 4.9))
    XCTAssertTrue(detector.update(x: 0.1, y: -0.7, z: -0.7, time: 5.1))
    // 倒着不算。
    detector = UprightDetector()
    XCTAssertFalse(detector.update(x: 0, y: 1, z: 0, time: 6))
    XCTAssertFalse(detector.update(x: 0, y: 1, z: 0, time: 7))
  }

  func testBrightnessIsRestoredUnlessChangedElsewhere() {
    var brightness = BrightnessOverride()
    XCTAssertNil(brightness.restoreValue(current: 0.5))
    brightness.apply(0.3, current: 0.5)
    brightness.apply(0.2, current: 0.3)
    XCTAssertEqual(brightness.restoreValue(current: 0.2), 0.5)
    // 期间在控制中心改过：不覆盖；之后再滑动，以改过的值为原值。
    XCTAssertNil(brightness.restoreValue(current: 0.8))
    brightness.apply(0.7, current: 0.8)
    XCTAssertEqual(brightness.restoreValue(current: 0.7), 0.8)
  }

}
