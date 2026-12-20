import XCTest
@testable import DuoBrowse

final class SettingsStoreTests: XCTestCase {
    /// Mỗi test một miền UserDefaults riêng, xóa khi kết thúc.
    private func makeDefaults() -> (UserDefaults, String) {
        let name = "DuoBrowseTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return (UserDefaults(suiteName: name)!, name)
    }

    func testProfileIDsAreDistinctAndStableAfterReinitializing() {
        let (defaults, _) = makeDefaults()
        let first = SettingsStore(defaults: defaults).profileIDs()
        XCTAssertNotEqual(first.a, first.b)
        XCTAssertEqual(first[.a], first.a)
        XCTAssertEqual(first[.b], first.b)

        let reloaded = SettingsStore(defaults: defaults).profileIDs()
        XCTAssertEqual(reloaded, first, "UUID phải được dùng lại sau khi khởi tạo lại")
    }

    func testDuplicateOrInvalidProfileIDIsRepairedOnce() {
        let (defaults, _) = makeDefaults()
        let shared = UUID().uuidString
        defaults.set(shared, forKey: SettingsStore.Key.profile(.a))
        defaults.set(shared, forKey: SettingsStore.Key.profile(.b))
        let repaired = SettingsStore(defaults: defaults).profileIDs()
        XCTAssertEqual(repaired.a.uuidString, shared)
        XCTAssertNotEqual(repaired.b, repaired.a)
        XCTAssertEqual(SettingsStore(defaults: defaults).profileIDs(), repaired)

        defaults.set("không-phải-uuid", forKey: SettingsStore.Key.profile(.a))
        let replaced = SettingsStore(defaults: defaults).profileIDs()
        XCTAssertNotEqual(replaced.a, replaced.b)
        XCTAssertEqual(SettingsStore(defaults: defaults).profileIDs(), replaced)
    }

    func testLayoutDefaultsRoundTripAndClamping() {
        let (defaults, _) = makeDefaults()
        let store = SettingsStore(defaults: defaults)
        XCTAssertEqual(store.loadLayout(), .initial)

        store.saveLayout(LayoutSettings(first: .b, firstFraction: 0.7))
        XCTAssertEqual(SettingsStore(defaults: defaults).loadLayout(), LayoutSettings(first: .b, firstFraction: 0.7))

        defaults.set(5.0, forKey: SettingsStore.Key.firstFraction)
        defaults.set("Z", forKey: SettingsStore.Key.firstSession)
        XCTAssertEqual(store.loadLayout(), LayoutSettings(first: .a, firstFraction: 0.75))

        SettingsStore.resetLayout(in: defaults)
        XCTAssertEqual(store.loadLayout(), .initial)
    }

    func testOnlyProfilesOrderAndRatioArePersisted() {
        let (defaults, name) = makeDefaults()
        let store = SettingsStore(defaults: defaults)
        _ = store.profileIDs()
        store.saveLayout(LayoutSettings(first: .b, firstFraction: 0.4))
        let keys = Set(defaults.persistentDomain(forName: name)?.keys.map { $0 } ?? [])
        XCTAssertEqual(keys, [
            SettingsStore.Key.profile(.a), SettingsStore.Key.profile(.b),
            SettingsStore.Key.firstSession, SettingsStore.Key.firstFraction,
        ])
    }

    func testEnvironmentSeparatesUITestingProfile() {
        let regular = AppEnvironment.make(arguments: ["DuoBrowse"], environment: [:])
        XCTAssertFalse(regular.isUITesting)
        XCTAssertFalse(regular.isHostedUnitTest)
        XCTAssertTrue(regular.addressClassifier.internalSchemes.isEmpty)

        let hosted = AppEnvironment.make(arguments: ["DuoBrowse"], environment: ["XCTestBundlePath": "/tmp/x.xctest"])
        XCTAssertTrue(hosted.isHostedUnitTest)

        let uiTesting = AppEnvironment.make(arguments: ["DuoBrowse", AppEnvironment.uiTestingArgument], environment: [:])
        XCTAssertTrue(uiTesting.isUITesting)
        XCTAssertFalse(uiTesting.defaults === UserDefaults.standard)
        XCTAssertEqual(uiTesting.addressClassifier.internalSchemes, [TestPages.scheme])
    }
}
