//
//  RadioPanel.swift
//  Meshtastic
//

import SwiftUI

/// The lit display at the top of Radio: which radio is connected and how it's doing. Dark in
/// both themes, like the screen on the radio it stands for.
struct RadioPanel: View {
	struct Status: Equatable {
		var isLive = false
		var text: String
		/// 0 to 1 while the node list loads.
		var progress: Double?
		var isBusy = false
	}

	struct Reading: Identifiable, Equatable {
		let id: String
		let title: String
		let value: String
	}

	let shortName: String?
	let longName: String?
	let status: Status
	let battery: Int32?
	let readings: [Reading]
	@Environment(\.dynamicTypeSize) private var typeSize

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			if let shortName {
				VStack(alignment: .leading, spacing: 2) {
					Text(shortName.addingVariationSelectors)
						.font(.alt(.largeTitle, weight: .semibold))
						.foregroundStyle(AltColor.displayText)
					if let longName {
						Text(longName.addingVariationSelectors)
							.font(.alt(.subheadline))
							.foregroundStyle(AltColor.displayText)
					}
				}
			}
			HStack(spacing: 8) {
				if status.isBusy {
					ProgressView().tint(AltColor.displayText)
				} else {
					Circle()
						.strokeBorder(status.isLive ? AltColor.displayLive : AltColor.displayTextSecondary, lineWidth: status.isLive ? 5 : 1.5)
						.frame(width: 10, height: 10)
				}
				Text(status.text)
					.font(.alt(.subheadline, weight: .medium))
					.foregroundStyle(status.isLive ? AltColor.displayLive : AltColor.displayTextSecondary)
			}
			if let progress = status.progress {
				MeterView(level: progress, segments: 24, color: AltColor.displayText, offColor: AltColor.displayLine, segmentWidth: 6)
			}
			if battery != nil || !readings.isEmpty {
				AltColor.displayLine.frame(height: 1)
				VStack(alignment: .leading, spacing: 8) {
					if let battery, battery > 0 {
						line(String(localized: "Battery")) {
							BatteryReadout(level: battery, color: AltColor.displayText, offColor: AltColor.displayLine)
						}
					}
					ForEach(readings) { reading in
						line(reading.title) { Text(reading.value.addingVariationSelectors) }
					}
					if status.isLive {
						line(String(localized: "Packets", comment: "Radio display: how many packets went to and came from the radio")) { TrafficReadout() }
					}
				}
				.font(.alt(.footnote))
			}
		}
		.padding(18)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(AltColor.displayBackground, in: RoundedRectangle(cornerRadius: 8))
		.overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(AltColor.displayLine))
	}

	private func line<Content: View>(_ title: String, @ViewBuilder value: () -> Content) -> some View {
		let layout = typeSize.isAccessibilitySize
			? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
			: AnyLayout(HStackLayout(spacing: 12))
		return layout {
			Text(title)
				.foregroundStyle(AltColor.displayTextSecondary)
				.frame(maxWidth: typeSize.isAccessibilitySize ? nil : 92, alignment: .leading)
			value()
				.foregroundStyle(AltColor.displayText)
				.fixedSize(horizontal: false, vertical: true)
		}
		.accessibilityElement(children: .combine)
	}
}

/// Packets sent to and received from the radio since it connected. An arrow lights when its count moves.
private struct TrafficReadout: View {
	@EnvironmentObject private var accessoryManager: AccessoryManager

	var body: some View {
		// The counts aren't published, since they change many times a second.
		TimelineView(.periodic(from: .now, by: 1)) { _ in
			HStack(spacing: 14) {
				Count(symbol: "arrow.up", count: accessoryManager.packetsSent)
					.accessibilityLabel(String(localized: "\(accessoryManager.packetsSent) sent", comment: "VoiceOver: packets sent to the radio"))
				Count(symbol: "arrow.down", count: accessoryManager.packetsReceived)
					.accessibilityLabel(String(localized: "\(accessoryManager.packetsReceived) received", comment: "VoiceOver: packets received from the radio"))
			}
		}
	}

	private struct Count: View {
		let symbol: String
		let count: Int
		@State private var isLit = false

		var body: some View {
			HStack(spacing: 4) {
				Image(systemName: symbol)
					.foregroundStyle(isLit ? AltColor.displayLive : AltColor.displayTextSecondary)
				Text(count, format: .number)
			}
			.accessibilityElement(children: .ignore)
			.task(id: count) {
				guard count > 0 else { return }
				isLit = true
				try? await Task.sleep(for: .milliseconds(400))
				isLit = false
			}
		}
	}
}
