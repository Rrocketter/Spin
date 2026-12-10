import XCTest
@testable import Spin

private final class FakeSystem: DesktopSystem {
    var state: DesktopState
    var writes: [DesktopPlan] = []
    var finderRestarts = 0
    var windowManagerRestarts = 0
    init(_ state: DesktopState) { self.state = state }
    func read() -> DesktopState { state }
    func write(_ plan: DesktopPlan) {
        writes.append(plan)
        if let v = plan.createDesktop { state.createDesktop = v }
        if let v = plan.standardHideWidgets { state.standardHideWidgets = v }
        if let v = plan.stageManagerHideWidgets { state.stageManagerHideWidgets = v }
    }
    func restartFinder() { finderRestarts += 1 }
    func restartWindowManager() { windowManagerRestarts += 1 }
}

private final class MemoryOriginals: DesktopOriginalsStore {
    var saved: DesktopState?
}

final class CleanDesktopTests: XCTestCase {
    private let baseline = DesktopState(createDesktop: .absent, standardHideWidgets: .bool(false), stageManagerHideWidgets: .bool(false))

    private func make(_ state: DesktopState? = nil, saved: DesktopState? = nil) -> (CleanDesktopManager, FakeSystem, MemoryOriginals) {
        let system = FakeSystem(state ?? baseline)
        let store = MemoryOriginals()
        store.saved = saved
        return (CleanDesktopManager(system: system, originals: store), system, store)
    }

    func testShouldBeClean() {
        XCTAssertTrue(CleanDesktopLogic.shouldBeClean(mode: .wallpaper, enabled: true))
        XCTAssertFalse(CleanDesktopLogic.shouldBeClean(mode: .wallpaper, enabled: false))
        XCTAssertFalse(CleanDesktopLogic.shouldBeClean(mode: .window, enabled: true))
        XCTAssertFalse(CleanDesktopLogic.shouldBeClean(mode: .floating, enabled: true))
    }

    func testEncodeDecodeRoundTrip() {
        XCTAssertEqual(DesktopState(encoded: baseline.encoded), baseline)
        XCTAssertEqual(DesktopState(encoded: DesktopState.clean.encoded), .clean)
        XCTAssertNil(DesktopState(encoded: "garbage"))
        XCTAssertNil(DesktopState(encoded: "absent|true"))
        XCTAssertNil(DesktopState(encoded: "absent|true|maybe"))
    }

    func testUserDefaultsStore() {
        let d = UserDefaults(suiteName: "CleanDesktopTests.\(UUID().uuidString)")!
        let store = UserDefaultsDesktopOriginals(defaults: d)
        XCTAssertNil(store.saved)
        store.saved = baseline
        XCTAssertEqual(UserDefaultsDesktopOriginals(defaults: d).saved, baseline)
        store.saved = nil
        XCTAssertNil(store.saved)
    }

    func testDiffOnlyChangedKeys() {
        let plan = DesktopPlan.diff(from: baseline, to: .clean)
        XCTAssertEqual(plan.createDesktop, .bool(false))
        XCTAssertEqual(plan.standardHideWidgets, .bool(true))
        XCTAssertTrue(plan.restartsFinder)
        XCTAssertTrue(plan.restartsWindowManager)

        let same = DesktopPlan.diff(from: .clean, to: .clean)
        XCTAssertTrue(same.isEmpty)

        var widgetsOnly = DesktopState.clean
        widgetsOnly.createDesktop = .bool(false)
        var current = widgetsOnly
        current.standardHideWidgets = .bool(false)
        let p = DesktopPlan.diff(from: current, to: .clean)
        XCTAssertFalse(p.restartsFinder)
        XCTAssertTrue(p.restartsWindowManager)
        XCTAssertNil(p.stageManagerHideWidgets)
    }

    func testAbsentDiffersFromFalse() {
        let plan = DesktopPlan.diff(from: DesktopState(createDesktop: .bool(false), standardHideWidgets: .absent, stageManagerHideWidgets: .absent),
                                    to: baseline)
        XCTAssertEqual(plan.createDesktop, .absent)
        XCTAssertEqual(plan.standardHideWidgets, .bool(false))
    }

    func testCleanSavesOriginalsAndRestoresExactly() {
        let (m, system, store) = make()
        m.reconcile(clean: true)
        XCTAssertEqual(store.saved, baseline)
        XCTAssertEqual(system.state, .clean)
        XCTAssertEqual(system.finderRestarts, 1)
        XCTAssertEqual(system.windowManagerRestarts, 1)

        m.reconcile(clean: false)
        XCTAssertEqual(system.state, baseline)
        XCTAssertEqual(system.state.createDesktop, .absent)
        XCTAssertNil(store.saved)
        XCTAssertEqual(system.finderRestarts, 2)
        XCTAssertEqual(system.windowManagerRestarts, 2)
    }

    func testNoOverwriteOfOriginalsWhileClean() {
        let (m, system, store) = make()
        m.reconcile(clean: true)
        m.reconcile(clean: true)
        XCTAssertEqual(store.saved, baseline)
        XCTAssertEqual(system.writes.count, 1)
        XCTAssertEqual(system.finderRestarts, 1)
        XCTAssertEqual(system.windowManagerRestarts, 1)
    }

    func testCrashRecoveryKeepsSavedRecordNotCurrentClean() {
        // Crash left the clean state on disk and the record behind.
        let (m, system, store) = make(.clean, saved: baseline)
        m.reconcile(clean: true)
        XCTAssertEqual(store.saved, baseline)
        XCTAssertTrue(system.writes.isEmpty)
        m.reconcile(clean: false)
        XCTAssertEqual(system.state, baseline)
        XCTAssertNil(store.saved)
    }

    func testRestoreWithoutRecordDoesNothing() {
        let (m, system, _) = make(.clean)
        m.reconcile(clean: false)
        XCTAssertEqual(system.state, .clean)
        XCTAssertTrue(system.writes.isEmpty)
    }

    func testNoRestartWhenNothingChanges() {
        let (m, system, store) = make(.clean)
        m.reconcile(clean: true)
        XCTAssertEqual(store.saved, .clean)
        XCTAssertEqual(system.finderRestarts, 0)
        XCTAssertEqual(system.windowManagerRestarts, 0)
    }

    func testOnlyFinderRestartsWhenOnlyIconsDiffer() {
        let state = DesktopState(createDesktop: .absent, standardHideWidgets: .bool(true), stageManagerHideWidgets: .bool(true))
        let (m, system, _) = make(state)
        m.reconcile(clean: true)
        XCTAssertEqual(system.finderRestarts, 1)
        XCTAssertEqual(system.windowManagerRestarts, 0)
    }

    func testCleanDesktopSettingDefaultsOn() {
        let d = UserDefaults(suiteName: "CleanDesktopSetting.\(UUID().uuidString)")!
        let s = AppSettings(defaults: d)
        XCTAssertTrue(s.cleanDesktop)
        s.cleanDesktop = false
        XCTAssertFalse(AppSettings(defaults: d).cleanDesktop)
    }
}
