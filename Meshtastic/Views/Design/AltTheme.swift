//
//  AltTheme.swift
//  Meshtastic
//

import SwiftUI
import UIKit

/// AltMesh's colors. The roles and their contrast are described in design/DESIGN-SYSTEM.md.
enum AltColor {
	static let background = pair(light: 0xE6E0D2, dark: 0x121410)
	static let surface = pair(light: 0xEFEADF, dark: 0x1B1E18)
	static let key = pair(light: 0xD9D2C1, dark: 0x262A22)
	static let line = pair(light: 0xBFB7A3, dark: 0x383D32)
	static let text = pair(light: 0x23241C, dark: 0xECEAE0)
	static let textSecondary = pair(light: 0x5C5A4B, dark: 0xA9AC9C)
	static let accent = pair(light: 0x8A4B0C, dark: 0xE59C42)
	static let onAccent = pair(light: 0xFFF6E6, dark: 0x1A1305)
	static let live = pair(light: 0x345A1E, dark: 0x8CB86C)
	static let fault = pair(light: 0x98301A, dark: 0xEA7A5C)
	static let selected = pair(light: 0xECD9B8, dark: 0x30281A)

	/// The lit panel on Radio stays dark in both themes.
	static let displayBackground = Color(uiColor: UIColor(rgb: 0x121410))
	static let displayText = Color(uiColor: UIColor(rgb: 0xE59C42))
	static let displayTextSecondary = Color(uiColor: UIColor(rgb: 0xA9AC9C))
	static let displayLive = Color(uiColor: UIColor(rgb: 0x8CB86C))
	static let displayLine = Color(uiColor: UIColor(rgb: 0x383D32))

	private static func pair(light: UInt32, dark: UInt32) -> Color {
		Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light) })
	}
}

private extension UIColor {
	convenience init(rgb: UInt32) {
		self.init(
			red: CGFloat(rgb >> 16 & 0xFF) / 255,
			green: CGFloat(rgb >> 8 & 0xFF) / 255,
			blue: CGFloat(rgb & 0xFF) / 255,
			alpha: 1
		)
	}
}

extension Font {
	/// Titles, names, labels and numbers. Message text stays in the system font.
	static func alt(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
		.system(style, design: .monospaced, weight: weight)
	}
}

/// Bar titles in the app's type. Bars have no SwiftUI font setting.
enum AltAppearance {
	@MainActor static func apply() {
		let bar = UINavigationBar.appearance()
		bar.titleTextAttributes = [.font: font(.headline, weight: .semibold)]
		bar.largeTitleTextAttributes = [.font: font(.title1, weight: .semibold)]
	}

	private static func font(_ style: UIFont.TextStyle, weight: UIFont.Weight) -> UIFont {
		let size = UIFont.preferredFont(forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)).pointSize
		return UIFontMetrics(forTextStyle: style).scaledFont(for: .monospacedSystemFont(ofSize: size, weight: weight), maximumPointSize: size * 1.5)
	}
}

extension View {
	/// The app's background behind a list, in place of the system's grays.
	func altScreen() -> some View {
		scrollContentBackground(.hidden)
			.background(AltColor.background.ignoresSafeArea())
	}
}

/// A list with the app's background and rows. Use in place of `List`.
struct AltList<Content: View>: View {
	@ViewBuilder let content: () -> Content

	var body: some View {
		List { AltRows(content: content) }.altScreen()
	}
}

/// A form with the app's background and rows. Use in place of `Form`.
struct AltForm<Content: View>: View {
	@ViewBuilder let content: () -> Content

	var body: some View {
		Form { AltRows(content: content) }
			.altScreen()
			.font(.alt(.body))
			.navigationBarTitleDisplayMode(.inline)
	}
}

private struct AltRows<Content: View>: View {
	let content: () -> Content

	var body: some View {
		Group(content: content)
			.listRowBackground(AltColor.surface)
			.listRowSeparatorTint(AltColor.line)
	}
}
