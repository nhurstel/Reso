import AppKit
import SwiftUI
import XCTest
@testable import Reso

// MARK: - Contraste (charte : 7:1 pour du texte, 3:1 pour un cadre)

@MainActor
final class ContrastTests: XCTestCase {

    private static let appearances: [NSAppearance.Name] = [
        .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua
    ]

    private func resolve(_ color: Color, _ name: NSAppearance.Name) -> NSColor {
        var resolved = NSColor.clear
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
            resolved = NSColor(color).usingColorSpace(.sRGB) ?? .clear
        }
        return resolved
    }

    /// Couleur visible d'une encre translucide posée sur un fond.
    private func composite(_ top: NSColor, over bottom: NSColor) -> NSColor {
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a * top.alphaComponent + b * (1 - top.alphaComponent) }
        return NSColor(
            srgbRed: mix(top.redComponent, bottom.redComponent),
            green: mix(top.greenComponent, bottom.greenComponent),
            blue: mix(top.blueComponent, bottom.blueComponent), alpha: 1)
    }

    private func assertReadable(
        _ name: String, _ color: Color, on support: Color, atLeast target: CGFloat = 7,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for appearance in Self.appearances {
            let background = resolve(support, appearance)
            let ratio = Contrast.ratio(composite(resolve(color, appearance), over: background), background)
            XCTAssertGreaterThanOrEqual(ratio, target, "\(name), \(appearance.rawValue)", file: file, line: line)
        }
    }

    func testKnownRatios() {
        XCTAssertEqual(Contrast.ratio(.black, .white), 21, accuracy: 0.01)
        XCTAssertEqual(Contrast.ratio(NSColor(hex: "#FFFFFF"), NSColor(hex: "#FF9A76")), 2.07, accuracy: 0.01)
    }

    func testTextIsReadableOnPageAndCard() {
        for (name, support) in [("page", DashboardTheme.background), ("carte", DashboardTheme.surface)] {
            assertReadable("encre, \(name)", DashboardTheme.ink, on: support)
            assertReadable("texte secondaire, \(name)", DashboardTheme.secondary, on: support)
            assertReadable("critique, \(name)", DashboardTheme.critical, on: support)
        }
    }

    /// Exception de la charte : 4,5:1 sur le fond critique, dont le texte est toujours en gras.
    func testFilledSupportsAreReadable() {
        assertReadable("bandeau critique", Support.critical.ink, on: Support.critical.fill, atLeast: 4.5)
        assertReadable("connexion perdue", Support.lost.ink, on: Support.lost.fill)
    }

    func testFramesAndSymbolsAreVisible() {
        for (name, support) in [("page", Support.page), ("carte", .card), ("critique", .critical), ("perdue", .lost)] {
            assertReadable("cadre, \(name)", support.frame, on: support.fill, atLeast: 3)
        }
        assertReadable("symbole OK, page", DashboardTheme.ok, on: DashboardTheme.background, atLeast: 3)
        assertReadable("symbole OK, carte", DashboardTheme.ok, on: DashboardTheme.surface, atLeast: 3)
    }

    func testEveryProfileColorIsReadable() {
        for color in ProfileColor.allCases {
            assertReadable(color.rawValue, color.color, on: DashboardTheme.background)
            assertReadable("\(color.rawValue), sélection", color.color, on: DashboardTheme.surface)
        }
    }

    /// Le rouge, l'orange, le jaune et le vert sont réservés aux états.
    func testStateColorsAreNotOfferedForProfiles() {
        let reserved: [ProfileColor] = [.red, .orange, .yellow, .green]
        XCTAssertTrue(Set(ProfileColor.available).isDisjoint(with: reserved))
        for color in reserved {
            XCTAssertEqual(resolve(color.color, .aqua), resolve(DashboardTheme.ink, .aqua), color.rawValue)
        }
    }
}
