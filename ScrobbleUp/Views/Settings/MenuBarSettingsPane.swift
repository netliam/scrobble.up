//
//  MenuBarSettingsPane.swift
//  scrobble.up
//

import SwiftUI

struct MenuBarSettingsPane: View {
	@AppStorage(\.menuBarStyle) private var menuBarStyle
	@AppStorage(\.showCurrentTrackInStatusBar) private var showCurrentTrack
	@AppStorage(\.statusBarArtwork) private var showArtwork
	@AppStorage(\.statusBarFormat) private var format
	@AppStorage(\.statusBarPlayPause) private var showPlayPause
	@AppStorage(\.statusBarNext) private var showNext
	@AppStorage(\.statusBarPrevious) private var showPrevious
	@AppStorage(\.statusBarLove) private var showLove
	@AppStorage(\.statusBarClickToPlayPause) private var clickToPlayPause
	@AppStorage(\.statusBarScrollText) private var scrollText
	@AppStorage(\.statusBarScrollSpeed) private var scrollSpeed
	@AppStorage(\.statusBarMaxWidth) private var maxWidth
	@AppStorage(\.statusBarTitleStyle) private var titleStyle
	@AppStorage(\.statusBarArtistStyle) private var artistStyle
	@AppStorage(\.statusBarAlbumStyle) private var albumStyle
	@StateObject private var context = WidgetContext(trackChangedDuration: 0)
	@State private var editor = TokenFormatEditor()
	@State private var isStylingExpanded = false

	private static let presets = [
		("Classic", "{artist} - {title}"),
		("Full", "{title} - {artist} - {album}"),
		("Title First", "{title} by {artist}"),
		("Now Playing", "Now Playing: {title}"),
		("Minimal", "{title}"),
		("With Emoji", "🎵 {title} - {artist}"),
		("Album Focus", "{album} by {artist}"),
	]
	private static let tokenNames = ["title": "Track title", "artist": "Artist", "album": "Album"]
	@AppStorage(\.showPlayerStats) private var showPlayerStats
	@AppStorage(\.playerStatsService) private var playerStatsService

	var body: some View {
		Form {
			Section("Style") {
				// Not LabeledContent: it lines the label up with the top of the taller picker.
				HStack {
					Text("Menu bar style")
					Spacer()
					SlidingPicker(
						selection: $menuBarStyle,
						options: [
							(Text("Player"), MenuBarStyle.player),
							(Text("Listen History"), MenuBarStyle.listenHistory),
						])
				}
			}
			Section("Player") {
				Toggle("Show stats", isOn: $showPlayerStats)
				Picker("Stats from", selection: $playerStatsService) {
					ForEach(ScrobblerService.allCases, id: \.self) { Text($0.displayName).tag($0) }
				}
				.disabled(!showPlayerStats)
				Text("Shows your profile, counts and a Love button below Recently Played, when you're signed in to that service.")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			Section("Status Bar") {
				Toggle("Show current track in status bar", isOn: $showCurrentTrack)
			}
			Group {
				Section("Artwork") {
					Toggle("Album artwork", isOn: $showArtwork)
				}
				Section("Track Info Format") {
					HStack {
						TokenFormatField(format: $format, editor: editor)
							.frame(height: 26)
							.background(.background, in: RoundedRectangle(cornerRadius: 6))
							.overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator))
						Menu {
							ForEach(Self.presets, id: \.0) { name, preset in
								Button(name) { format = preset }
							}
						} label: {
							Image(systemName: "list.bullet")
						}
						.menuStyle(.borderlessButton)
						.fixedSize()
						.help("Presets")
					}
					HStack {
						Text("Insert:").foregroundStyle(.secondary)
						ForEach(["artist", "title", "album"], id: \.self) { token in
							Button(token.capitalized) { editor.insert(token) }
						}
					}
					DisclosureGroup(isExpanded: $isStylingExpanded) {
						let used = Set(StatusBarNowPlayingView.segments(format).tokens)
						let shown = ["title", "artist", "album"].filter(used.contains)
						ForEach(shown, id: \.self) { token in
							if token != shown.first { Divider().padding(.vertical, 8) }
							styleEditor(Self.tokenNames[token] ?? token, style: styleBinding(token))
						}
					} label: {
						Text("Text Styling")
							.frame(maxWidth: .infinity, alignment: .leading)
							.contentShape(Rectangle())
							.onTapGesture { withAnimation { isStylingExpanded.toggle() } }
					}
				}
				Section("Text Display") {
					SlidingPicker(
						selection: $scrollText,
						options: [(Text("Scrolling"), true), (Text("Static (truncated)"), false)],
						fillsWidth: true)
					numberRow("Scroll speed", value: $scrollSpeed, in: 10...100, step: 5, unit: "pt/s")
						.disabled(!scrollText)
					numberRow("Maximum width", value: $maxWidth, in: 100...500, step: 10, unit: "pt")
				}
				Section("Playback Controls") {
					Toggle(isOn: $clickToPlayPause) {
						Text("Click to Play/Pause")
						Text("Right-click or Control-click opens the menu.")
					}
					Toggle("Play/Pause button", isOn: $showPlayPause)
					Toggle("Next button", isOn: $showNext)
					Toggle("Previous button", isOn: $showPrevious)
					Toggle(isOn: $showLove) {
						Text("Love button")
						Text("Loves the track in Apple Music or Spotify, or on Last.fm or ListenBrainz.")
					}
				}
			}
			.disabled(!showCurrentTrack)
		}
		.formStyle(.grouped)
		.safeAreaInset(edge: .top, spacing: 0) {
			if showCurrentTrack {
				VStack(spacing: 8) {
					Text("Preview").font(.headline).foregroundStyle(.secondary)
					StatusBarNowPlayingView(context: context, reorderable: true)
						.frame(height: 24)
						.background(.regularMaterial, in: Capsule())
					Text("Drag to reorder").font(.caption).foregroundStyle(.secondary)
				}
				.frame(maxWidth: .infinity)
				.padding(.vertical, 14)
				.background {
					Image(nsImage: context.artwork)
						.resizable()
						.aspectRatio(contentMode: .fill)
						.blur(radius: 60, opaque: true)
						.saturation(1.4)
						.overlay(.bar.opacity(0.4))
						.id(context.artwork)
						.transition(.opacity)
						.animation(.easeInOut(duration: 0.6), value: context.artwork)
						.allowsHitTesting(false)
				}
				.clipped()
				.overlay(alignment: .bottom) { Divider() }
			}
		}
	}

	// MARK: - Text styling

	/// A slider with its value and a stepper beside it.
	private func numberRow(
		_ title: String, value: Binding<Int>, in range: ClosedRange<Int>, step: Int, unit: String
	) -> some View {
		LabeledContent(title) {
			HStack {
				Slider(
					value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0) }),
					in: Double(range.lowerBound)...Double(range.upperBound), step: Double(step))
				Text("\(value.wrappedValue) \(unit)")
					.monospacedDigit()
					.frame(minWidth: 60, alignment: .trailing)
				Stepper(title, value: value, in: range, step: step).labelsHidden()
			}
		}
	}

	private func styleBinding(_ token: String) -> Binding<StatusBarTextStyle> {
		switch token {
		case "title": $titleStyle
		case "artist": $artistStyle
		default: $albumStyle
		}
	}

	private func styleEditor(_ name: String, style: Binding<StatusBarTextStyle>) -> some View {
		VStack(alignment: .leading, spacing: 10) {
			Text(name)
			HStack(spacing: 10) {
				ForEach(StatusBarTextStyle.Design.allCases, id: \.self) { design in
					let selected = style.wrappedValue.design == design
					Button { style.wrappedValue.design = design } label: {
						VStack(spacing: 4) {
							Text("Abc")
								.font(.system(size: 18, weight: style.wrappedValue.weight.value, design: design.value))
								.frame(width: 64, height: 40)
								.background(selected ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 8))
								.overlay(
									RoundedRectangle(cornerRadius: 8)
										.stroke(selected ? Color.accentColor : Color.secondary.opacity(0.4), lineWidth: selected ? 2 : 1))
							Text(design.rawValue.capitalized)
								.font(.caption)
								.foregroundStyle(selected ? Color.accentColor : .secondary)
						}
						.contentShape(Rectangle())
					}
					.buttonStyle(.plain)
					.accessibilityAddTraits(selected ? .isSelected : [])
				}
			}
			HStack {
				Picker("Weight", selection: style.weight) {
					ForEach(StatusBarTextStyle.Weight.allCases, id: \.self) {
						Text($0.rawValue.capitalized).tag($0)
					}
				}
				.labelsHidden()
				.fixedSize()
				Spacer()
				SlidingPicker(
					selection: style.italic,
					options: [
						(Text("Aa").accessibilityLabel("Regular"), false),
						(Text("Aa").italic().accessibilityLabel("Italic"), true),
					])
			}
		}
		.padding(.vertical, 6)
	}
}

#Preview {
	MenuBarSettingsPane()
}
