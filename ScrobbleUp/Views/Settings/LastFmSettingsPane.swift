//
//  LastFmSettingsPane.swift
//  ScrobbleUp
//
//  Created by Liam Smith-Gales on 12/23/25.
//

import Combine
import LastFM
import SwiftUI

struct LastFmSettingsPane: View {
	@ObservedObject private var lastFm: LastFmManager = .shared

	var body: some View {

		if (lastFm.username) != nil {
			LastFmProfileView(lastFm: lastFm)
		} else {
			LastFmSignInView(lastFm: lastFm)
		}

	}
}

// MARK: - Sign In View

struct LastFmSignInView: View {
	@ObservedObject var lastFm: LastFmManager

	var body: some View {
		HStack(alignment: .top, spacing: 24) {
			// Logo Panel
			VStack {
				Spacer()
				Image(nsImage: NSImage(named: "LastFm.logo.full")!)
					.resizable()
					.scaledToFit()
					.frame(width: 100)
					.foregroundStyle(.white)  // template logo; would draw black on the panel in light mode
					.padding(20)
			}
			.frame(width: 160, height: 220)
			.background(.black, in: RoundedRectangle(cornerRadius: 12))

			VStack(alignment: .leading, spacing: 20) {
				LastFmConnectForm()
					.buttonStyle(.borderedProminent)
					.tint(.red)
					.frame(width: 280)

				Divider()

				VStack(alignment: .leading, spacing: 8) {
					Text("Use your own Last.fm API account.")
						.font(.callout)

					Text(
						"Last.fm requires a Pro subscription to create one. Name the app anything and leave Callback URL empty, then paste the API key and shared secret above."
					)
					.font(.callout)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)

					Link("Create an API account", destination: LastFmConnectForm.createAccountURL)
						.font(.callout)
				}
				.frame(width: 280)
			}
		}
		.padding(24)
	}
}

// MARK: - Profile View

struct LastFmProfileView: View {
	@ObservedObject var lastFm: LastFmManager

	@State private var userInfo: UserInfo?
	@State private var isLoading: Bool = true
	@State private var profileImageURL: URL?

	@AppStorage(\.lastFmEnabled) private var lastFmEnabled
	@AppStorage(\.lastFmTopAlbumPeriod) private var topAlbumPeriod

	var body: some View {

		Form {
			Section {
				HStack(spacing: 16) {
					AsyncImage(url: userInfo?.image.medium) { phase in
						switch phase {
						case .empty:
							Circle()
								.fill(Color.secondary.opacity(0.3))
								.frame(width: 80, height: 80)
								.overlay {
									ProgressView()
								}
						case .success(let image):
							image
								.resizable()
								.aspectRatio(contentMode: .fill)
								.frame(width: 80, height: 80)
								.clipShape(Circle())
						case .failure:
							Circle()
								.fill(Color.secondary.opacity(0.3))
								.frame(width: 80, height: 80)
								.overlay {
									Image(systemName: "person.fill")
										.font(.largeTitle)
										.foregroundColor(.secondary)
								}
						@unknown default:
							Circle()
								.fill(Color.secondary.opacity(0.3))
								.frame(width: 80, height: 80)
						}
					}

					VStack(alignment: .leading, spacing: 8) {
						HStack {
							Text("Hello,")
								.font(.title2)
							Text(
								userInfo?.name ?? "Couldn't fetch username"
							)
							.font(.title2)
							.fontWeight(.bold)
						}

						HStack(spacing: 12) {
							Button("Profile...") {
								if let url = URL(
									string: userInfo?.url.absoluteString
										?? "https://www.last.fm/user/\(String(describing: lastFm.username))"
								) {
									NSWorkspace.shared.open(url)
								}
							}

							Button("Sign Out") {
								lastFm.signOut()
							}
						}
					}
					Spacer()
				}
			}
			Section("Settings") {
				Toggle("Enable Last.fm", isOn: $lastFmEnabled)

				Picker("Top album period", selection: $topAlbumPeriod) {
					Text("Overall").tag(TopAlbumPeriod.overall)
					Divider()
					Text("Week").tag(TopAlbumPeriod.week)
					Text("Month").tag(TopAlbumPeriod.month)
					Text("Quarter").tag(TopAlbumPeriod.quarter)
					Text("Half year").tag(TopAlbumPeriod.halfYear)
					Text("Year").tag(TopAlbumPeriod.year)
				}
			}
		}
		.formStyle(.grouped)
		.task {
			guard userInfo == nil else { return }
			let info = await lastFm.fetchUserInfo()
			self.userInfo = info
			self.isLoading = false
		}
	}
}

private struct LastFmImage: Codable {
	let text: String
	let size: String?

	enum CodingKeys: String, CodingKey {
		case text = "#text"
		case size
	}
}

#Preview {
	LastFmSettingsPane()
		.environmentObject(LastFmManager.shared)
}
