//
//  SettingsWindow.swift
//  scrobble.up
//

import AppKit
import Combine
import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
	case general, menuBar, widget, notifications, shortcuts, lastfm, listenbrainz, scrobbler

	var id: Self { self }

	var title: String {
		switch self {
		case .general: "General"
		case .menuBar: "Menu Bar"
		case .widget: "Widget"
		case .notifications: "Notifications"
		case .shortcuts: "Shortcuts"
		case .lastfm: "Last.fm"
		case .listenbrainz: "ListenBrainz"
		case .scrobbler: "Scrobbler"
		}
	}

	@ViewBuilder var icon: some View {
		switch self {
		case .general: Image(systemName: "gear")
		case .menuBar: Image(systemName: "menubar.rectangle")
		case .widget: Image(systemName: "widget.small")
		case .notifications: Image(systemName: "bell.badge.fill")
		case .shortcuts: Image(systemName: "keyboard")
		case .lastfm: Image("LastFm.logo").resizable().scaledToFit()
		case .listenbrainz: Image("ListenBrainz.logo").resizable().scaledToFit()
		case .scrobbler: Image(systemName: "waveform")
		}
	}

	@ViewBuilder var content: some View {
		switch self {
		case .general: GeneralSettingsPane()
		case .menuBar: MenuBarSettingsPane()
		case .widget: WidgetSettingsPane()
		case .notifications: NotificationsSettingsPane()
		case .shortcuts: ShortcutSettingsPane()
		case .lastfm: LastFmSettingsPane()
		case .listenbrainz: ListenBrainzSettingsPane()
		case .scrobbler: ScrobblerSettingsPane()
		}
	}
}

/// Which pane the Settings window shows; shared so `show(pane:)` can switch it.
final class SettingsSelection: ObservableObject {
	@Published var pane: SettingsPane = .general
}

struct SettingsView: View {
	let selection: SettingsSelection
	// The sidebar List writes its selection mid-update, so it gets local state rather than
	// the @Published value (which would warn "Publishing changes from within view updates").
	@State private var pane: SettingsPane = .general

	var body: some View {
		NavigationSplitView {
			List(SettingsPane.allCases, selection: $pane.optional) { pane in
				Label {
					Text(pane.title)
				} icon: {
					pane.icon.frame(width: 16, height: 16)
				}
				.tag(pane)
			}
			.navigationSplitViewColumnWidth(180)
			.toolbar(removing: .sidebarToggle)
		} detail: {
			pane.content
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
				.navigationTitle(pane.title)
		}
		.frame(minWidth: 680, minHeight: 460)
		.onReceive(selection.$pane) { pane = $0 }
	}
}

extension Binding where Value == SettingsPane {
	/// `List` selection wants an optional; ignore deselection so a pane is always shown.
	fileprivate var optional: Binding<SettingsPane?> {
		Binding<SettingsPane?>(get: { wrappedValue }, set: { if let new = $0 { wrappedValue = new } })
	}
}

final class SettingsWindowController: NSWindowController {
	private let selection = SettingsSelection()

	init() {
		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
			styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
			backing: .buffered,
			defer: false
		)
		window.contentViewController = NSHostingController(rootView: SettingsView(selection: selection))
		window.toolbarStyle = .unified
		window.toolbar = NSToolbar()  // gives the sidebar layout its full-height look
		window.setFrameAutosaveName("SettingsWindow")
		window.isReleasedWhenClosed = false
		window.center()
		super.init(window: window)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }

	func show(pane: SettingsPane? = nil) {
		if let pane { selection.pane = pane }
		showWindow(nil)
		NSApp.activate(ignoringOtherApps: true)
	}
}

#Preview {
	SettingsView(selection: SettingsSelection())
}
