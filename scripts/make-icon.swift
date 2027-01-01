import AppKit
import CoreText

// Icône de Reso : trois cercles en lignes horizontales, séparés par un filet blanc le long de leurs contours.
// Un cercle seul donne un tiers d'encre, deux cercles deux tiers, trois cercles un aplat.
//
// Utilisation, depuis la racine du projet :
//   swift scripts/make-icon.swift Reso/Assets.xcassets docs/favicon.svg .github/images/banniere.svg

/// Une taille d'image, dessinée pour ses propres pixels : réduire la grande rendrait les lignes grises.
struct Drawing {
    let size: Int
    /// Épaisseur d'une ligne, en pixels entiers.
    let line: Int
    /// Hauteur du dessin, en lignes.
    let count: Int
    /// Décalage de la trame : le haut et le bas des cercles tombent ainsi dans un blanc, sans ligne coupée.
    let phase: Int
    /// Largeur du filet blanc, en pixels.
    let gap: Double
    /// Lignes par rang.
    var step = 3
    /// Lignes encrées par rang selon le nombre de cercles superposés, de zéro à trois.
    var inked = [0, 1, 2, 3]
    /// Longueur minimale d'une ligne, en épaisseurs. Plus courte, elle ressemblerait à une salissure.
    var shortest = 3

    struct Bar { let x, y, width, height: Int }

    var bars: [Bar] {
        let height = Double(count * line)
        // Proportions de l'icône d'origine : rayon 118, écarts 118 et 108.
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

    /// - Parameter isTemplate: fond transparent, macOS choisit alors la couleur (barre des menus).
    func png(isTemplate: Bool = false) -> Data? {
        let alpha: CGImageAlphaInfo = isTemplate ? .premultipliedLast : .noneSkipLast
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: alpha.rawValue) else { return nil }
        if !isTemplate {
            // #fafbfb et non #ffffff : avec un blanc neutre, actool enregistre l'image en niveaux de gris.
            context.setFillColor(CGColor(srgbRed: 250 / 255, green: 251 / 255, blue: 251 / 255, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }
        context.setFillColor(CGColor(srgbRed: 17 / 255, green: 19 / 255, blue: 22 / 255, alpha: 1))
        for bar in bars {
            context.fill(CGRect(
                x: bar.x, y: size - bar.y - bar.height, width: bar.width, height: bar.height))
        }
        guard let image = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    /// Tracé SVG, décalé de `x`.
    func path(x offset: Int = 0) -> String {
        bars.map { "M\($0.x + offset) \($0.y)h\($0.width)v\($0.height)h-\($0.width)z" }.joined()
    }

    /// Même tracé, sans fond. Il suit le thème du navigateur.
    func svg() -> String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(size) \(size)"><title>Reso</title>\
        <style>path{fill:#111316}@media (prefers-color-scheme:dark){path{fill:#fafbfb}}</style>\
        <path d="\(path())"/></svg>

        """
    }
}

/// 32 px : tout recouvrement devient un aplat. 16 px : aplats sans lignes, deux cercles superposés en blanc.
func medium(count: Int) -> Drawing {
    Drawing(size: 32, line: 1, count: count, phase: 0, gap: 1.2, step: 2, inked: [0, 1, 2, 2], shortest: 2)
}
func small(count: Int) -> Drawing {
    Drawing(size: 16, line: 1, count: count, phase: 0, gap: 0, step: 1, inked: [0, 1, 0, 1], shortest: 1)
}

/// Bannière du README : un Mac, trois réseaux. Chaque cercle est un réseau d'exemple, avec l'adresse du Mac.
/// Un seul fichier, sur fond d'encre : il convient au thème clair et au thème sombre de GitHub.
enum Banner {
    private static let width = 1280, height = 400
    private static let motif = Drawing(size: 400, line: 4, count: 80, phase: 1, gap: 8)
    private static let motifX = 660

    /// Texte converti en tracés : GitHub n'affiche pas les polices d'un SVG.
    private static func text(_ string: String, _ font: String, _ size: CGFloat, x: CGFloat, y: CGFloat,
                             alignsRight: Bool = false) -> String {
        guard let font = NSFont(name: font, size: size) else { fatalError("Police absente : \(font)") }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.font: font]))
        let origin = alignsRight ? x - CTLineGetTypographicBounds(line, nil, nil, nil) : x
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
                    String(format: "%.1f %.1f", origin + position.x + point.x, y - point.y)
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
        let bold = "HelveticaNeue-Bold", regular = "HelveticaNeue", mono = "Menlo-Regular"
        let texts = [
            text("Reso", bold, 120, x: 64, y: 208),
            text("Un Mac, plusieurs réseaux", regular, 30, x: 70, y: 264),
            text("Maison", bold, 24, x: 640, y: 92, alignsRight: true),
            text("192.168.1.42", mono, 20, x: 640, y: 122, alignsRight: true),
            text("Console", bold, 24, x: 1080, y: 92),
            text("10.0.0.20", mono, 20, x: 1080, y: 122),
            text("Lumière", bold, 24, x: 1080, y: 312),
            text("2.0.0.10", mono, 20, x: 1080, y: 342)
        ].joined()
        // Un trait relie chaque nom à son cercle.
        let links = "M652 102H706M1014 102H1068M942 322H1068"
        return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(width) \(height)"><title>Reso</title>\
        <rect width="\(width)" height="\(height)" rx="12" fill="#111316"/>\
        <path fill="#fafbfb" d="\(motif.path(x: motifX))\(texts)"/><path stroke="#fafbfb" stroke-width="2" d="\(links)"/></svg>

        """
    }
}

func write(_ data: Data?, to url: URL) throws {
    guard let data else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: url)
}

guard CommandLine.arguments.count == 4 else {
    print("Utilisation : swift scripts/make-icon.swift <catalogue .xcassets> <favicon.svg> <bannière.svg>")
    exit(1)
}
let catalog = URL(fileURLWithPath: CommandLine.arguments[1])

let appIcon = [
    small(count: 14),
    medium(count: 26),
    Drawing(size: 64, line: 1, count: 48, phase: 2, gap: 1.5),
    Drawing(size: 128, line: 2, count: 48, phase: 2, gap: 3),
    Drawing(size: 256, line: 3, count: 56, phase: 0, gap: 5),
    Drawing(size: 512, line: 5, count: 72, phase: 1, gap: 9),
    Drawing(size: 1024, line: 10, count: 72, phase: 1, gap: 18)
]
for drawing in appIcon {
    try write(drawing.png(), to: catalog.appendingPathComponent("AppIcon.appiconset/icone-\(drawing.size).png"))
}

let menuBar = catalog.appendingPathComponent("MenuBarIcon.imageset")
try write(small(count: 16).png(isTemplate: true), to: menuBar.appendingPathComponent("barre-menus-16.png"))
try write(medium(count: 32).png(isTemplate: true), to: menuBar.appendingPathComponent("barre-menus-32.png"))

try medium(count: 32).svg()
    .write(to: URL(fileURLWithPath: CommandLine.arguments[2]), atomically: true, encoding: .utf8)

try Banner.svg().write(to: URL(fileURLWithPath: CommandLine.arguments[3]), atomically: true, encoding: .utf8)
