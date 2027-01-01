import AppKit
import XCTest

final class AppIconTests: XCTestCase {

    /// macOS 13 to 15 show the icon as is. macOS 26 rounds it, which hides a square icon.
    func testTheIconHasTransparentCorners() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "AppIcon", withExtension: "icns"))
        let images = try XCTUnwrap(NSBitmapImageRep.imageReps(with: Data(contentsOf: url)) as? [NSBitmapImageRep])
        XCTAssertFalse(images.isEmpty)
        for image in images {
            let last = image.pixelsWide - 1
            for (x, y) in [(0, 0), (last, 0), (0, last), (last, last)] {
                XCTAssertEqual(image.colorAt(x: x, y: y)?.alphaComponent, 0, "\(image.pixelsWide) px")
            }
            XCTAssertEqual(image.colorAt(x: last / 2, y: last / 2)?.alphaComponent, 1, "\(image.pixelsWide) px")
        }
    }
}
