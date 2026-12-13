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
	@AppStorage(\.statusBarTitleStyle) private var titleStyle
	@AppStorage(\.statusBarArtistStyle) private var artistStyle
	@AppStorage(\.statusBarAlbumStyle) private var albumStyle
	@StateObject private var context = WidgetContext(trackChangedDuration: 0)
	@State private var editor = TokenFormatEditor()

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
				Picker("Menu bar style", selection: $menuBarStyle) {
					Text("Player").tag(MenuBarStyle.player)
					Text("Listen History").tag(MenuBarStyle.listenHistory)
				}
                .pickerStyle(.segmented)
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
					DisclosureGroup("Text Styling") {
						let used = Set(StatusBarNowPlayingView.segments(format).tokens)
						let shown = ["title", "artist", "album"].filter(used.contains)
						ForEach(shown, id: \.self) { token in
							if token != shown.first { Divider().padding(.vertical, 8) }
							styleEditor(Self.tokenNames[token] ?? token, style: styleBinding(token))
						}
					}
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
		// Pinned: the cards scroll under it.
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
					// The playing cover, blurred into a gradient that changes with the track.
					Image(nsImage: context.artwork)
						.resizable()
						.aspectRatio(contentMode: .fill)
						.blur(radius: 60, opaque: true)
						.saturation(1.4)
						.overlay(.bar.opacity(0.4))
						.id(context.artwork)
						.transition(.opacity)
						.animation(.easeInOut(duration: 0.6), value: context.artwork)
				}
				.clipped()
				.overlay(alignment: .bottom) { Divider() }
			}
		}
	}

	// MARK: - Text styling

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
				Picker("Slant", selection: style.italic) {
					Text("Aa").tag(false).accessibilityLabel("Regular")
					Text("Aa").italic().tag(true).accessibilityLabel("Italic")
				}
				.labelsHidden()
				.pickerStyle(.segmented)
				.fixedSize()
			}
		}
		.padding(.vertical, 6)
	}
}

#Preview {
	MenuBarSettingsPane()
}
