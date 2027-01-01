import AppKit
import CoreText
import SwiftUI

// Icon of Reso: three circles in horizontal lines, separated by a white outline.
// One circle gives a third of ink, two circles two thirds, three circles a solid fill.
//
// Usage, from the root of the project:
//   swift scripts/make-icon.swift Reso/Assets.xcassets docs/favicon.svg .github/images/banner.svg

/// An image size, drawn for its own pixels: scaling the large one down would turn the lines gray.
struct Drawing {
    let size: Int
    /// Thickness of a line, in whole pixels.
    let line: Int
    /// Height of the drawing, in lines.
    let count: Int
    /// Offset of the pattern: the top and bottom of the circles fall in a gap, without a cut line.
    let phase: Int
    /// Width of the white outline, in pixels.
    let gap: Double
    /// Lines per row.
    var step = 3
    /// Inked lines per row for each number of overlapping circles, from zero to three.
    var inked = [0, 1, 2, 3]
    /// Minimum length of a line, in thicknesses. Shorter, it would look like a speck of dirt.
    var shortest = 3

    struct Bar { let x, y, width, height: Int }

    var bars: [Bar] {
        let height = Double(count * line)
        // Proportions of the original icon: radius 118, gaps 118 and 108.
        let radius = height / 344 * 118
        let center = Double(size) / 2
        let top = (size - count * line) / 2
        let circles = [
            (x: center - radius / 2, y: Double(top) + radius),
            (x: center + radius / 2, y: Double(top) + radius),
            (x: center, y: Double(top) + radius * (1 + 108.0 / 118))
        ]
        var bars: [Bar] = []
        for index in 0..<count {
            let y = top + index * line
            var start: Int?
            for x in 0...size {
                let distances = circles.map { hypot(Double(x) + 0.5 - $0.x, Double(y) + Double(line) / 2 - $0.y) }
                let isInked = inked[distances.filter { $0 < radius }.count] > (index + phase) % step
                    && distances.allSatisfy { abs($0 - radius) > gap / 2 }
                if isInked {
                    start = start ?? x
                } else if let first = start {
                    if x - first >= shortest * line { bars.append(Bar(x: first, y: y, width: x - first, height: line)) }
                    start = nil
                }
            }
        }
        return bars
    }

    /// - Parameter isTemplate: transparent background, macOS then chooses the color (menu bar).
    func png(isTemplate: Bool = false) -> Data? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        if !isTemplate {
            // macOS 13 to 15 show the image as is: the rounded shape and its margins must be drawn.
            // Apple grid: 824 of 1,024 pixels, corners of 185.4. In whole pixels, for sharp edges.
            let side = (Double(size) * 824 / 1024 / 2).rounded(.up) * 2
            let margin = (Double(size) - side) / 2
            let shape = RoundedRectangle(cornerRadius: side * 185.4 / 824, style: .continuous)
                .path(in: CGRect(x: margin, y: margin, width: side, height: side))
            // #fafbfb and not #ffffff: with a neutral white, actool saves the image in grayscale.
            context.setFillColor(CGColor(srgbRed: 250 / 255, green: 251 / 255, blue: 251 / 255, alpha: 1))
            context.addPath(shape.cgPath)
            context.fillPath()
        }
        context.setFillColor(CGColor(srgbRed: 17 / 255, green: 19 / 255, blue: 22 / 255, alpha: 1))
        for bar in bars {
            context.fill(CGRect(
                x: bar.x, y: size - bar.y - bar.height, width: bar.width, height: bar.height))
        }
        guard let image = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    /// SVG path, shifted by `x`.
    func path(x offset: Int = 0) -> String {
        bars.map { "M\($0.x + offset) \($0.y)h\($0.width)v\($0.height)h-\($0.width)z" }.joined()
    }

    /// Same path, without a background. It follows the theme of the browser.
    func svg() -> String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(size) \(size)"><title>Reso</title>\
        <style>path{fill:#111316}@media (prefers-color-scheme:dark){path{fill:#fafbfb}}</style>\
        <path d="\(path())"/></svg>

        """
    }
}

/// 32 px: any overlap becomes a solid fill. 16 px: solid fills without lines, two overlapping circles in white.
func medium(count: Int) -> Drawing {
    Drawing(size: 32, line: 1, count: count, phase: 0, gap: 1.2, step: 2, inked: [0, 1, 2, 2], shortest: 2)
}
func small(count: Int) -> Drawing {
    Drawing(size: 16, line: 1, count: count, phase: 0, gap: 0, step: 1, inked: [0, 1, 0, 1], shortest: 1)
}

/// Banner of the README: name and tagline on the left, pattern of the icon on the right.
/// A single file, on an ink background: it suits both the light and dark themes of GitHub.
enum Banner {
    private static let width = 1280, height = 400
    private static let motif = Drawing(size: 400, line: 4, count: 80, phase: 1, gap: 8)
    private static let motifX = 856

    /// Text converted to outlines: GitHub does not display the fonts of an SVG.
    private static func text(_ string: String, _ font: String, _ size: CGFloat, x: CGFloat, y: CGFloat) -> String {
        guard let font = NSFont(name: font, size: size) else { fatalError("Missing font: \(font)") }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.font: font]))
        var path = ""
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                guard let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                func point(_ point: CGPoint) -> String {
                    String(format: "%.1f %.1f", x + position.x + point.x, y - point.y)
                }
                outline.applyWithBlock { element in
                    let points = element.pointee.points
                    switch element.pointee.type {
                    case .moveToPoint: path += "M" + point(points[0])
                    case .addLineToPoint: path += "L" + point(points[0])
                    case .addQuadCurveToPoint: path += "Q" + point(points[0]) + " " + point(points[1])
                    case .addCurveToPoint:
                        path += "C" + point(points[0]) + " " + point(points[1]) + " " + point(points[2])
                    case .closeSubpath: path += "Z"
                    @unknown default: break
                    }
                }
            }
        }
        return path
    }

    static func svg() -> String {
        let texts = text("Reso", "HelveticaNeue-Bold", 120, x: 64, y: 208)
            + text("One Mac, many networks", "HelveticaNeue", 30, x: 70, y: 264)
        return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(width) \(height)"><title>Reso</title>\
        <rect width="\(width)" height="\(height)" rx="12" fill="#111316"/>\
        <path fill="#fafbfb" d="\(motif.path(x: motifX))\(texts)"/></svg>

        """
    }
}

func write(_ data: Data?, to url: URL) throws {
    guard let data else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: url)
}

guard CommandLine.arguments.count == 4 else {
    print("Usage: swift scripts/make-icon.swift <.xcassets catalog> <favicon.svg> <banner.svg>")
    exit(1)
}
let catalog = URL(fileURLWithPath: CommandLine.arguments[1])

let appIcon = [
    small(count: 10),
    medium(count: 20),
    Drawing(size: 64, line: 1, count: 36, phase: 2, gap: 1.5),
    Drawing(size: 128, line: 2, count: 36, phase: 2, gap: 2.5),
    Drawing(size: 256, line: 3, count: 48, phase: 2, gap: 4),
    Drawing(size: 512, line: 4, count: 72, phase: 1, gap: 7),
    Drawing(size: 1024, line: 8, count: 72, phase: 1, gap: 14)
]
for drawing in appIcon {
    try write(drawing.png(), to: catalog.appendingPathComponent("AppIcon.appiconset/icon-\(drawing.size).png"))
}

let menuBar = catalog.appendingPathComponent("MenuBarIcon.imageset")
try write(small(count: 16).png(isTemplate: true), to: menuBar.appendingPathComponent("menu-bar-16.png"))
try write(medium(count: 32).png(isTemplate: true), to: menuBar.appendingPathComponent("menu-bar-32.png"))

try medium(count: 32).svg()
    .write(to: URL(fileURLWithPath: CommandLine.arguments[2]), atomically: true, encoding: .utf8)

try Banner.svg().write(to: URL(fileURLWithPath: CommandLine.arguments[3]), atomically: true, encoding: .utf8)
