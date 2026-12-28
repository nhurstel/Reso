import AppKit
import SwiftUI
import XCTest
@testable import Reso

// MARK: - Contraste (WCAG AA : 4,5:1 pour du texte)

@MainActor
final class ContrastTests: XCTestCase {

    private func resolve(_ color: Color, dark: Bool) -> NSColor {
        var resolved = NSColor.clear
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            resolved = NSColor(color).usingColorSpace(.sRGB) ?? .clear
        }
        return resolved
    }

    private func assertReadable(
        _ name: String, _ color: Color, file: StaticString = #filePath, line: UInt = #line
    ) {
        for dark in [false, true] {
            for background in [DashboardTheme.background, DashboardTheme.surfaceBase] {
                let ratio = Contrast.ratio(resolve(color, dark: dark), resolve(background, dark: dark))
                XCTAssertGreaterThanOrEqual(
                    ratio, 4.5, "\(name), \(dark ? "sombre" : "clair")", file: file, line: line)
            }
        }
    }

    func testKnownRatios() {
        XCTAssertEqual(Contrast.ratio(.black, .white), 21, accuracy: 0.01)
        XCTAssertEqual(Contrast.ratio(NSColor(hex: "#FFFFFF"), NSColor(hex: "#FF9A76")), 2.07, accuracy: 0.01)
    }

    func testTextColorsAreReadable() {
        assertReadable("primaire", DashboardTheme.textPrimary)
        assertReadable("secondaire", DashboardTheme.textSecondary)
        assertReadable("tertiaire", DashboardTheme.textTertiary)
        assertReadable("accent", DashboardTheme.accentText)
        assertReadable("succès", DashboardTheme.success)
        assertReadable("avertissement", DashboardTheme.warning)
        assertReadable("erreur", DashboardTheme.destructive)
    }

    func testPrimaryButtonIsReadable() {
        for fill in [DashboardTheme.accent, DashboardTheme.accentHover] {
            for dark in [false, true] {
                XCTAssertGreaterThanOrEqual(
                    Contrast.ratio(resolve(DashboardTheme.onAccent, dark: dark), resolve(fill, dark: dark)), 4.5)
            }
        }
    }

    func testEveryProfileColorIsReadableAsText() {
        for color in ProfileColor.allCases {
            assertReadable(color.rawValue, DashboardTheme.readable(color.color))
        }
    }
}
