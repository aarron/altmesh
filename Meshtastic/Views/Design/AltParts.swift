//
//  AltParts.swift
//  Meshtastic
//

import SwiftUI

// MARK: - Key

/// A button like a hardware key: a lower edge that flattens when pressed.
struct KeyButtonStyle: ButtonStyle {
	var isSelected = false
	@Environment(\.isEnabled) private var isEnabled
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	func makeBody(configuration: Configuration) -> some View {
		let depth: CGFloat = configuration.isPressed ? 0 : 3
		let shape = RoundedRectangle(cornerRadius: 6)
		configuration.label
			.font(.alt(.subheadline, weight: .medium))
			.foregroundStyle(isSelected ? AltColor.onAccent : AltColor.text)
			.padding(.horizontal, 12)
			.padding(.vertical, 10)
			.frame(minWidth: 44, minHeight: 44)
			.background(isSelected ? AltColor.accent : AltColor.key, in: shape)
			.overlay(shape.strokeBorder(AltColor.line))
			.offset(y: configuration.isPressed ? 3 : 0)
			.background(shape.fill(AltColor.line).offset(y: 3))
			.padding(.bottom, 3)
			.contentShape(shape)
			.opacity(isEnabled ? 1 : 0.45)
			.animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: depth)
	}
}

// MARK: - Tag

/// A node's short name, or a channel's number, in a box.
struct TagView: View {
	let text: String
	var isSelected = false
	@ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 54
	@ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 36

	var body: some View {
		Text(text.addingVariationSelectors)
			.font(.alt(.subheadline, weight: .semibold))
			.lineLimit(1)
			.minimumScaleFactor(0.6)
			.foregroundStyle(isSelected ? AltColor.accent : AltColor.text)
			.padding(.horizontal, 4)
			.frame(width: min(width, 84), height: min(height, 60))
			.background(AltColor.surface, in: RoundedRectangle(cornerRadius: 4))
			.overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(isSelected ? AltColor.accent : AltColor.line))
	}
}

/// A node on the map: its tag, with a dot while it has been heard from recently.
struct MapTagView: View {
	let text: String
	let isOnline: Bool

	var body: some View {
		let shape = RoundedRectangle(cornerRadius: 4)
		Text(text.addingVariationSelectors)
			.font(.system(size: 13, weight: .semibold, design: .monospaced))
			.lineLimit(1)
			.foregroundStyle(isOnline ? AltColor.text : AltColor.textSecondary)
			.padding(.horizontal, 6)
			.frame(minWidth: 34, minHeight: 26)
			.background(AltColor.surface, in: shape)
			.overlay(shape.strokeBorder(isOnline ? AltColor.text : AltColor.line))
			.overlay(alignment: .topTrailing) {
				if isOnline {
					Circle()
						.fill(AltColor.live)
						.stroke(AltColor.surface, lineWidth: 1.5)
						.frame(width: 9, height: 9)
						.offset(x: 3, y: -3)
				}
			}
			.padding(4)
	}
}

// MARK: - Meter

/// Segments for a value with a real maximum. Decorative: the number is always beside it.
struct MeterView: View {
	/// 0 to 1.
	let level: Double
	var segments = 5
	var color: Color = AltColor.live
	var offColor: Color = AltColor.line
	var segmentWidth: CGFloat = 4
	var height: CGFloat = 12

	static func litSegments(level: Double, of segments: Int) -> Int {
		guard level.isFinite, level > 0 else { return 0 }
		return min(segments, max(1, Int((level * Double(segments)).rounded())))
	}

	var body: some View {
		let lit = Self.litSegments(level: level, of: segments)
		HStack(spacing: 2) {
			ForEach(0..<segments, id: \.self) { index in
				Rectangle()
					.fill(index < lit ? color : offColor)
					.frame(width: segmentWidth, height: height)
			}
		}
		.accessibilityHidden(true)
	}
}

// MARK: - Segmented keys

/// A choice between a few views or filters, as a row of keys.
struct KeySwitch<Value: Hashable>: View {
	let options: [(value: Value, title: LocalizedStringKey)]
	@Binding var selection: Value

	var body: some View {
		HStack(spacing: 0) {
			ForEach(options, id: \.value) { option in
				let isSelected = option.value == selection
				Button {
					selection = option.value
				} label: {
					Text(option.title)
						.font(.alt(.subheadline, weight: .medium))
						.lineLimit(1)
						.fixedSize()
						.foregroundStyle(isSelected ? AltColor.onAccent : AltColor.text)
						.padding(.horizontal, 14)
						.frame(minHeight: 32)
						.background(isSelected ? AltColor.accent : .clear, in: RoundedRectangle(cornerRadius: 4))
						.padding(2)
						.frame(minHeight: 44)
						.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.accessibilityAddTraits(isSelected ? .isSelected : [])
			}
		}
		.background { RoundedRectangle(cornerRadius: 6).fill(AltColor.key).padding(.vertical, 4) }
		// Past this the switch is wider than the bar it sits in.
		.dynamicTypeSize(...DynamicTypeSize.xxLarge)
	}
}

// MARK: - Age

/// How long ago something happened, as short as it can be: "now", "4 min", "3 hr", "2 days".
enum ShortAge {
	static func text(since date: Date, now: Date = .now) -> String {
		let seconds = now.timeIntervalSince(date)
		guard seconds >= 60 else { return String(localized: "now", comment: "Age of something that just happened") }
		return Duration.seconds(seconds).formatted(.units(
			allowed: [.weeks, .days, .hours, .minutes],
			width: .abbreviated,
			maximumUnitCount: 1,
			fractionalPart: .hide(rounded: .down)
		))
	}
}
