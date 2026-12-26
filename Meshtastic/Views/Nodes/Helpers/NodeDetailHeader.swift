//
//  NodeDetailHeader.swift
//  Meshtastic
//

import SwiftUI

/// The top of a node's screen: who it is, when and how well it was heard, and the three things
/// people do with a node.
struct NodeDetailHeader: View {
	struct Reading: Equatable {
		let shortName: String
		let longName: String
		let lastHeard: Date?
		let hopsAway: Int32
		let viaMqtt: Bool
		let snr: Float
		let rssi: Int32
		let battery: Int32?
	}

	let reading: Reading
	let isOwnRadio: Bool
	let onMessage: (() -> Void)?
	let onLocate: (() -> Void)?
	/// The node to trace, or nil when it can't be: no radio connected, or it's the connected one.
	let traceNode: NodeInfoEntity?
	@Environment(\.dynamicTypeSize) private var typeSize

	var body: some View {
		VStack(alignment: .leading, spacing: 16) {
			HStack(alignment: .top, spacing: 12) {
				TagView(text: reading.shortName)
				VStack(alignment: .leading, spacing: 4) {
					Text(reading.longName.addingVariationSelectors)
						.font(.alt(.title3, weight: .semibold))
						.foregroundStyle(AltColor.text)
						.fixedSize(horizontal: false, vertical: true)
					TimelineView(.everyMinute) { _ in
						Text(summary)
							.font(.alt(.footnote))
							.foregroundStyle(AltColor.textSecondary)
							.fixedSize(horizontal: false, vertical: true)
					}
				}
			}
			.accessibilityElement(children: .combine)
			readings
			if !isOwnRadio, onMessage != nil || onLocate != nil || traceNode != nil {
				actions
			}
		}
		.padding(.vertical, 8)
	}

	private var summary: String {
		if isOwnRadio { return String(localized: "Your radio", comment: "Detail line of the connected radio in the node list") }
		var parts = [NodeReach.text(hopsAway: reading.hopsAway, viaMqtt: reading.viaMqtt)]
		if let heard = reading.lastHeard, heard.timeIntervalSince1970 > 0 {
			let age = ShortAge.text(since: heard)
			parts.append(String(localized: "Heard \(age)", comment: "How long ago a node was heard, for example Heard 4 min"))
		}
		return parts.joined(separator: " · ")
	}

	@ViewBuilder
	private var readings: some View {
		let signal = isOwnRadio ? nil : NodeReach.signal(snr: reading.snr, rssi: reading.rssi, hopsAway: reading.hopsAway, viaMqtt: reading.viaMqtt)
		if signal != nil || reading.battery != nil {
			VStack(spacing: 10) {
				if let signal {
					line("Signal") {
						Text(verbatim: "\(reading.snr.formatted(.number.precision(.fractionLength(1)))) dB")
							.foregroundStyle(AltColor.textSecondary)
						SignalReadout(signal: signal)
					}
				}
				if let battery = reading.battery, battery > 0 {
					line("Battery") { BatteryReadout(level: battery) }
				}
			}
		}
	}

	private func line<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
		HStack(spacing: 12) {
			Text(title).foregroundStyle(AltColor.text)
			Spacer(minLength: 8)
			content()
		}
		.font(.alt(.footnote))
		.accessibilityElement(children: .combine)
	}

	private var actions: some View {
		let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
		return layout {
			if let onMessage {
				Button(action: onMessage) {
					Text("Message").lineLimit(1).frame(maxWidth: .infinity)
				}
				.buttonStyle(KeyButtonStyle(isSelected: true))
			}
			if let onLocate {
				Button(action: onLocate) {
					Text("Locate").lineLimit(1).frame(maxWidth: .infinity)
				}
				.buttonStyle(KeyButtonStyle())
			}
			if let traceNode {
				TraceRouteButton(node: traceNode, asKey: true)
					.buttonStyle(KeyButtonStyle())
			}
		}
	}
}

/// Battery as a number and a 20-segment meter.
struct BatteryReadout: View {
	let level: Int32
	var color: Color = AltColor.live
	var offColor: Color = AltColor.line

	var body: some View {
		HStack(spacing: 10) {
			Text(level > 100 ? "Plugged in".localized : (Double(level) / 100).formatted(.percent.precision(.fractionLength(0))))
			MeterView(
				level: Double(min(level, 100)) / 100,
				segments: 20,
				color: level <= 20 ? AltColor.fault : color,
				offColor: offColor,
				segmentWidth: 3
			)
		}
	}
}
