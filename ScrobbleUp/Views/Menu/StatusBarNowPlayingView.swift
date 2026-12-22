//
//  StatusBarNowPlayingView.swift
//  scrobble.up
//
//  The playing track in the menu bar. Settings shows the same view as its preview.
//

import SwiftUI

enum StatusBarPart: String, CaseIterable {
	case artwork, text, previous, playPause, next, love

	/// The saved order, with unknown parts dropped and missing ones added at the end.
	static func parse(_ order: String) -> [StatusBarPart] {
		let saved = order.split(separator: ",").compactMap { StatusBarPart(rawValue: String($0)) }
		return saved + allCases.filter { !saved.contains($0) }
	}

	/// The order with `dragged` moved to where `target` is.
	static func move(_ dragged: StatusBarPart, to target: StatusBarPart, in order: String) -> String {
		var parts = parse(order)
		guard let from = parts.firstIndex(of: dragged), let to = parts.firstIndex(of: target)
		else { return order }
		parts.insert(parts.remove(at: from), at: to)
		return parts.map(\.rawValue).joined(separator: ",")
	}
}

/// How one token of the track text is drawn, saved as "design,weight,italic".
struct StatusBarTextStyle: RawRepresentable, Equatable {
	enum Design: String, CaseIterable {
		case sans, serif, round, mono
		var value: Font.Design {
			switch self {
			case .sans: .default
			case .serif: .serif
			case .round: .rounded
			case .mono: .monospaced
			}
		}
	}

	enum Weight: String, CaseIterable {
		case light, regular, medium, semibold, bold, heavy
		var value: Font.Weight {
			switch self {
			case .light: .light
			case .regular: .regular
			case .medium: .medium
			case .semibold: .semibold
			case .bold: .bold
			case .heavy: .heavy
			}
		}
	}

	var design = Design.sans
	var weight = Weight.regular
	var italic = false

	init(design: Design = .sans, weight: Weight = .regular, italic: Bool = false) {
		(self.design, self.weight, self.italic) = (design, weight, italic)
	}

	init?(rawValue: String) {
		let parts = rawValue.split(separator: ",").map(String.init)
		guard parts.count == 3, let design = Design(rawValue: parts[0]),
			let weight = Weight(rawValue: parts[1])
		else { return nil }
		self.init(design: design, weight: weight, italic: parts[2] == "1")
	}

	var rawValue: String { "\(design.rawValue),\(weight.rawValue),\(italic ? 1 : 0)" }

	func apply(_ text: Text) -> Text {
		text.font(.system(size: NSFont.systemFontSize, weight: weight.value, design: design.value))
			.italic(italic)
	}
}

struct StatusBarNowPlayingView: View {
	@ObservedObject var context: WidgetContext
	/// Settings' preview: parts can be dragged to reorder them, and the others make room live.
	var reorderable = false
	var onClick: () -> Void = {}
	var onWidthChange: (CGFloat) -> Void = { _ in }

	@AppStorage(\.statusBarArtwork) private var showArtwork
	@AppStorage(\.statusBarFormat) private var format
	@AppStorage(\.statusBarPlayPause) private var showPlayPause
	@AppStorage(\.statusBarNext) private var showNext
	@AppStorage(\.statusBarPrevious) private var showPrevious
	/// Each part's width, for working out the slots during a drag.
	@State private var widths: [StatusBarPart: CGFloat] = [:]
	/// The order while a drag is under way; saved when the drag ends.
	@State private var draftOrder: String?
	/// Resets by itself when the drag ends or is cancelled, so nothing stays lifted.
	@GestureState(resetTransaction: Transaction(animation: .snappy)) private var drag: Drag?

	private struct Drag: Equatable {
		let part: StatusBarPart
		/// Where in the part the pointer grabbed it.
		let grabX: CGFloat
		var pointerX: CGFloat
	}
	@AppStorage(\.statusBarLove) private var showLove
	@AppStorage(\.statusBarScrollText) private var scrollText
	@AppStorage(\.statusBarScrollSpeed) private var scrollSpeed
	@AppStorage(\.statusBarMaxWidth) private var maxWidth
	@AppStorage(\.statusBarOrder) private var order
	@AppStorage(\.statusBarTitleStyle) private var titleStyle
	@AppStorage(\.statusBarArtistStyle) private var artistStyle
	@AppStorage(\.statusBarAlbumStyle) private var albumStyle

	/// The format's literal text and its tokens ("title", "artist", "album") in between;
	/// there is always one more literal than tokens.
	static func segments(_ format: String) -> (literals: [String], tokens: [String]) {
		var literals: [String] = []
		var tokens: [String] = []
		var rest = format[...]
		while let match = rest.firstMatch(of: /\{(title|artist|album)\}/) {
			literals.append(String(rest[..<match.range.lowerBound]))
			tokens.append(String(match.output.1))
			rest = rest[match.range.upperBound...]
		}
		return (literals + [String(rest)], tokens)
	}

	/// Drops token `index` with its separator: the literal before it, or after it for the first.
	static func removing(
		_ index: Int, from segments: (literals: [String], tokens: [String])
	) -> (literals: [String], tokens: [String]) {
		var (literals, tokens) = segments
		tokens.remove(at: index)
		literals.remove(at: index == 0 ? 1 : index)
		return (literals, tokens)
	}

	/// The format's segments without tokens that have no value, such as a missing album.
	static func visibleSegments(
		_ format: String, value: (String) -> String?
	) -> (literals: [String], tokens: [String]) {
		var result = segments(format)
		// "-" is what the app shows for a value it doesn't know.
		for index in result.tokens.indices.reversed()
		where [nil, "", "-"].contains(value(result.tokens[index])) {
			result = removing(index, from: result)
		}
		return result
	}

	private func styledText(_ values: WidgetContext.Values) -> Text {
		let (literals, tokens) = Self.visibleSegments(format) { values.string("track.\($0)") }
		var text = Text(literals[0])
		for (index, token) in tokens.enumerated() {
			let style = token == "title" ? titleStyle : token == "artist" ? artistStyle : albumStyle
			let value = style.apply(Text(values.string("track.\(token)") ?? ""))
			text = Text("\(text)\(value)\(Text(literals[index + 1]))")
		}
		return text
	}

	private var parts: [StatusBarPart] {
		StatusBarPart.parse(draftOrder ?? order).filter {
			switch $0 {
			case .artwork: showArtwork
			case .text: true
			case .previous: showPrevious
			case .playPause: showPlayPause
			case .next: showNext
			case .love: showLove && context.values(at: .now).bool("canLove")
			}
		}
	}

	var body: some View {
		HStack(spacing: Self.spacing) {
			ForEach(parts, id: \.self) { part in
				if reorderable {
					reorderableView(for: part)
				} else {
					view(for: part)
				}
			}
		}
		.coordinateSpace(.named(Self.pill))
		// Saves the draft once the drag ends or is cancelled.
		.onChange(of: drag == nil) { _, ended in
			guard ended, let draftOrder else { return }
			order = draftOrder
			self.draftOrder = nil
		}
		.padding(.horizontal, 4)
		.frame(maxHeight: .infinity)
		.contentShape(Rectangle())
		.onTapGesture(perform: onClick)
		.fixedSize(horizontal: true, vertical: false)
		.onGeometryChange(for: CGFloat.self, of: \.size.width, action: onWidthChange)
	}

	// MARK: - Live reordering

	private static let pill = "StatusBarPill"

	private static let spacing: CGFloat = 6

	/// Where `part`'s slot starts in `parts`, from the widths alone. Measuring the moving part
	/// itself would include its own drag offset.
	private func slotX(_ part: StatusBarPart, in parts: [StatusBarPart]) -> CGFloat {
		parts.prefix { $0 != part }.reduce(0) { $0 + (widths[$1] ?? 0) + Self.spacing }
	}

	private func reorderableView(for part: StatusBarPart) -> some View {
		let isDragged = drag?.part == part
		return view(for: part)
			.scaleEffect(isDragged ? 1.15 : 1)
			.shadow(color: .black.opacity(isDragged ? 0.3 : 0), radius: 4, y: 2)
			.offset(x: drag.map { isDragged ? $0.pointerX - $0.grabX - slotX(part, in: parts) : 0 } ?? 0)
			.zIndex(isDragged ? 1 : 0)
			.onGeometryChange(for: CGFloat.self, of: \.size.width) { widths[part] = $0 }
			// High priority so a drag on a button moves it; a click without moving still presses it.
			.highPriorityGesture(
				DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.pill))
					.updating($drag) { value, drag, _ in
						if drag == nil {
							drag = Drag(
								part: part, grabX: value.startLocation.x - slotX(part, in: parts),
								pointerX: value.location.x)
						}
						drag?.pointerX = value.location.x
					}
					.onChanged { value in makeRoom(for: part, pointerX: value.location.x) }
			)
			.accessibilityAdjustableAction { direction in
				step(part, by: direction == .increment ? 1 : -1)
			}
	}

	/// Swaps the dragged part with a neighbor once its middle passes the neighbor's.
	private func makeRoom(for part: StatusBarPart, pointerX: CGFloat) {
		guard let drag, drag.part == part, let index = parts.firstIndex(of: part) else { return }
		let middle = pointerX - drag.grabX + (widths[part] ?? 0) / 2
		func mid(_ other: StatusBarPart) -> CGFloat { slotX(other, in: parts) + (widths[other] ?? 0) / 2 }
		if index + 1 < parts.count, middle > mid(parts[index + 1]) {
			step(part, by: 1)
		} else if index > 0, middle < mid(parts[index - 1]) {
			step(part, by: -1)
		}
	}

	/// Moves `part` one place right (1) or left (-1) among the parts shown. During a drag only
	/// the draft changes, so the neighbors slide over as one animated layout change.
	private func step(_ part: StatusBarPart, by delta: Int) {
		guard let index = parts.firstIndex(of: part), parts.indices.contains(index + delta)
		else { return }
		let moved = StatusBarPart.move(part, to: parts[index + delta], in: draftOrder ?? order)
		withAnimation(.snappy) {
			if drag == nil { order = moved } else { draftOrder = moved }
		}
	}

	@ViewBuilder private func view(for part: StatusBarPart) -> some View {
		let values = context.values(at: .now)
		switch part {
		case .artwork:
			Image(nsImage: context.artwork)
				.resizable()
				.aspectRatio(contentMode: .fill)
				.frame(width: 18, height: 18)
				.clipShape(RoundedRectangle(cornerRadius: 4))
		case .text:
			Marquee(maxWidth: CGFloat(maxWidth), speed: CGFloat(scrollSpeed), scrolls: scrollText) {
				styledText(values).lineLimit(1)
			}
		case .previous:
			controlButton("backward.fill", label: "Previous Track", action: .previous)
		case .playPause:
			controlButton(
				context.isPlaying ? "pause.fill" : "play.fill",
				label: context.isPlaying ? "Pause" : "Play", action: .playPause)
				.contentTransition(.symbolEffect(.replace))
		case .next:
			controlButton("forward.fill", label: "Next Track", action: .next)
		case .love:
			let loved = values.bool("track.loved")
			controlButton(loved ? "heart.fill" : "heart", label: loved ? "Unlove" : "Love", action: .love)
				.foregroundStyle(loved ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
				.symbolEffect(.bounce, value: loved)
		}
	}

	private func controlButton(_ symbol: String, label: String, action: WidgetAction) -> some View {
		Button { context.perform(action) } label: {
			Image(systemName: symbol).frame(width: 18, height: 18).contentShape(Rectangle())
		}
		.buttonStyle(PressButtonStyle())
		.accessibilityLabel(label)
	}
}

/// Shrinks a little while held, so a click visibly lands.
private struct PressButtonStyle: ButtonStyle {
	func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.scaleEffect(configuration.isPressed ? 0.8 : 1)
			.opacity(configuration.isPressed ? 0.7 : 1)
			.animation(.snappy(duration: 0.15), value: configuration.isPressed)
	}
}

/// Scrolls its content to the end and back a few times when it's wider than `maxWidth`, then
/// rests at the start, so the always-visible menu bar isn't redrawn for the whole song.
/// Without `scrolls`, it cuts the content off with "…" instead.
private struct Marquee<Content: View>: View {
	let maxWidth: CGFloat
	let speed: CGFloat
	let scrolls: Bool
	@ViewBuilder let content: Content
	@State private var width: CGFloat = 0
	@State private var start = Date()
	@State private var isDone = false

	private let pause: TimeInterval = 2
	private let rounds = 2

	var body: some View {
		if scrolls { scrolling } else { truncated }
	}

	private var truncated: some View {
		content
			.frame(width: min(width, maxWidth), alignment: .leading)
			// The full width, measured off screen.
			.background(
				content.fixedSize().hidden()
					.onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 })
	}

	private var scrolling: some View {
		let overflow = width - maxWidth
		return TimelineView(.animation(minimumInterval: 1 / 30, paused: overflow <= 0 || isDone)) {
			timeline in
			content.fixedSize()
				.onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
				.offset(x: overflow > 0 && !isDone ? -offset(at: timeline.date, overflow: overflow) : 0)
		}
		.frame(width: min(width, maxWidth), alignment: .leading)
		.clipped()
		// New text (a new width) scrolls again from the start.
		.task(id: [width, speed]) {
			start = Date()
			isDone = false
			guard overflow > 0 else { return }
			try? await Task.sleep(for: .seconds(cycle(overflow) * Double(rounds)))
			if !Task.isCancelled { isDone = true }
		}
	}

	private func cycle(_ overflow: CGFloat) -> TimeInterval { pause * 2 + overflow / speed }

	/// Holds at the start, scrolls until the end shows, holds there, then starts over.
	private func offset(at date: Date, overflow: CGFloat) -> CGFloat {
		let elapsed = date.timeIntervalSince(start).truncatingRemainder(dividingBy: cycle(overflow))
		return min(overflow, max(0, elapsed - pause) * speed)
	}
}
