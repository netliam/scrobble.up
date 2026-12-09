//
//  WidgetMotionArtwork.swift
//  scrobble.up
//
//  The moving cover drawn over an `artwork` node with `"motion": true`.
//

import AVFoundation
import SwiftUI

struct WidgetMotionArtworkView: View {
	let contentMode: ContentMode
	@EnvironmentObject private var context: WidgetContext
	@AppStorage(\.motionArtwork) private var enabled
	@State private var video: URL?
	@State private var ready = false

	/// Changes when the album or the setting does, restarting the lookup.
	private var lookupID: String {
		guard enabled, let album = context.album else { return "" }
		return "\(album.artist)\u{1F}\(album.title)"
	}

	var body: some View {
		ZStack {
			if let video {
				LoopingVideoView(
					url: video, fill: contentMode == .fill, isPlaying: context.isPlaying, ready: $ready)
			}
		}
		// The still cover shows until the first frame is ready, so there's no black flash.
		.opacity(ready ? 1 : 0)
		.animation(.easeInOut(duration: 0.4), value: ready)
		.allowsHitTesting(false)
		.task(id: lookupID) {
			ready = false
			video = nil
			guard enabled, let album = context.album else { return }
			video = await MotionArtworkService.shared.videoURL(artist: album.artist, album: album.title)
		}
	}
}

/// A muted, looping HLS video.
private struct LoopingVideoView: NSViewRepresentable {
	let url: URL
	let fill: Bool
	let isPlaying: Bool
	@Binding var ready: Bool

	func makeNSView(context: Context) -> PlayerView {
		let view = PlayerView()
		view.onReady = { ready = true }
		return view
	}

	func updateNSView(_ view: PlayerView, context: Context) {
		view.play(url)
		view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
		// Pause with the music; a frozen frame still looks like the cover.
		if isPlaying { view.player.play() } else { view.player.pause() }
	}

	static func dismantleNSView(_ view: PlayerView, coordinator: ()) {
		view.player.pause()
		view.player.removeAllItems()
	}

	final class PlayerView: NSView {
		let player = AVQueuePlayer()
		let playerLayer = AVPlayerLayer()
		var onReady: (() -> Void)?
		private var looper: AVPlayerLooper?
		private var url: URL?
		private var readyObservation: NSKeyValueObservation?

		init() {
			super.init(frame: .zero)
			player.isMuted = true
			player.preventsDisplaySleepDuringVideoPlayback = false
			playerLayer.player = player
			wantsLayer = true
			layer = playerLayer
			readyObservation = playerLayer.observe(\.isReadyForDisplay) { [weak self] layer, _ in
				guard layer.isReadyForDisplay else { return }
				DispatchQueue.main.async { self?.onReady?() }
			}
		}

		required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

		func play(_ url: URL) {
			guard url != self.url else { return }
			self.url = url
			looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
		}
	}
}
