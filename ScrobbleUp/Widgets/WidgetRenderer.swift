//
//  WidgetRenderer.swift
//  scrobble.up
//
//  Renders a WidgetDefinition with plain SwiftUI: one view per node, modifiers in a fixed order.
//

import SwiftUI

struct WidgetView: View {
	let definition: WidgetDefinition
	@StateObject private var context: WidgetContext

	init(definition: WidgetDefinition, context: WidgetContext? = nil) {
		self.definition = definition
		_context = StateObject(
			wrappedValue: context
				?? WidgetContext(trackChangedDuration: definition.trackChangedDuration))
	}

	var body: some View {
		// Ticks once a second while playing, so position values move; idle otherwise.
		TimelineView(.animation(minimumInterval: 1, paused: !context.isPlaying)) { timeline in
			WidgetNodeView(node: definition.root)
				.environment(\.widgetDate, timeline.date)
		}
			.frame(width: definition.size.width, height: definition.size.height)
			.environmentObject(context)
			.onHover { hovering in
				withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
					context.hovering = hovering
				}
			}
	}
}

private struct WidgetDateKey: EnvironmentKey {
	static let defaultValue = Date()
}

extension EnvironmentValues {
	/// The renderer's clock; values that depend on time are read as of this date.
	var widgetDate: Date {
		get { self[WidgetDateKey.self] }
		set { self[WidgetDateKey.self] = newValue }
	}
}

struct WidgetNodeView: View {
	let node: WidgetNode
	@EnvironmentObject private var context: WidgetContext
	@Environment(\.widgetDate) private var date

	private var values: WidgetContext.Values { context.values(at: date) }

	var body: some View {
		if node.modifiers.visible?.evaluate(values) ?? true {
			content
				.modifier(WidgetNodeModifiers(modifiers: node.modifiers))
				.transition(transition)
		}
	}

	@ViewBuilder private var content: some View {
		switch node.kind {
		case .stack(let axis, let spacing, let alignment, let children):
			switch axis {
			case .h:
				HStack(alignment: alignment.vertical, spacing: spacing) { nodes(children) }
			case .v:
				VStack(alignment: alignment.horizontal, spacing: spacing) { nodes(children) }
			case .z:
				ZStack(alignment: alignment) { nodes(children) }
			}
		case .spacer(let minLength):
			Spacer(minLength: minLength)
		case .text(let template, let font, let color, let lineLimit, let alignment):
			Text(template.render(values))
				.font(font?.value)
				.foregroundStyle(color?.value ?? Color.primary)
				.lineLimit(lineLimit)
				.multilineTextAlignment(alignment)
		case .artwork(let contentMode, let motion):
			let still = Image(nsImage: context.artwork)
				.resizable()
				.aspectRatio(contentMode: contentMode)
			if motion {
				still.overlay { WidgetMotionArtworkView(contentMode: contentMode) }
			} else {
				still
			}
		case .symbol(let name, let font, let color):
			Image(systemName: name.render(values))
				.font(font?.value)
				.foregroundStyle(color?.value ?? Color.primary)
		case .shape(let shape, let fill, let stroke):
			let outline = anyShape(shape)
			WidgetFillView(fill: fill ?? .color(.primary))
				.clipShape(outline)
				.overlay {
					if let stroke { outline.stroke(stroke.value) }
				}
		case .progress(let style, let color, let track):
			WidgetProgressView(
				style: style, value: values.progress,
				color: color?.value ?? .primary,
				track: track?.value ?? Color.primary.opacity(0.2))
		}
	}

	private func nodes(_ children: [WidgetNode]) -> some View {
		// A fixed order keeps a layer that's leaving on top while it animates out; without it a
		// ZStack draws the exit behind its siblings, so a slide-down happened under the cover.
		ForEach(children.indices, id: \.self) { WidgetNodeView(node: children[$0]).zIndex(Double($0)) }
	}

	private func anyShape(_ shape: WidgetShape) -> AnyShape {
		switch shape {
		case .rect: AnyShape(Rectangle())
		case .roundedRect:
			AnyShape(RoundedRectangle(cornerRadius: node.modifiers.cornerRadius ?? 8, style: .continuous))
		case .circle: AnyShape(Circle())
		case .capsule: AnyShape(Capsule())
		}
	}

	private var transition: AnyTransition {
		switch node.modifiers.transition {
		case .fade, nil: .opacity
		case .slide: .slide
		case .scale: .scale.combined(with: .opacity)
		case .moveTop: .move(edge: .top)
		case .moveBottom: .move(edge: .bottom)
		}
	}
}

/// Applies a node's modifiers, always in the order the spec lists them.
private struct WidgetNodeModifiers: ViewModifier {
	let modifiers: WidgetModifiers
	@EnvironmentObject private var context: WidgetContext
	@Environment(\.widgetDate) private var date

	func body(content: Content) -> some View {
		let m = modifiers
		let alignment = m.frame?.alignment?.value ?? .center
		let shaped = content
			.frame(
				width: m.frame?.width.map { CGFloat($0) },
				height: m.frame?.height.map { CGFloat($0) },
				alignment: alignment
			)
			.frame(maxWidth: m.frame?.maxWidth?.value, maxHeight: m.frame?.maxHeight?.value, alignment: alignment)
			.padding(m.padding?.value ?? EdgeInsets())
			.background {
				if let fill = m.background { WidgetFillView(fill: fill) }
			}
			.modifier(Clip(cornerRadius: m.cornerRadius, clip: m.clip ?? false))
			.modifier(Shadow(shadow: m.shadow))
			.opacity(m.opacity ?? 1)

		if let action = m.action {
			Button { context.perform(action) } label: { shaped }
				.buttonStyle(.plain)
				.help(m.help?.render(context.values(at: date)) ?? "")
		} else if let help = m.help {
			shaped.help(help.render(context.values(at: date)))
		} else {
			shaped
		}
	}

	private struct Clip: ViewModifier {
		let cornerRadius: Double?
		let clip: Bool

		func body(content: Content) -> some View {
			if let cornerRadius {
				content.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
			} else if clip {
				content.clipped()
			} else {
				content
			}
		}
	}

	private struct Shadow: ViewModifier {
		let shadow: WidgetShadow?

		func body(content: Content) -> some View {
			if let shadow {
				content.shadow(
					color: shadow.color?.value ?? .black.opacity(0.33),
					radius: shadow.radius, x: shadow.x ?? 0, y: shadow.y ?? 0)
			} else {
				content
			}
		}
	}
}

struct WidgetFillView: View {
	let fill: WidgetFill
	@EnvironmentObject private var context: WidgetContext

	var body: some View {
		switch fill {
		case .color(let color):
			Rectangle().fill(color)
		case .material(let material):
			Rectangle().fill(material)
		case .gradient(let colors, let angle):
			// 0° runs leading to trailing, 90° top to bottom.
			let radians = angle * .pi / 180
			let dx = cos(radians) / 2
			let dy = sin(radians) / 2
			LinearGradient(
				colors: colors,
				startPoint: UnitPoint(x: 0.5 - dx, y: 0.5 - dy),
				endPoint: UnitPoint(x: 0.5 + dx, y: 0.5 + dy))
		case .artwork:
			Image(nsImage: context.artwork)
				.resizable()
				.scaledToFill()
				.blur(radius: 20)
				.clipped()
		}
	}
}

/// A bar (4pt tall unless the node sets a frame) or a ring.
private struct WidgetProgressView: View {
	let style: WidgetNode.ProgressStyle
	let value: Double
	let color: Color
	let track: Color

	var body: some View {
		switch style {
		case .bar:
			GeometryReader { geometry in
				ZStack(alignment: .leading) {
					Capsule().fill(track)
					Capsule().fill(color).frame(width: geometry.size.width * value)
				}
			}
			.frame(minHeight: 4, idealHeight: 4, maxHeight: 4)
		case .ring:
			ZStack {
				Circle().stroke(track, lineWidth: 3)
				Circle().trim(from: 0, to: value)
					.stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
					.rotationEffect(.degrees(-90))
			}
			.padding(1.5)
		}
	}
}
