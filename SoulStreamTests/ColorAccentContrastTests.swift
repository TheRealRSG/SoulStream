import SwiftUI
import Testing
@testable import SoulStream

@MainActor
@Suite("Accent contrast helpers")
struct ColorAccentContrastTests {
    private func expectRGB(_ color: Color, _ expected: (Double, Double, Double)) throws {
        let rgb = try #require(color.rgbComponents)
        #expect(abs(rgb.red - expected.0) < 0.01)
        #expect(abs(rgb.green - expected.1) < 0.01)
        #expect(abs(rgb.blue - expected.2) < 0.01)
    }

    @Test func accentForegroundUsesLightVariantOnDarkArtwork() throws {
        try expectRGB(SoulStreamColors.accentForeground(on: .black), (0x2B / 255, 0xB8 / 255, 0xC4 / 255))
    }

    @Test func accentForegroundUsesDarkVariantOnLightArtwork() throws {
        try expectRGB(SoulStreamColors.accentForeground(on: .white), (0x07 / 255, 0x51 / 255, 0x5C / 255))
    }

    @Test func accentForegroundFallsBackToDarkVariantInMidtoneDeadZone() throws {
        let midtone = Color(red: 0.5, green: 0.5, blue: 0.5)
        try expectRGB(SoulStreamColors.accentForeground(on: midtone), (0x07 / 255, 0x51 / 255, 0x5C / 255))
    }

    @Test func prefersLightControlOnlyOnDarkCovers() {
        #expect(SoulStreamColors.prefersLightControl(on: .black))
        #expect(!SoulStreamColors.prefersLightControl(on: .white))
        #expect(!SoulStreamColors.prefersLightControl(on: Color(red: 0.5, green: 0.5, blue: 0.5)))
    }

    @Test func heroButtonUsesWhiteOnDarkCoverAndTealOnBrightCover() throws {
        let darkCover = SoulStreamColors.heroButtonVariant(on: .black)
        try expectRGB(darkCover.background, (1, 1, 1))
        try expectRGB(darkCover.foreground, (0, 0, 0))

        let brightCover = SoulStreamColors.heroButtonVariant(on: .white)
        try expectRGB(brightCover.background, (0x07 / 255, 0x51 / 255, 0x5C / 255))
        try expectRGB(brightCover.foreground, (1, 1, 1))
    }
}
