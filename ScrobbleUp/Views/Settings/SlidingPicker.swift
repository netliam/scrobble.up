//
//  SlidingPicker.swift
//  scrobble.up
//
//  A segmented picker whose selected pill slides to the new segment; the system one jumps.
//

import SwiftUI

struct SlidingPicker<Value: Hashable>: View {
	@Binding var selection: Value
	let options: [(label: Text, value: Value)]
	/// Segments share the row's whole width instead of fitting their labels.
	var fillsWidth = false

	/// Each segment's frame, so one pill can move between them.
	@State private var frames: [Int: CGRect] = [:]
	@Environment(\.isEnabled) private var isEnabled

	private static var space: String { "SlidingPicker" }

	private var selectedIndex: Int? { options.firstIndex { $0.value == selection } }

	var body: some View {
		// One container, so the pill's glass blends with the track's instead of sampling it.
		if #available(macOS 26, *) {
			GlassEffectContainer { picker }
		} else {
			picker
		}
	}

	private var picker: some View {
		HStack(spacing: 0) {
			ForEach(options.indices, id: \.self) { index in
				segment(index)
			}
		}
		.coordinateSpace(.named(Self.space))
		.background(alignment: .topLeading) {
			if let index = selectedIndex, let frame = frames[index] {
				pill
					.frame(width: frame.width, height: frame.height)
					.offset(x: frame.minX, y: frame.minY)
			}
		}
		// Tied to the value rather than the update that changed it: a setting saved through
		// `@AppStorage` redraws without the tap's animation.
		.animation(.snappy(duration: 0.3), value: selectedIndex)
		.padding(3)
		.background { track }
		.opacity(isEnabled ? 1 : 0.5)
	}

	@ViewBuilder private var pill: some View {
		if #available(macOS 26, *) {
			Color.clear.glassEffect(.regular.tint(.accentColor).interactive(), in: Capsule())
		} else {
			Capsule().fill(Color.accentColor)
		}
	}

	@ViewBuilder private var track: some View {
		if #available(macOS 26, *) {
			Color.clear.glassEffect(.regular, in: Capsule())
		} else {
			Capsule().fill(.quaternary)
		}
	}

	private func segment(_ index: Int) -> some View {
		let option = options[index]
		let isSelected = index == selectedIndex
		return Button {
			selection = option.value
		} label: {
			option.label
				.padding(.horizontal, 14)
				.padding(.vertical, 5)
				.frame(maxWidth: fillsWidth ? .infinity : nil)
				.foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
				.animation(.snappy(duration: 0.3), value: isSelected)
				.contentShape(Capsule())
		}
		.buttonStyle(.plain)
		.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(Self.space)) }) {
			frames[index] = $0
		}
		.accessibilityAddTraits(isSelected ? .isSelected : [])
	}
}

#Preview {
	@Previewable @State var value = true
	SlidingPicker(
		selection: $value, options: [(Text("Scrolling"), true), (Text("Static (truncated)"), false)],
		fillsWidth: true
	)
	.padding()
}
