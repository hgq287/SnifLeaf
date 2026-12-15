//
//  SettingsPresentationTests.swift
//  SnifLeaf-macOSTests
//
//  The version text in the About section.
//

import XCTest

final class SettingsPresentationTests: XCTestCase {
    func testVersionAndBuild() {
        XCTAssertEqual(AppVersionText.make(infoDictionary: ["CFBundleShortVersionString": "1.2.0", "CFBundleVersion": "45"]), "1.2.0 (45)")
    }

    func testBuildSameAsVersionIsShownOnce() {
        XCTAssertEqual(AppVersionText.make(infoDictionary: ["CFBundleShortVersionString": "1.0", "CFBundleVersion": "1.0"]), "1.0")
    }

    func testOnlyOneValue() {
        XCTAssertEqual(AppVersionText.make(infoDictionary: ["CFBundleShortVersionString": "2.0"]), "2.0")
        XCTAssertEqual(AppVersionText.make(infoDictionary: ["CFBundleVersion": "7"]), "7")
    }

    func testMissingOrBlankValues() {
        XCTAssertEqual(AppVersionText.make(infoDictionary: nil), "Unknown")
        XCTAssertEqual(AppVersionText.make(infoDictionary: ["CFBundleShortVersionString": " ", "CFBundleVersion": ""]), "Unknown")
        XCTAssertEqual(AppVersionText.make(infoDictionary: ["CFBundleShortVersionString": 3]), "Unknown")
    }
}