import XCTest
@testable import OBDLevel

/// Pure model tests. They deliberately do not touch Bluetooth or the car: the
/// values that decide whether a height is plausible, whether a profile survives
/// a reinstall and whether an interrupted routine is noticed are all testable
/// without an adapter.
final class LevelCoreTests: XCTestCase {

    func testWheelDIDsUseLiveValuesAndNotStaticReferences() {
        XCTAssertEqual(LevelProfile.wheelDIDs, [0x2B8E, 0x2B8F, 0x2B90, 0x2B91])
        XCTAssertEqual(LevelProfile.legacyWheelDIDs, [0x258F, 0x2590, 0x2591, 0x2592])
        XCTAssertTrue(Set(LevelProfile.wheelDIDs)
            .isDisjoint(with: Set(LevelProfile.legacyWheelDIDs)),
                      "live heights and static wheel-house references must never overlap")
    }

    func testUnsignedHeightDecodingAppliesScale() {
        let channel = HeightChannel(name: "Vänster fram", did: 0x2B8E,
                                    length: 1, scale: 2.1, offset: 0,
                                    signed: false, unit: "mm")
        XCTAssertEqual(try XCTUnwrap(channel.decode([0x64])), 210.0, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(channel.decode([0x00])), 0.0, accuracy: 0.0001)
        XCTAssertNil(channel.decode([]), "a short answer must decode to nil, not zero")
    }

    func testSignedDeviationDecoding() {
        let channel = HeightChannel(name: "Avvikelse VF", did: 0x2B8A,
                                    length: 2, scale: 0.1, offset: 0,
                                    signed: true, unit: "mm")
        XCTAssertEqual(try XCTUnwrap(channel.decode([0xFF, 0xFF])), -0.1, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(channel.decode([0x00, 0x0A])), 1.0, accuracy: 0.0001)
    }

    func testProfileRoundTripKeepsCanPairChannelsAndBaseline() throws {
        var profile = LevelProfile.blank
        profile.name = "Audi A6"
        profile.normalHeightsMM = [380.0, 381.0, 379.0, 380.0]
        profile.heightSchema = 22

        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(LevelProfile.self, from: data)

        XCTAssertEqual(decoded.name, "Audi A6")
        XCTAssertEqual(decoded.txId, 0x755)
        XCTAssertEqual(decoded.rxId, 0x7BF)
        XCTAssertEqual(decoded.channels.count, profile.channels.count)
        XCTAssertEqual(decoded.channels.first?.did, 0x2B8E)
        XCTAssertEqual(decoded.normalHeightsMM ?? [], [380.0, 381.0, 379.0, 380.0])
    }

    func testNormalBaselineSummaryIsNilUntilSaved() {
        var profile = LevelProfile.blank
        XCTAssertNil(profile.normalHeightsMM)
        profile.normalHeightsMM = [380.0, 381.0, 379.0, 380.0]
        XCTAssertEqual(profile.normalHeightsMM?.count, 4)
    }

    func testRoutineJournalDetectsInterruptedMove() {
        RoutineJournal.end()
        XCTAssertNil(RoutineJournal.interruptedLabel())

        RoutineJournal.begin("Slam")
        XCTAssertEqual(RoutineJournal.interruptedLabel(), "Slam")

        RoutineJournal.end()
        XCTAssertNil(RoutineJournal.interruptedLabel(),
                     "a clean end must not look like an interrupted routine")
    }

    func testEveryKnownRoutineHasAStableRID() {
        XCTAssertFalse(LevelProfile.knownActions.contains { $0.rid == 0 })
        XCTAssertTrue(LevelProfile.knownActions.contains { $0.role == .levelOff && $0.rid == 0x03D4 })
        XCTAssertTrue(LevelProfile.knownActions.contains { $0.role == .levelOn && $0.rid == 0x03C8 })
        XCTAssertEqual(LevelProfile.optionRecord, [0x04, 0x00, 0x00])
    }
}
