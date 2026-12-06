//
//  OnboardingView.swift
//  scrobble.up
//
//  Created by Liam Smith-Gales on 1/2/26.
//

import CoreServices
import SwiftUI

struct OnboardingView: View {
	var onFinish: () -> Void

	enum Step: Int, CaseIterable {
		case welcome, permissions, nowPlaying, lastFm, lastFmSetup, listenBrainz, done
	}

	@State private var step: Step
	@State private var forward = true

	init(startAt step: Step = .welcome, onFinish: @escaping () -> Void) {
		_step = State(initialValue: step)
		self.onFinish = onFinish
	}

	var body: some View {
		VStack(spacing: 0) {
			ZStack {
				slide(step)
					.id(step)
					.transition(
						.asymmetric(
							insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
							removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
						))
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity)
			.clipped()

			PageDots(count: Step.allCases.count, current: step.rawValue)
				.padding(.bottom, 24)
		}
		.frame(width: 520, height: 680)
		.background(.background)
	}

	@ViewBuilder
	private func slide(_ step: Step) -> some View {
		switch step {
		case .welcome: WelcomeSlide { go(.permissions) }
		case .permissions: PermissionsSlide { go(.nowPlaying) }
		case .nowPlaying: NowPlayingSlide { go(.lastFm) }
		case .lastFm: LastFmSlide(onSetUp: { go(.lastFmSetup) }, onNext: { go(.listenBrainz) })
		case .lastFmSetup: LastFmSetupSlide(onBack: { go(.lastFm) }, onConnected: { go(.listenBrainz) })
		case .listenBrainz: ListenBrainzSlide { go(.done) }
		case .done: DoneSlide(onFinish: onFinish)
		}
	}

	private func go(_ next: Step) {
		forward = next.rawValue > step.rawValue
		withAnimation(.smooth(duration: 0.35)) { step = next }
	}
}

// MARK: - Slides

private struct WelcomeSlide: View {
	var onNext: () -> Void

	var body: some View {
		SlideLayout(
			title: "Welcome to scrobble.up",
			message:
				"scrobble.up lives in your menu bar and records every song you play to Last.fm and ListenBrainz."
		) {
			Image(nsImage: NSApp.applicationIconImage)
				.resizable()
				.frame(width: 128, height: 128)
		} actions: {
			Button("Get Started", action: onNext)
				.buttonStyle(.onboardingPrimary)
		}
	}
}

private struct PermissionsSlide: View {
	var onNext: () -> Void

	@State private var spotify: AutomationStatus = .notAsked
	@State private var isAsking = false

	var body: some View {
		SlideLayout(
			title: "See what's playing",
			message:
				"Apple Music works on its own. To read Spotify, macOS will ask you to let scrobble.up control it. Choose Allow when it appears."
		) {
			Card {
				VStack(spacing: 16) {
					PlayerRow(symbol: "Apple.Music.icon", name: "Apple Music") {
						StatusLabel(text: "Ready", symbol: "checkmark.circle.fill", color: .green)
					}
					Divider()
					PlayerRow(symbol: "Spotify.logo", name: "Spotify") {
						switch spotify {
						case .allowed:
							StatusLabel(text: "Allowed", symbol: "checkmark.circle.fill", color: .green)
						case .denied:
							Button("Open Settings…") {
								NSWorkspace.shared.open(
									URL(
										string:
											"x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
									)!)
							}
						case .notRunning:
							StatusLabel(text: "Asked on first play", symbol: "clock", color: .secondary)
						case .notAsked:
							StatusLabel(text: "Not allowed yet", symbol: "circle.dashed", color: .secondary)
						}
					}
				}
			}
			.frame(width: 380)
		} actions: {
			Button(spotify == .notAsked ? "Allow & Continue" : "Continue", action: allowAndContinue)
				.buttonStyle(.onboardingPrimary)
				.disabled(isAsking)
		}
		.task { spotify = await AutomationStatus.check("com.spotify.client", ask: false) }
	}

	private func allowAndContinue() {
		guard spotify == .notAsked else { return onNext() }
		isAsking = true
		Task {
			spotify = await AutomationStatus.check("com.spotify.client", ask: true)
			isAsking = false
			if spotify != .denied { onNext() }  // on denial, stay so they can open Settings
		}
	}
}

private struct NowPlayingSlide: View {
	var onNext: () -> Void

	@ObservedObject private var appState: AppState = .shared

	private var hasTrack: Bool { appState.currentTrack.title != "-" }

	var body: some View {
		SlideLayout(
			title: hasTrack ? "There it is." : "Play something",
			message: hasTrack
				? "That's your music, read live from your Mac."
				: "Start a song in Apple Music or Spotify and it will show up here."
		) {
			Card {
				VStack(spacing: 12) {
					HStack(spacing: 6) {
						Circle()
							.fill(hasTrack ? Color.green : Color.secondary)
							.frame(width: 7, height: 7)
						Text(hasTrack ? "CURRENT TRACK" : "WAITING FOR MUSIC")
							.font(.caption.weight(.semibold))
							.tracking(1)
							.foregroundStyle(.secondary)
					}

					Group {
						if let image = appState.currentTrack.image, hasTrack {
							Image(nsImage: image).resizable().scaledToFill()
						} else {
							Image(systemName: "music.note")
								.font(.system(size: 64))
								.foregroundStyle(.tertiary)
								.frame(maxWidth: .infinity, maxHeight: .infinity)
								.background(.quaternary)
						}
					}
					.frame(width: 200, height: 200)
					.clipShape(RoundedRectangle(cornerRadius: 14))

					VStack(spacing: 2) {
						Text(hasTrack ? appState.currentTrack.title : "Nothing playing")
							.font(.title3.weight(.semibold))
						Text(hasTrack ? appState.currentTrack.artist : " ")
							.foregroundStyle(.secondary)
					}
					.lineLimit(1)
				}
				.frame(width: 340)
			}
		} actions: {
			Button("Continue", action: onNext)
				.buttonStyle(.onboardingPrimary)
		}
		.animation(.smooth, value: hasTrack)
	}
}

private struct LastFmSlide: View {
	var onSetUp: () -> Void
	var onNext: () -> Void

	@ObservedObject private var lastFm: LastFmManager = .shared

	var body: some View {
		SlideLayout(
			title: "Connect Last.fm",
			message: lastFm.username.map { "Signed in as \($0)." }
				?? "Scrobble your listening history and see your stats. This step is optional."
		) {
			ServiceLogo(symbol: "LastFm.logo", color: .red)
		} actions: {
			if lastFm.username != nil {
				Button("Continue", action: onNext)
					.buttonStyle(.onboardingPrimary)
			} else {
				VStack(spacing: 16) {
					Label(
						"Last.fm now requires your own API account, which needs a Last.fm Pro subscription.",
						systemImage: "info.circle"
					)
					.font(.callout)
					.foregroundStyle(.secondary)
					.frame(width: 360)
					.fixedSize(horizontal: false, vertical: true)

					Button("Set Up Last.fm", action: onSetUp)
						.buttonStyle(.onboardingPrimary)
						.tint(.red)
					Button("Skip for Now", action: onNext)
						.buttonStyle(.onboardingSecondary)
				}
			}
		}
	}
}

private struct LastFmSetupSlide: View {
	var onBack: () -> Void
	var onConnected: () -> Void

	@ObservedObject private var lastFm: LastFmManager = .shared

	var body: some View {
		VStack(spacing: 20) {
			HStack {
				Button(action: onBack) {
					Label("Back", systemImage: "chevron.left")
				}
				.buttonStyle(.plain)
				.foregroundStyle(.secondary)
				Spacer()
			}

			Text("Create your API account")
				.font(.system(size: 28, weight: .bold))

			Card {
				VStack(alignment: .leading, spacing: 14) {
					SetupStep(number: 1) {
						VStack(alignment: .leading, spacing: 6) {
							Text("Open the Last.fm API page (needs Last.fm Pro).")
							Link("last.fm/api/account/create", destination: LastFmConnectForm.createAccountURL)
						}
					}
					SetupStep(number: 2) {
						Text("Name the app anything, like scrobble.up. Leave Callback URL empty.")
					}
					SetupStep(number: 3) {
						Text("Paste the API key and shared secret below.")
					}
				}
				.frame(width: 380, alignment: .leading)
			}

			LastFmConnectForm()
				.buttonStyle(.onboardingPrimary)
				.tint(.red)
				.frame(width: 360)

			Spacer(minLength: 0)
		}
		.padding(.horizontal, 40)
		.padding(.top, 36)
		.onChange(of: lastFm.username) { _, name in
			if name != nil { onConnected() }
		}
	}
}

private struct ListenBrainzSlide: View {
	var onNext: () -> Void

	@ObservedObject private var listenBrainz: ListenBrainzManager = .shared
	@State private var token = ""
	@State private var isConnecting = false
	@State private var errorMessage: String?

	var body: some View {
		SlideLayout(
			title: "Connect ListenBrainz",
			message: listenBrainz.username.map { "Signed in as \($0)." }
				?? "A free, open source home for your listening history. This step is optional."
		) {
			ServiceLogo(symbol: "ListenBrainz.logo", color: .orange)
		} actions: {
			if listenBrainz.username != nil {
				Button("Continue", action: onNext)
					.buttonStyle(.onboardingPrimary)
			} else {
				VStack(spacing: 12) {
					SecureField("User token", text: $token)
						.textFieldStyle(.roundedBorder)
						.frame(width: 360)
					Link("Find your token in ListenBrainz settings", destination: URL(string: "https://listenbrainz.org/settings/")!)
						.font(.callout)
					if let errorMessage {
						Text(errorMessage).font(.callout).foregroundStyle(.red)
					}
					Button("Connect", action: connect)
						.buttonStyle(.onboardingPrimary)
						.tint(.orange)
						.disabled(token.isEmpty || isConnecting)
					Button("Skip for Now", action: onNext)
						.buttonStyle(.onboardingSecondary)
				}
			}
		}
	}

	private func connect() {
		isConnecting = true
		errorMessage = nil
		Task {
			do {
				let username = try await listenBrainz.validateToken(token)
				listenBrainz.configure(token: token, username: username)
				onNext()
			} catch {
				errorMessage = error.localizedDescription
			}
			isConnecting = false
		}
	}
}

private struct DoneSlide: View {
	var onFinish: () -> Void

	@ObservedObject private var lastFm: LastFmManager = .shared
	@ObservedObject private var listenBrainz: ListenBrainzManager = .shared

	var body: some View {
		SlideLayout(
			title: "You're all set",
			message: "Find scrobble.up in your menu bar. You can change any of this later in Settings."
		) {
			VStack(spacing: 24) {
				Image(systemName: "checkmark.circle.fill")
					.font(.system(size: 88))
					.foregroundStyle(.green)

				Card {
					VStack(spacing: 12) {
						ServiceStatusRow(name: "Last.fm", username: lastFm.username)
						Divider()
						ServiceStatusRow(name: "ListenBrainz", username: listenBrainz.username)
					}
					.frame(width: 320)
				}
			}
		} actions: {
			Button("Finish", action: onFinish)
				.buttonStyle(.onboardingPrimary)
		}
	}
}

// MARK: - Building Blocks

/// Hero on top, title and message, then the actions pinned near the bottom.
private struct SlideLayout<Hero: View, Actions: View>: View {
	let title: String
	let message: String
	@ViewBuilder var hero: Hero
	@ViewBuilder var actions: Actions

	var body: some View {
		VStack(spacing: 0) {
			Spacer(minLength: 32)
			hero
			VStack(spacing: 10) {
				Text(title)
					.font(.system(size: 28, weight: .bold))
				Text(message)
					.font(.title3)
					.foregroundStyle(.secondary)
					.multilineTextAlignment(.center)
					.fixedSize(horizontal: false, vertical: true)
			}
			.padding(.top, 28)
			.frame(maxWidth: 420)
			Spacer(minLength: 24)
			actions
		}
		.padding(.horizontal, 40)
		.padding(.bottom, 16)
	}
}

private struct Card<Content: View>: View {
	@ViewBuilder var content: Content

	var body: some View {
		content
			.padding(20)
			.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
			.overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.separator))
	}
}

private struct ServiceLogo: View {
	let symbol: String
	let color: Color

	var body: some View {
		Image(symbol)
			.font(.system(size: 56))
			.foregroundStyle(.white)
			.frame(width: 120, height: 120)
			.background(color.gradient, in: RoundedRectangle(cornerRadius: 28))
			.shadow(color: color.opacity(0.4), radius: 24)
	}
}

private struct PlayerRow<Status: View>: View {
	let symbol: String
	let name: String
	@ViewBuilder var status: Status

	var body: some View {
		HStack {
			Image(symbol).font(.title2).frame(width: 32)
			Text(name).font(.headline)
			Spacer()
			status
		}
	}
}

private struct StatusLabel: View {
	let text: String
	let symbol: String
	let color: Color

	var body: some View {
		Label(text, systemImage: symbol)
			.foregroundStyle(color)
	}
}

private struct ServiceStatusRow: View {
	let name: String
	let username: String?

	var body: some View {
		HStack {
			Text(name).font(.headline)
			Spacer()
			if let username {
				StatusLabel(text: username, symbol: "checkmark.circle.fill", color: .green)
			} else {
				Text("Not connected").foregroundStyle(.secondary)
			}
		}
	}
}

private struct SetupStep<Content: View>: View {
	let number: Int
	@ViewBuilder var content: Content

	var body: some View {
		HStack(alignment: .firstTextBaseline, spacing: 12) {
			Text("\(number)")
				.font(.callout.weight(.bold))
				.foregroundStyle(.white)
				.frame(width: 24, height: 24)
				.background(Circle().fill(.red))
			content
				.fixedSize(horizontal: false, vertical: true)
		}
	}
}

private struct PageDots: View {
	let count: Int
	let current: Int

	var body: some View {
		HStack(spacing: 8) {
			ForEach(0..<count, id: \.self) { index in
				Capsule()
					.fill(index == current ? Color.secondary : Color.secondary.opacity(0.35))
					.frame(width: index == current ? 32 : 8, height: 8)
			}
		}
		.animation(.smooth, value: current)
		.accessibilityElement()
		.accessibilityLabel("Step \(current + 1) of \(count)")
	}
}

// MARK: - Button Styles

private struct OnboardingPrimaryButtonStyle: ButtonStyle {
	@Environment(\.isEnabled) private var isEnabled

	func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.font(.title3.weight(.semibold))
			.foregroundStyle(.white)
			.frame(width: 300, height: 52)
			.background(Capsule().fill(.tint))
			.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
			.contentShape(Capsule())
	}
}

private struct OnboardingSecondaryButtonStyle: ButtonStyle {
	func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.font(.title3.weight(.medium))
			.foregroundStyle(.secondary)
			.frame(width: 300, height: 52)
			.overlay(Capsule().strokeBorder(.separator, lineWidth: 1.5))
			.opacity(configuration.isPressed ? 0.7 : 1)
			.contentShape(Capsule())
	}
}

extension ButtonStyle where Self == OnboardingPrimaryButtonStyle {
	fileprivate static var onboardingPrimary: Self { .init() }
}

extension ButtonStyle where Self == OnboardingSecondaryButtonStyle {
	fileprivate static var onboardingSecondary: Self { .init() }
}

// MARK: - Automation Permission

/// Whether macOS lets this app send Apple Events to another app (System Settings › Automation).
private enum AutomationStatus {
	case allowed, denied, notAsked, notRunning

	/// With `ask`, shows the macOS prompt if the user hasn't decided yet. Runs off the main
	/// thread because the call blocks while the prompt is open.
	static func check(_ bundleID: String, ask: Bool) async -> AutomationStatus {
		await Task.detached {
			var target = AEAddressDesc()
			let id = Array(bundleID.utf8)
			AECreateDesc(typeApplicationBundleID, id, id.count, &target)
			defer { AEDisposeDesc(&target) }

			switch AEDeterminePermissionToAutomateTarget(&target, typeWildCard, typeWildCard, ask) {
			case noErr: return .allowed
			case OSStatus(errAEEventNotPermitted): return .denied
			case OSStatus(procNotFound): return .notRunning
			default: return .notAsked  // errAEEventWouldRequireUserConsent
			}
		}.value
	}
}

#Preview("Welcome") { OnboardingView(onFinish: {}) }
#Preview("Permissions") { OnboardingView(startAt: .permissions, onFinish: {}) }
#Preview("Now Playing") { OnboardingView(startAt: .nowPlaying, onFinish: {}) }
#Preview("Last.fm") { OnboardingView(startAt: .lastFm, onFinish: {}) }
#Preview("Last.fm Setup") { OnboardingView(startAt: .lastFmSetup, onFinish: {}) }
#Preview("ListenBrainz") { OnboardingView(startAt: .listenBrainz, onFinish: {}) }
#Preview("Done") { OnboardingView(startAt: .done, onFinish: {}) }
