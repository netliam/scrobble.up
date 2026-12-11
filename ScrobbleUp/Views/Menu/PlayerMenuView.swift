//
//  PlayerMenuView.swift
//  scrobble.up
//
//  The "Player" menu bar style: the playing track with its controls, then Recently Played.
//  Track values and actions come from the widgets' WidgetContext.
//

import AppKit
import Combine
import CoreImage
import MediaRemoteAdapter
import SwiftUI

struct PlayerMenuView: View {
	static let width: CGFloat = 300

	@ObservedObject var context: WidgetContext
	@ObservedObject var controls: PlayerControls
	@ObservedObject var stats: PlayerStats
	/// The Recently Played rows, filled by RecentTracksUpdater like the listen-history menu's.
	let rows: [NSView]
	let showMoreMenu: () -> Void

	@State private var tint = Color(white: 0.2)

	var body: some View {
		VStack(spacing: 0) {
			nowPlaying
			RecentRowsCard(rows: rows)
				.padding(12)
			if let user = stats.user {
				StatsCard(service: stats.service, user: user, context: context)
					.padding([.horizontal, .bottom], 12)
			}
		}
		.frame(width: Self.width)
		// One background under everything, so Recently Played sits on the same moving colors.
		.background { background }
		.task(id: ObjectIdentifier(context.artwork)) { tint = Self.averageColor(of: context.artwork) }
	}

	// MARK: - Now playing

	private var nowPlaying: some View {
		TimelineView(.animation(minimumInterval: 1, paused: !context.isPlaying)) { timeline in
			let values = context.values(at: timeline.date)
			ZStack(alignment: .top) {
				artwork
				VStack(spacing: 14) {
					titleRow(values)
					progress(values)
					transport
					volume
				}
				.padding(.horizontal, 24)
				.padding(.top, Self.width - 84)
				.padding(.bottom, 20)
			}
		}
		.foregroundStyle(.white)
	}

	/// The cover's colors, slowly moving, behind the whole player. The flat tint shows for the
	/// moment before the first frame.
	private var background: some View {
		ZStack {
			LinearGradient(colors: [tint, tint.opacity(0.75)], startPoint: .top, endPoint: .bottom)
				.background(.black)
			ArtworkMeshView(image: context.artwork)
				// Keeps the white controls readable on light covers.
				.overlay(Color.black.opacity(0.3))
		}
	}

	private var artwork: some View {
		Image(nsImage: context.artwork)
			.resizable()
			.aspectRatio(contentMode: .fill)
			.overlay { WidgetMotionArtworkView(contentMode: .fill).environmentObject(context) }
			.frame(width: Self.width, height: Self.width)
			.clipped()
			// Fade the cover into the tint behind the controls.
			.mask(
				LinearGradient(
					stops: [.init(color: .black, location: 0.6), .init(color: .clear, location: 1)],
					startPoint: .top, endPoint: .bottom)
			)
			.contentShape(Rectangle())
			.onTapGesture { context.perform(.openPlayer) }
	}

	private func titleRow(_ values: WidgetContext.Values) -> some View {
		HStack(spacing: 10) {
			VStack(alignment: .leading, spacing: 2) {
				Text(values.string("track.title") ?? "")
					.font(.system(size: 15, weight: .semibold))
					.onTapGesture { context.perform(.openTrackPage) }
				Text(values.string("track.artist") ?? "")
					.font(.system(size: 13))
					.opacity(0.7)
					.onTapGesture { context.perform(.openArtistPage) }
			}
			.lineLimit(1)
			Spacer(minLength: 0)
			if values.bool("canLove") {
				CircleButton(
					symbol: values.bool("track.loved") ? "star.fill" : "star",
					help: values.bool("track.loved") ? "Unfavorite" : "Favorite"
				) { context.perform(.love) }
			}
			CircleButton(symbol: "ellipsis", help: "More", action: showMoreMenu)
		}
	}

	private func progress(_ values: WidgetContext.Values) -> some View {
		VStack(spacing: 6) {
			GeometryReader { geometry in
				ZStack(alignment: .leading) {
					Capsule().fill(.white.opacity(0.25))
					Capsule().fill(.white.opacity(0.85))
						.frame(width: geometry.size.width * values.progress)
				}
				.contentShape(Rectangle())
				.gesture(
					DragGesture(minimumDistance: 0).onEnded { drag in
						controls.seek(to: drag.location.x / geometry.size.width)
					})
			}
			.frame(height: 5)
			HStack {
				Text(values.string("track.elapsed") ?? "")
				Spacer()
				Text(values.string("track.remaining") ?? "")
			}
			.font(.system(size: 11, weight: .medium).monospacedDigit())
			.opacity(0.7)
		}
	}

	private var transport: some View {
		HStack {
			ToggleButton(symbol: "shuffle", isOn: controls.shuffle, help: "Shuffle") {
				controls.toggleShuffle()
			}
			Spacer()
			IconButton(symbol: "backward.fill", size: 22, help: "Previous") {
				context.perform(.previous)
			}
			Spacer()
			IconButton(
				symbol: context.isPlaying ? "pause.fill" : "play.fill", size: 30, help: "Play/Pause"
			) { context.perform(.playPause) }
			Spacer()
			IconButton(symbol: "forward.fill", size: 22, help: "Next") { context.perform(.next) }
			Spacer()
			ToggleButton(
				symbol: controls.repeatMode == .one ? "repeat.1" : "repeat",
				isOn: controls.repeatMode != .off, help: "Repeat"
			) { controls.toggleRepeat() }
		}
		// The highlight padding would push shuffle and repeat in from the progress bar's ends.
		.padding(.horizontal, -7)
	}

	@ViewBuilder
	private var volume: some View {
		if let level = controls.volume {
			HStack(spacing: 10) {
				Image(systemName: "speaker.fill").font(.system(size: 11))
				Slider(value: Binding(get: { level }, set: controls.setVolume), in: 0...100)
					.controlSize(.mini)
					.tint(.white)
				Image(systemName: "speaker.wave.3.fill").font(.system(size: 11))
			}
			.opacity(0.8)
		}
	}

	// MARK: - Tint

	/// The cover's average color, darkened so white text stays readable on it.
	static func averageColor(of image: NSImage) -> Color {
		guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
			return Color(white: 0.2)
		}
		let input = CIImage(cgImage: cgImage)
		let filter = CIFilter(
			name: "CIAreaAverage",
			parameters: [kCIInputImageKey: input, kCIInputExtentKey: CIVector(cgRect: input.extent)])
		var pixel = [UInt8](repeating: 0, count: 4)
		guard let output = filter?.outputImage else { return Color(white: 0.2) }
		CIContext(options: [.workingColorSpace: NSNull()]).render(
			output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
			format: .RGBA8, colorSpace: nil)
		let color = NSColor(
			red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
			blue: CGFloat(pixel[2]) / 255, alpha: 1)
		return Color(nsColor: color.blended(withFraction: 0.45, of: .black) ?? color)
	}
}

// MARK: - Controls the widgets don't have

/// Shuffle, repeat, volume and seeking. Shuffle and repeat go through MediaRemote; volume
/// through AppleScript, so it only shows for Music and Spotify.
@MainActor
final class PlayerControls: ObservableObject {
	@Published private(set) var shuffle = false
	@Published private(set) var repeatMode: TrackInfo.RepeatMode = .off
	@Published private(set) var volume: Double?

	private var media: MediaController { MediaRemoteManager.shared.mediaController }
	private var volumeTask: Task<Void, Never>?

	/// The player's AppleScript name, when it has a volume we can set. Only while it runs:
	/// a volume command would start a player that was quit.
	private var scriptableApp: String? {
		guard let source = AppState.shared.currentActivePlayer,
			!NSRunningApplication.runningApplications(withBundleIdentifier: source.rawValue).isEmpty
		else { return nil }
		switch source {
		case .appleMusic: return "Music"
		case .spotify: return "Spotify"
		default: return nil
		}
	}

	/// Reads the player's current modes and volume; call when the player opens.
	func refresh() {
		media.getTrackInfo { info in
			// The adapter may also send a late nil; keep the real answer.
			guard let payload = info?.payload else { return }
			Task { @MainActor in
				self.shuffle = (payload.shuffleMode ?? .off) != .off
				self.repeatMode = payload.repeatMode ?? .off
			}
		}
		guard let app = scriptableApp else { return volume = nil }
		Task {
			let result = try? await AppleScriptHelper.execute(
				"tell application \"\(app)\" to get sound volume")
			volume = result.map { Double($0.int32Value) }
		}
	}

	func toggleShuffle() {
		shuffle.toggle()
		media.setShuffleMode(shuffle ? .songs : .off)
	}

	func toggleRepeat() {
		repeatMode =
			switch repeatMode {
			case .off: .all
			case .all: .one
			case .one: .off
			}
		media.setRepeatMode(repeatMode)
	}

	func seek(to fraction: Double) {
		guard let duration = AppState.shared.playback.duration, duration > 0 else { return }
		let seconds = duration * min(max(fraction, 0), 1)
		media.setTime(seconds: seconds)
		AppState.shared.playback.apply(elapsed: seconds)
	}

	func setVolume(_ level: Double) {
		guard let app = scriptableApp else { return }
		volume = level
		// Dragging sends many values; only the last one in each pause reaches the player.
		volumeTask?.cancel()
		volumeTask = Task {
			try? await Task.sleep(for: .milliseconds(80))
			guard !Task.isCancelled else { return }
			try? await AppleScriptHelper.executeVoid(
				"tell application \"\(app)\" to set sound volume to \(Int(level))")
		}
	}
}

// MARK: - Stats

/// The stats card's data: the service picked in Menu Bar settings, while that's on and the
/// user is signed in there. Reloaded each time the player opens.
@MainActor
final class PlayerStats: ObservableObject {
	@Published private(set) var user: UserStats?
	@Published private(set) var service: ScrobblerService = .lastFm
	private let updater: UserStatsUpdater

	init(updater: UserStatsUpdater) { self.updater = updater }

	func refresh() {
		let picked = UserDefaults.standard.get(\.playerStatsService)
		let signedIn =
			switch picked {
			case .lastFm: LastFmManager.shared.username != nil
			case .listenBrainz: ListenBrainzManager.shared.username != nil
			}
		guard UserDefaults.standard.get(\.showPlayerStats), signedIn else { return user = nil }
		if picked != service { user = nil }
		service = picked
		Task {
			// A failed refresh keeps the last numbers, so the card doesn't flicker away.
			if let stats = await updater.fetchStats(for: picked), picked == service { user = stats }
		}
	}
}

// MARK: - Pieces

/// A soft circle that fades in behind a control on hover and brightens while pressed.
private struct HoverHighlight: ButtonStyle {
	/// Room between the glyph and the circle's edge.
	let padding: CGFloat

	func makeBody(configuration: Configuration) -> some View {
		Highlighted(configuration: configuration, padding: padding)
	}

	private struct Highlighted: View {
		let configuration: Configuration
		let padding: CGFloat
		@State private var hovering = false

		var body: some View {
			configuration.label
				.padding(padding)
				.background(
					Circle().fill(.white.opacity(configuration.isPressed ? 0.25 : hovering ? 0.14 : 0)))
				.contentShape(Circle())
				.scaleEffect(configuration.isPressed ? 0.92 : 1)
				.animation(.easeOut(duration: 0.15), value: hovering)
				.animation(.easeOut(duration: 0.1), value: configuration.isPressed)
				.onHover { hovering = $0 }
		}
	}
}

private struct CircleButton: View {
	let symbol: String
	let help: String
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			Image(systemName: symbol)
				.font(.system(size: 14, weight: .semibold))
				.frame(width: 30, height: 30)
				.background(.white.opacity(0.2), in: Circle())
				.overlay(Circle().strokeBorder(.white.opacity(0.25)))
		}
		.buttonStyle(HoverHighlight(padding: 0))
		.help(help)
		.accessibilityLabel(help)
	}
}

private struct IconButton: View {
	let symbol: String
	let size: CGFloat
	let help: String
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			// A fixed box, so play and pause (and their highlights) are the same size.
			Image(systemName: symbol).font(.system(size: size))
				.frame(width: size * 1.15, height: size * 1.15)
		}
		.buttonStyle(HoverHighlight(padding: 8))
		.help(help)
		.accessibilityLabel(help)
	}
}

private struct ToggleButton: View {
	let symbol: String
	let isOn: Bool
	let help: String
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			Image(systemName: symbol)
				.font(.system(size: 15, weight: .semibold))
				.opacity(isOn ? 1 : 0.45)
		}
		.buttonStyle(HoverHighlight(padding: 7))
		.help(help)
		.accessibilityLabel(help)
		.accessibilityValue(isOn ? "On" : "Off")
	}
}

/// The Recently Played rows in a rounded card.
private struct RecentRowsCard: View {
	let rows: [NSView]

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			Text("RECENTLY PLAYED")
				.font(.system(size: 11, weight: .semibold))
				.foregroundStyle(.secondary)
				.padding(.horizontal, 15)
				.padding(.top, 10)
			RowStack(rows: rows)
		}
		.padding(.bottom, 6)
		.modifier(CardBorder())
	}
}

private struct CardBorder: ViewModifier {
	func body(content: Content) -> some View {
		content.background(
			RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor)))
	}
}

/// The signed-in user on the service picked in Menu Bar settings: profile, counts, and a
/// Love button for the playing track.
private struct StatsCard: View {
	let service: ScrobblerService
	let user: UserStats
	@ObservedObject var context: WidgetContext

	var body: some View {
		let values = context.values(at: Date())
		let title = values.string("track.title") ?? "-"
		let loved = values.bool("track.loved")
		VStack(alignment: .leading, spacing: 12) {
			Text(service.displayName.uppercased())
				.font(.system(size: 11, weight: .semibold))
				.foregroundStyle(.secondary)
			HStack(spacing: 12) {
				avatar
				VStack(alignment: .leading, spacing: 4) {
					Button(action: openProfile) {
						HStack(spacing: 4) {
							Text(user.name).font(.system(size: 14, weight: .medium))
							Image(systemName: "arrow.up.right")
								.font(.system(size: 10, weight: .semibold))
								.foregroundStyle(.secondary)
						}
					}
					.buttonStyle(.plain)
					.help("Open profile")
					HStack(spacing: 8) {
						stat("music.note", user.scrobbles, "Scrobbles")
						dot
						stat("heart.fill", user.loved, "Loved tracks")
						if let artists = user.artists {
							dot
							stat("music.mic", artists, "Artists")
						}
					}
					.font(.system(size: 12))
					.foregroundStyle(.secondary)
				}
			}
			if title != "-", values.bool("canLove") {
				Button { context.perform(.love) } label: {
					Label(
						"\(loved ? "Unlove" : "Love") \(title)", systemImage: loved ? "heart.fill" : "heart"
					)
					.font(.system(size: 13, weight: .semibold))
					.lineLimit(1)
					.frame(maxWidth: .infinity)
					.padding(.vertical, 8)
					.foregroundStyle(.white)
					.background(brand, in: RoundedRectangle(cornerRadius: 8))
				}
				.buttonStyle(.plain)
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(12)
		.modifier(CardBorder())
	}

	private var brand: Color {
		switch service {
		case .lastFm: Color(red: 0.77, green: 0.16, blue: 0.11)
		case .listenBrainz: Color(red: 0.92, green: 0.45, blue: 0.23)
		}
	}

	@ViewBuilder private var avatar: some View {
		Group {
			if let url = user.avatar {
				AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.2) }
			} else {
				Image(service == .lastFm ? "LastFm.logo" : "ListenBrainz.logo")
					.resizable().scaledToFit().padding(6)
			}
		}
		.frame(width: 36, height: 36)
		.clipShape(Circle())
		.accessibilityHidden(true)
	}

	private var dot: some View { Text("·").foregroundStyle(.tertiary).accessibilityHidden(true) }

	private func stat(_ symbol: String, _ value: UInt, _ label: String) -> some View {
		HStack(spacing: 3) {
			Image(systemName: symbol).font(.system(size: 10))
			Text(UserStatsUpdater.formatNumber(value)).monospacedDigit()
		}
		.help(label)
		.accessibilityElement(children: .combine)
		.accessibilityLabel("\(label): \(value)")
	}

	private func openProfile() {
		let url =
			switch service {
			case .lastFm: URL(string: "https://www.last.fm/user/\(user.name)")
			case .listenBrainz: ListenBrainzManager.shared.profileURL
			}
		if let url { NSWorkspace.shared.open(url) }
	}
}

private struct RowStack: NSViewRepresentable {
	let rows: [NSView]

	func makeNSView(context: Context) -> RowListView { RowListView(rows: rows) }
	func updateNSView(_ view: RowListView, context: Context) {}
}

/// Stacks the rows top to bottom at their own height, skipping hidden ones, the way a menu
/// places them. Each row sits in a plain slot view: positioning the rows themselves didn't hold.
final class RowListView: NSView {
	private let rows: [NSView]
	private let slots: [NSView]
	private var observations: [NSKeyValueObservation] = []

	init(rows: [NSView]) {
		self.rows = rows
		self.slots = rows.map { _ in NSView() }
		super.init(frame: .zero)
		for (row, slot) in zip(rows, slots) {
			row.removeFromSuperview()
			row.translatesAutoresizingMaskIntoConstraints = true
			slot.addSubview(row)
			addSubview(slot)
		}
		// RecentTracksUpdater hides rows it has no track for.
		observations = rows.map {
			$0.observe(\.isHidden) { [weak self] _, _ in
				self?.invalidateIntrinsicContentSize()
				self?.placeRows()
			}
		}
	}

	required init?(coder: NSCoder) { nil }

	override var isFlipped: Bool { true }

	override var intrinsicContentSize: NSSize {
		NSSize(
			width: NSView.noIntrinsicMetric,
			height: rows.filter { !$0.isHidden }.reduce(0) { $0 + $1.intrinsicContentSize.height })
	}

	override func setFrameSize(_ newSize: NSSize) {
		super.setFrameSize(newSize)
		placeRows()
	}

	private func placeRows() {
		var y: CGFloat = 0
		for (row, slot) in zip(rows, slots) {
			// A hidden row's slot collapses, but the row keeps its own size: squeezing it to
			// zero breaks its padding constraints. Its width is fixed, so it never starts at 0.
			let size = row.intrinsicContentSize
			slot.frame = NSRect(x: 0, y: y, width: size.width, height: row.isHidden ? 0 : size.height)
			row.frame = NSRect(origin: .zero, size: size)
			if !row.isHidden { y += size.height }
		}
	}
}
