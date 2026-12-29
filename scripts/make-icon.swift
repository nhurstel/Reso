import AppKit

// Icône de Reso : trois cercles en lignes horizontales, séparés par un filet blanc le long de leurs contours.
// Un cercle seul donne un tiers d'encre, deux cercles deux tiers, trois cercles un aplat.
//
// Utilisation, depuis la racine du projet :
//   swift scripts/make-icon.swift Reso/Assets.xcassets docs/favicon.svg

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

    /// Même tracé, sans fond, clair sur un navigateur sombre.
    func svg() -> String {
        let path = bars.map { "M\($0.x) \($0.y)h\($0.width)v\($0.height)h-\($0.width)z" }
        return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(size) \(size)"><title>Reso</title>\
        <style>path{fill:#111316}@media (prefers-color-scheme:dark){path{fill:#fafbfb}}</style>\
        <path d="\(path.joined())"/></svg>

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

func write(_ data: Data?, to url: URL) throws {
    guard let data else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: url)
}

guard CommandLine.arguments.count == 3 else {
    print("Utilisation : swift scripts/make-icon.swift <catalogue .xcassets> <favicon.svg>")
    exit(1)
}
let catalog = URL(fileURLWithPath: CommandLine.arguments[1])

let appIcon: [(names: [String], drawing: Drawing)] = [
    (["16 px"], small(count: 14)),
    (["32 px", "32 px 1"], medium(count: 26)),
    (["Artboard 2"], Drawing(size: 64, line: 1, count: 48, phase: 2, gap: 1.5)),
    (["128 px"], Drawing(size: 128, line: 2, count: 48, phase: 2, gap: 3)),
    (["256 px", "256 px 1"], Drawing(size: 256, line: 3, count: 56, phase: 0, gap: 5)),
    (["512 px", "512 px 1"], Drawing(size: 512, line: 5, count: 72, phase: 1, gap: 9)),
    (["AppIcon-1024"], Drawing(size: 1024, line: 10, count: 72, phase: 1, gap: 18))
]
for (names, drawing) in appIcon {
    for name in names {
        try write(drawing.png(), to: catalog.appendingPathComponent("AppIcon.appiconset/\(name).png"))
    }
}

let menuBar = catalog.appendingPathComponent("MenuBarIcon.imageset")
try write(small(count: 16).png(isTemplate: true), to: menuBar.appendingPathComponent("16 px.png"))
try write(medium(count: 32).png(isTemplate: true), to: menuBar.appendingPathComponent("32 px.png"))

try medium(count: 32).svg()
    .write(to: URL(fileURLWithPath: CommandLine.arguments[2]), atomically: true, encoding: .utf8)
