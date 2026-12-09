import AppKit
import Testing
@testable import scrobble_up

@MainActor struct SettingsWindowTests {
	private func sidebar(in view: NSView) -> NSTableView? {
		(view as? NSTableView) ?? view.subviews.lazy.compactMap(sidebar(in:)).first
	}

	@Test func showPaneSelectsItAfterAClick() async throws {
		let controller = SettingsWindowController()
		defer { controller.close() }
		controller.show()
		try await Task.sleep(for: .milliseconds(500))
		let table = try #require(sidebar(in: controller.window!.contentView!.superview!))

		table.selectRowIndexes([1], byExtendingSelection: false)  // as a click would
		try await Task.sleep(for: .milliseconds(200))

		controller.show(pane: .lastfm)
		try await Task.sleep(for: .milliseconds(200))
		#expect(table.selectedRow == SettingsPane.allCases.firstIndex(of: .lastfm))
	}
}
