//
//  LastFmConnectForm.swift
//  scrobble.up
//

import LastFM
import SwiftUI

/// API key and shared secret fields plus the browser sign-in. Used in onboarding and Settings.
/// The sign-in button takes its style from the caller's `.buttonStyle`.
struct LastFmConnectForm: View {
	@ObservedObject private var lastFm: LastFmManager = .shared

	@State private var apiKey = ""
	@State private var apiSecret = ""
	@State private var signIn: Task<Void, Never>?
	@State private var errorMessage: String?

	static let createAccountURL = URL(string: "https://www.last.fm/api/account/create")!

	private var credentialsLookValid: Bool {
		Self.looksLikeKey(apiKey) && Self.looksLikeKey(apiSecret)
	}

	var body: some View {
		VStack(spacing: 12) {
			TextField("API key", text: $apiKey)
				.textFieldStyle(.roundedBorder)
				.disabled(signIn != nil)

			SecureField("Shared secret", text: $apiSecret)
				.textFieldStyle(.roundedBorder)
				.disabled(signIn != nil)

			if signIn != nil {
				HStack(spacing: 8) {
					ProgressView().controlSize(.small)
					Text("Approve scrobble.up in your browser…")
						.foregroundStyle(.secondary)
				}
				.padding(.top, 4)

				Button("Cancel") {
					signIn?.cancel()
					signIn = nil
				}
				.buttonStyle(.link)
			} else if credentialsLookValid {
				Button(action: start) {
					Text("Sign In with Last.fm")
				}
				.transition(.opacity.combined(with: .scale(scale: 0.95)))
			}

			if let errorMessage {
				Text(errorMessage)
					.font(.callout)
					.foregroundStyle(.red)
					.multilineTextAlignment(.center)
					.fixedSize(horizontal: false, vertical: true)
			}
		}
		.animation(.smooth(duration: 0.25), value: credentialsLookValid)
		.animation(.smooth(duration: 0.25), value: signIn != nil)
		.onAppear {
			if apiKey.isEmpty, let saved = lastFm.savedCredentials() {
				apiKey = saved.apiKey
				apiSecret = saved.apiSecret
			}
		}
		.onDisappear { signIn?.cancel() }
	}

	/// Last.fm API keys and shared secrets are 32 hex characters.
	static func looksLikeKey(_ text: String) -> Bool {
		text.trimmingCharacters(in: .whitespacesAndNewlines)
			.range(of: "^[0-9a-fA-F]{32}$", options: .regularExpression) != nil
	}

	private func start() {
		errorMessage = nil
		let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
		let secret = apiSecret.trimmingCharacters(in: .whitespacesAndNewlines)

		signIn = Task {
			do {
				try await lastFm.signIn(apiKey: key, apiSecret: secret)
			} catch {
				if !Task.isCancelled { errorMessage = Self.message(for: error) }
			}
			signIn = nil
		}
	}

	private static func message(for error: Error) -> String {
		guard case LastFMError.LastFMServiceError(let type, _) = error else {
			return error.localizedDescription
		}
		switch type {
		case .InvalidAPIKey: return "Last.fm doesn't recognize this API key."
		case .InvalidMethodSignature: return "The shared secret doesn't match this API key."
		case .SuspendedAPIKey: return "Last.fm has suspended this API key."
		case .UnauthorizedTokn: return "Sign-in timed out before it was approved. Try again."
		default: return error.localizedDescription
		}
	}
}
