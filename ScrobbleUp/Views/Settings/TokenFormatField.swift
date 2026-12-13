//
//  TokenFormatField.swift
//  scrobble.up
//
//  A one-line text field where `{title}`, `{artist}` and `{album}` show as chips.
//

import AppKit
import SwiftUI

/// Lets buttons outside the field insert a chip at its cursor.
final class TokenFormatEditor {
	fileprivate weak var textView: TokenTextView?

	func insert(_ token: String) {
		guard let textView else { return }
		textView.insertText(
			TokenFormatField.attributed("{\(token)}"), replacementRange: textView.selectedRange())
	}
}

struct TokenFormatField: NSViewRepresentable {
	@Binding var format: String
	let editor: TokenFormatEditor

	static let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
	private static let textAttributes: [NSAttributedString.Key: Any] = [
		.font: font, .foregroundColor: NSColor.labelColor,
	]

	// MARK: - Format ⇄ chips

	static func attributed(_ format: String) -> NSAttributedString {
		let (literals, tokens) = StatusBarNowPlayingView.segments(format)
		let result = NSMutableAttributedString(string: literals[0], attributes: textAttributes)
		for (index, token) in tokens.enumerated() {
			let chip = NSMutableAttributedString(attachment: TokenAttachment(token: token))
			chip.addAttributes(textAttributes, range: NSRange(location: 0, length: chip.length))
			result.append(chip)
			result.append(NSAttributedString(string: literals[index + 1], attributes: textAttributes))
		}
		return result
	}

	static func format(of text: NSAttributedString) -> String {
		var format = ""
		text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) {
			value, range, _ in
			if let chip = value as? TokenAttachment {
				format += "{\(chip.token)}"
			} else {
				format += (text.string as NSString).substring(with: range)
					.replacingOccurrences(of: "\u{FFFC}", with: "")
			}
		}
		return format
	}

	// MARK: - View

	func makeCoordinator() -> Coordinator { Coordinator(format: $format) }

	func makeNSView(context: Context) -> NSScrollView {
		let textView = TokenTextView()
		let scrollView = NSScrollView()
		scrollView.drawsBackground = false
		scrollView.documentView = textView
		textView.delegate = context.coordinator
		textView.isRichText = false
		textView.allowsUndo = true
		textView.drawsBackground = false
		textView.font = Self.font
		textView.typingAttributes = Self.textAttributes
		textView.textContainerInset = NSSize(width: 2, height: 4)
		// One line that scrolls sideways instead of wrapping.
		textView.isHorizontallyResizable = true
		textView.isVerticallyResizable = false
		textView.autoresizingMask = [.width, .height]
		textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
		textView.textContainer?.widthTracksTextView = false
		textView.textContainer?.containerSize = NSSize(
			width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
		textView.textStorage?.setAttributedString(Self.attributed(format))
		editor.textView = textView
		return scrollView
	}

	func updateNSView(_ scrollView: NSScrollView, context: Context) {
		context.coordinator.format = $format
		guard let textView = scrollView.documentView as? TokenTextView,
			let storage = textView.textStorage, Self.format(of: storage) != format
		else { return }
		storage.setAttributedString(Self.attributed(format))
	}

	final class Coordinator: NSObject, NSTextViewDelegate {
		var format: Binding<String>
		init(format: Binding<String>) { self.format = format }

		func textDidChange(_ notification: Notification) {
			guard let textView = notification.object as? NSTextView,
				let storage = textView.textStorage
			else { return }
			let newFormat = TokenFormatField.format(of: storage)
			// Typed or pasted `{title}` text becomes a chip; the cursor keeps its place.
			let chips = StatusBarNowPlayingView.segments(newFormat).tokens.count
			var attachments = 0
			storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) {
				value, _, _ in if value is TokenAttachment { attachments += 1 }
			}
			if chips != attachments {
				let cursor = textView.selectedRange().location
				let prefix = TokenFormatField.format(
					of: storage.attributedSubstring(from: NSRange(location: 0, length: cursor)))
				storage.setAttributedString(TokenFormatField.attributed(newFormat))
				textView.setSelectedRange(
					NSRange(location: TokenFormatField.attributed(prefix).length, length: 0))
			}
			textView.typingAttributes = TokenFormatField.textAttributes
			format.wrappedValue = newFormat
		}

		func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
			switch selector {
			case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
				textView.window?.selectNextKeyView(nil)
				return true
			case #selector(NSResponder.insertBacktab(_:)):
				textView.window?.selectPreviousKeyView(nil)
				return true
			default:
				return false
			}
		}
	}
}

/// Copies, cuts and drags chips as their `{token}` text, which the field turns back into chips.
private final class TokenTextView: NSTextView {
	override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType])
		-> Bool
	{
		guard let storage = textStorage, selectedRange().length > 0 else { return false }
		pboard.clearContents()
		return pboard.setString(
			TokenFormatField.format(of: storage.attributedSubstring(from: selectedRange())),
			forType: .string)
	}
}

/// A rounded label for one token; the text view treats it as a single character.
private final class TokenAttachment: NSTextAttachment {
	let token: String

	init(token: String) {
		self.token = token
		super.init(data: nil, ofType: nil)
		let label = token.capitalized as NSString
		let attributes: [NSAttributedString.Key: Any] = [
			.font: TokenFormatField.font, .foregroundColor: NSColor.labelColor,
		]
		let textSize = label.size(withAttributes: attributes)
		let size = NSSize(width: ceil(textSize.width) + 12, height: ceil(textSize.height) + 2)
		// Drawn when shown, so it follows Light and Dark Mode.
		let image = NSImage(size: size, flipped: false) { rect in
			NSColor.controlAccentColor.withAlphaComponent(0.35).setFill()
			NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
			label.draw(at: NSPoint(x: 6, y: 1), withAttributes: attributes)
			return true
		}
		image.accessibilityDescription = token.capitalized
		self.image = image
		bounds = CGRect(origin: CGPoint(x: 0, y: TokenFormatField.font.descender - 1), size: size)
	}

	required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
