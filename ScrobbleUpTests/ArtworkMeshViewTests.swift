import AppKit
import Testing

@testable import scrobble_up

struct ArtworkMeshViewTests {
	/// Left half red, right half blue: the grid keeps each color on its side.
	@Test func gridColorsKeepTheCoversLayout() throws {
		let image = NSImage(size: NSSize(width: 40, height: 40), flipped: false) { rect in
			NSColor.red.setFill()
			NSRect(x: 0, y: 0, width: 20, height: 40).fill()
			NSColor.blue.setFill()
			NSRect(x: 20, y: 0, width: 20, height: 40).fill()
			return true
		}
		let grid = ArtworkMeshView.gridColors(of: image)
		#expect(grid.count == 16)
		let left = try #require(grid.first?.usingColorSpace(.deviceRGB))
		let right = try #require(grid.last?.usingColorSpace(.deviceRGB))
		#expect(left.redComponent > 0.8 && left.blueComponent < 0.2)
		#expect(right.blueComponent > 0.8 && right.redComponent < 0.2)
	}

	@Test func edgePointsStayOnTheEdges() {
		let points = ArtworkMeshView.points(at: Date())
		#expect(points[0] == SIMD2(0, 0) && points[15] == SIMD2(1, 1))
		#expect(points[1].y == 0 && points[4].x == 0)
	}
}
