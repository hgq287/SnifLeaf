//
//  LogColumnLayoutTests.swift
//  SnifLeaf-macOSTests
//
//  Tests for the Live Logs column layout rules. LogColumnLayout.swift is compiled
//  into this target directly, so these tests do not need to start the app.
//

import XCTest

final class LogColumnLayoutTests: XCTestCase {

    // A small catalog shaped like the real one: one flexible required column in the middle.
    private let specs: [ColumnSpec] = [
        ColumnSpec(id: "time", defaultWidth: 86, minWidth: 78, maxWidth: 180, isRequired: false),
        ColumnSpec(id: "method", defaultWidth: 52, minWidth: 46, maxWidth: 110, isRequired: false),
        ColumnSpec(id: "path", defaultWidth: nil, minWidth: 150, maxWidth: .infinity, isRequired: true),
        ColumnSpec(id: "latency", defaultWidth: 90, minWidth: 74, maxWidth: 200, isRequired: false),
    ]

    private var defaults: LogColumnLayout { .defaults(for: specs) }

    // MARK: - Defaults

    func testDefaultsFollowCatalogOrderWithNothingHidden() {
        XCTAssertEqual(defaults.version, LogColumnLayout.currentVersion)
        XCTAssertEqual(defaults.order, ["time", "method", "path", "latency"])
        XCTAssertEqual(defaults.visibleIDs, ["time", "method", "path", "latency"])
        XCTAssertTrue(defaults.widths.isEmpty)
    }

    func testDefaultWidthsAndFlexibleColumn() {
        XCTAssertEqual(defaults.width(of: "time", in: specs), 86)
        XCTAssertNil(defaults.width(of: "path", in: specs))
        XCTAssertNil(defaults.width(of: "unknown", in: specs))
    }

    // MARK: - Resize

    func testResizeIsClampedToMinimumAndMaximum() {
        var layout = defaults
        layout.setWidth(10, for: "time", in: specs)
        XCTAssertEqual(layout.width(of: "time", in: specs), 78)
        layout.setWidth(5000, for: "time", in: specs)
        XCTAssertEqual(layout.width(of: "time", in: specs), 180)
        layout.setWidth(120.4, for: "time", in: specs)
        XCTAssertEqual(layout.width(of: "time", in: specs), 120)
    }

    func testResizeIgnoresFlexibleUnknownAndBadValues() {
        var layout = defaults
        layout.setWidth(300, for: "path", in: specs)
        layout.setWidth(300, for: "unknown", in: specs)
        layout.setWidth(.nan, for: "time", in: specs)
        layout.setWidth(.infinity, for: "time", in: specs)
        XCTAssertEqual(layout, defaults)
    }

    func testResizeBackToDefaultStoresNothing() {
        var layout = defaults
        layout.setWidth(120, for: "time", in: specs)
        layout.setWidth(86, for: "time", in: specs)
        XCTAssertEqual(layout, defaults)
    }

    func testResetWidth() {
        var layout = defaults
        layout.setWidth(120, for: "time", in: specs)
        layout.resetWidth(of: "time")
        XCTAssertEqual(layout.width(of: "time", in: specs), 86)
    }

    // MARK: - Reorder

    func testMoveBeforeAndAfter() {
        var layout = defaults
        layout.move("latency", nextTo: "time", after: false)
        XCTAssertEqual(layout.order, ["latency", "time", "method", "path"])
        layout.move("latency", nextTo: "path", after: true)
        XCTAssertEqual(layout.order, ["time", "method", "path", "latency"])
        layout.move("time", nextTo: "method", after: true)
        XCTAssertEqual(layout.order, ["method", "time", "path", "latency"])
    }

    func testMoveOntoItselfOrUnknownDoesNothing() {
        var layout = defaults
        layout.move("time", nextTo: "time", after: true)
        layout.move("time", nextTo: "unknown", after: true)
        layout.move("unknown", nextTo: "time", after: false)
        XCTAssertEqual(layout, defaults)
    }

    func testMoveOnePlaceSkipsHiddenColumnsAndStopsAtTheEnds() {
        var layout = defaults
        layout.setHidden(true, for: "method", in: specs)
        layout.moveOnePlace("time", step: 1)
        XCTAssertEqual(layout.visibleIDs, ["path", "time", "latency"])
        layout.moveOnePlace("latency", step: 1)
        XCTAssertEqual(layout.visibleIDs, ["path", "time", "latency"])
        layout.moveOnePlace("path", step: -1)
        XCTAssertEqual(layout.visibleIDs, ["path", "time", "latency"])
        XCTAssertTrue(layout.isHidden("method"))
    }

    // MARK: - Visibility

    func testHideAndShow() {
        var layout = defaults
        XCTAssertTrue(layout.setHidden(true, for: "latency", in: specs))
        XCTAssertEqual(layout.visibleIDs, ["time", "method", "path"])
        XCTAssertTrue(layout.setHidden(false, for: "latency", in: specs))
        XCTAssertEqual(layout.visibleIDs, ["time", "method", "path", "latency"])
    }

    func testRequiredColumnCannotBeHidden() {
        var layout = defaults
        XCTAssertFalse(layout.canHide("path", in: specs))
        XCTAssertFalse(layout.setHidden(true, for: "path", in: specs))
        XCTAssertEqual(layout, defaults)
    }

    func testLastShownColumnCannotBeHidden() {
        let noRequired = specs.map {
            ColumnSpec(id: $0.id, defaultWidth: $0.defaultWidth, minWidth: $0.minWidth, maxWidth: $0.maxWidth, isRequired: false)
        }
        var layout = LogColumnLayout.defaults(for: noRequired)
        XCTAssertTrue(layout.setHidden(true, for: "time", in: noRequired))
        XCTAssertTrue(layout.setHidden(true, for: "method", in: noRequired))
        XCTAssertTrue(layout.setHidden(true, for: "path", in: noRequired))
        XCTAssertFalse(layout.canHide("latency", in: noRequired))
        XCTAssertFalse(layout.setHidden(true, for: "latency", in: noRequired))
        XCTAssertEqual(layout.visibleIDs, ["latency"])
    }

    func testHidingTwiceOrShowingAShownColumnIsRejected() {
        var layout = defaults
        XCTAssertTrue(layout.setHidden(true, for: "time", in: specs))
        XCTAssertFalse(layout.setHidden(true, for: "time", in: specs))
        XCTAssertFalse(layout.setHidden(false, for: "method", in: specs))
        XCTAssertEqual(layout.hidden, ["time"])
    }

    // MARK: - Reset

    func testResetAfterManyChangesGivesDefaults() {
        var layout = defaults
        layout.setWidth(150, for: "time", in: specs)
        layout.move("latency", nextTo: "time", after: false)
        layout.setHidden(true, for: "method", in: specs)
        XCTAssertNotEqual(layout, defaults)
        layout = .defaults(for: specs)
        XCTAssertEqual(layout, defaults)
    }

    // MARK: - Repair and storage

    func testRoundTripThroughStorage() {
        var layout = defaults
        layout.setWidth(150, for: "time", in: specs)
        layout.move("latency", nextTo: "time", after: false)
        layout.setHidden(true, for: "method", in: specs)
        let decoded = LogColumnLayout.decode(layout.encoded(), for: specs)
        XCTAssertEqual(decoded, layout)
    }

    func testMissingOrBrokenDataGivesDefaults() {
        XCTAssertEqual(LogColumnLayout.decode(nil, for: specs), defaults)
        XCTAssertEqual(LogColumnLayout.decode(Data("not json".utf8), for: specs), defaults)
        XCTAssertEqual(LogColumnLayout.decode(Data("{\"order\":[\"time\"]}".utf8), for: specs), defaults)
        XCTAssertEqual(LogColumnLayout.decode(Data([0xDE, 0xAD, 0xBE, 0xEF]), for: specs), defaults)
    }

    func testOtherVersionGivesDefaults() {
        var future = defaults
        future.version = LogColumnLayout.currentVersion + 1
        future.hidden = ["time"]
        XCTAssertEqual(LogColumnLayout.decode(future.encoded(), for: specs), defaults)
    }

    func testUnknownIdsAreDroppedAndMissingIdsAreAddedNearTheirDefaultPlace() {
        let stored = LogColumnLayout(
            version: LogColumnLayout.currentVersion,
            order: ["latency", "gone", "time", "path", "time"],
            widths: ["gone": 100, "time": 100],
            hidden: ["gone", "latency"]
        )
        let repaired = LogColumnLayout.decode(stored.encoded(), for: specs)
        // "method" was missing. By default it comes after "time", so it is put there.
        XCTAssertEqual(repaired.order, ["latency", "time", "method", "path"])
        XCTAssertEqual(repaired.widths, ["time": 100])
        XCTAssertEqual(repaired.hidden, ["latency"])
    }

    func testRepairClampsWidthsShowsRequiredColumnsAndKeepsOneShown() {
        let stored = LogColumnLayout(
            version: LogColumnLayout.currentVersion,
            order: ["time", "method", "path", "latency"],
            widths: ["time": 9999, "method": -5, "path": 400, "latency": 90],
            hidden: ["path", "time"]
        )
        let repaired = stored.normalized(for: specs)
        XCTAssertEqual(repaired.widths, ["time": 180, "method": 46])
        XCTAssertEqual(repaired.hidden, ["time"])

        let noRequired = specs.map {
            ColumnSpec(id: $0.id, defaultWidth: $0.defaultWidth, minWidth: $0.minWidth, maxWidth: $0.maxWidth, isRequired: false)
        }
        let allHidden = LogColumnLayout(
            version: LogColumnLayout.currentVersion,
            order: ["time", "method", "path", "latency"],
            widths: [:],
            hidden: ["time", "method", "path", "latency"]
        )
        XCTAssertEqual(allHidden.normalized(for: noRequired).visibleIDs, ["time"])
    }

    func testNewColumnFirstInCatalogIsAddedAtTheStart() {
        let stored = LogColumnLayout(version: LogColumnLayout.currentVersion, order: ["path", "method", "latency"], widths: [:], hidden: [])
        XCTAssertEqual(stored.normalized(for: specs).order, ["time", "path", "method", "latency"])
    }
}
