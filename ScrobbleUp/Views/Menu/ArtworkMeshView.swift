//
//  ArtworkMeshView.swift
//  scrobble.up
//
//  A slowly moving gradient made from a cover's colors, kept where they sit on the cover.
//  Takes the image the app already has, so it shows with the cover and needs no lookup.
//

import AppKit
import SwiftUI

struct ArtworkMeshView: View {
	let image: NSImage
	@State private var colors: [Color] = []

	var body: some View {
		TimelineView(.animation) { timeline in
			if colors.count == Self.size * Self.size {
				MeshGradient(
					width: Self.size, height: Self.size, points: Self.points(at: timeline.date),
					colors: colors, smoothsColors: true)
			}
		}
		.task(id: ObjectIdentifier(image)) {
			let grid = Self.gridColors(of: image).map(Color.init(nsColor:))
			withAnimation(.easeInOut(duration: 0.6)) { colors = grid }
		}
	}

	static let size = 4

	/// The cover shrunk to a 4×4 grid, row by row from the top left: each color is the average
	/// of its part of the cover.
	static func gridColors(of image: NSImage) -> [NSColor] {
		guard
			let bitmap = NSBitmapImageRep(
				bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
				samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
				bytesPerRow: 0, bitsPerPixel: 0)
		else { return [] }
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
		NSGraphicsContext.current?.imageInterpolation = .high
		image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
		NSGraphicsContext.restoreGraphicsState()
		return (0..<size * size).compactMap { bitmap.colorAt(x: $0 % size, y: $0 / size) }
	}

	/// Inner points drift; edge points slide along their edge, so the gradient always fills.
	static func points(at date: Date) -> [SIMD2<Float>] {
		let t = Float(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)) / 3
		let last = size - 1
		return (0..<size * size).map { i in
			let col = i % size, row = i / size, k = Float(i)
			var x = Float(col) / Float(last), y = Float(row) / Float(last)
			if col != 0 && col != last { x += 0.1 * sin(t * (0.6 + k * 0.05) + k) }
			if row != 0 && row != last { y += 0.1 * cos(t * (0.7 + k * 0.04) + k) }
			return SIMD2(x, y)
		}
	}
}
