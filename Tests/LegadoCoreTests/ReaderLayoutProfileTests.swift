import Foundation
import Testing

@testable import LegadoCore

@Suite("ReaderLayoutProfile")
struct ReaderLayoutProfileTests {

    @Test func presetsAreFiveDistinctProfiles() {
        #expect(ReaderLayoutProfile.presets.count == 5)
        #expect(Set(ReaderLayoutProfile.presets.map(\.id)).count == 5)
        #expect(Set(ReaderLayoutProfile.presets.map(\.name)).count == 5)
        for profile in ReaderLayoutProfile.presets {
            #expect(profile == profile.clamped(), "内置预设必须已处于合法范围")
        }
    }

    @Test func clampBoundsAndBlankName() {
        let extreme = ReaderLayoutProfile(
            id: "x", name: "   ", fontSize: 200, lineHeight: 0.1,
            pageMargin: -10, paragraphSpacing: 999, fontDesign: 99, themeIndex: -5
        ).clamped()
        #expect(extreme.name == "自定义")
        #expect(extreme.fontSize == 40)
        #expect(extreme.lineHeight == 1.2)
        #expect(extreme.pageMargin == 0)
        #expect(extreme.paragraphSpacing == 48)
        #expect(extreme.fontDesign == 4)
        #expect(extreme.themeIndex == 0)
    }

    @Test func libraryRoundTrips() {
        let library =
            ReaderLayoutProfile.presets + [
                ReaderLayoutProfile.current(
                    id: "custom-1", name: "夜读", fontSize: 19, lineHeight: 1.7,
                    pageMargin: 18, paragraphSpacing: 4, fontDesign: 3, themeIndex: 2)
            ]
        let decoded = ReaderLayoutProfile.decodeLibrary(ReaderLayoutProfile.encodeLibrary(library))
        #expect(decoded.count == library.count)
        #expect(decoded.last?.name == "夜读")
        #expect(decoded.last?.fontDesign == 3)
    }

    @Test func decodeFallsBackToPresets() {
        #expect(ReaderLayoutProfile.decodeLibrary("") == ReaderLayoutProfile.presets)
        #expect(ReaderLayoutProfile.decodeLibrary("[]") == ReaderLayoutProfile.presets)
        #expect(ReaderLayoutProfile.decodeLibrary("not json") == ReaderLayoutProfile.presets)
    }

    @Test func decodeDeduplicatesNamesAndIDs() {
        let first = ReaderLayoutProfile(
            id: "same", name: "同名", fontSize: 18, lineHeight: 1.6,
            pageMargin: 20, paragraphSpacing: 0, fontDesign: 0, themeIndex: 0)
        let second = ReaderLayoutProfile(
            id: "same", name: "同名", fontSize: 20, lineHeight: 1.8,
            pageMargin: 24, paragraphSpacing: 2, fontDesign: 1, themeIndex: 1)
        let third = ReaderLayoutProfile(
            id: "other", name: "同名", fontSize: 16, lineHeight: 1.4,
            pageMargin: 12, paragraphSpacing: 0, fontDesign: 0, themeIndex: 0)
        let decoded = ReaderLayoutProfile.decodeLibrary(
            ReaderLayoutProfile.encodeLibrary([first, second, third]))
        #expect(decoded.count == 2)
        #expect(Set(decoded.map(\.id)).count == 2)
        #expect(Set(decoded.map(\.name)).count == 2)
    }
}
