//
//  NodeRow.swift
//  Meshtastic
//

import CoreLocation
import MapKit
import SwiftUI

/// How the app describes a node's distance over the mesh and its radio signal.
enum NodeReach {
	/// "Direct", "1 hop", "4 hops" or "Via internet".
	static func text(hopsAway: Int32, viaMqtt: Bool) -> String {
		if viaMqtt { return String(localized: "Via internet", comment: "A node heard through an MQTT server instead of by radio") }
		if hopsAway <= 0 { return String(localized: "Direct", comment: "A node heard with no other node in between") }
		return hopsAway == 1
			? String(localized: "1 hop", comment: "A node reached through one other node")
			: String(localized: "\(hopsAway) hops", comment: "A node reached through this many other nodes")
	}

	/// The signal of a node heard directly; nil for one that isn't, whose signal is another node's.
	static func signal(snr: Float, rssi: Int32 = 0, hopsAway: Int32, viaMqtt: Bool) -> LoRaSignalStrength? {
		guard snr != 0, hopsAway == 0, !viaMqtt else { return nil }
		return getLoRaSignalStrength(snr: snr, rssi: rssi, preset: ModemPresets(rawValue: UserDefaults.modemPreset) ?? .longFast)
	}

	@MainActor static func distance(to coordinate: CLLocationCoordinate2D?) -> String? {
		guard let coordinate,
			  let current = LocationsHandler.shared.locationsArray.last,
			  current.coordinate.longitude != LocationsHandler.DefaultLocation.longitude,
			  current.coordinate.latitude != LocationsHandler.DefaultLocation.latitude else { return nil }
		let meters = current.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
		let formatter = MKDistanceFormatter()
		formatter.unitStyle = .abbreviated
		return formatter.string(fromDistance: meters)
	}
}

/// The signal meter with its word. Three segments, one for each of Bad, Fair and Good.
struct SignalReadout: View {
	let signal: LoRaSignalStrength

	var body: some View {
		HStack(spacing: 6) {
			Text(signal.description)
				.font(.alt(.caption))
				.foregroundStyle(AltColor.textSecondary)
			MeterView(
				level: Double(signal.rawValue) / Double(LoRaSignalStrength.good.rawValue),
				segments: 3,
				color: signal <= .bad ? AltColor.fault : AltColor.live
			)
		}
		.accessibilityElement(children: .ignore)
		.accessibilityLabel(String(localized: "Signal \(signal.description)", comment: "VoiceOver: LoRa signal quality of this directly-heard node"))
	}
}

/// One node in the list: who it is and how to reach it on the left, when it was last heard and
/// how well on the right. Everything else is on the node's own screen.
struct NodeRow: View {
	@Bindable var node: NodeInfoEntity
	let isOwnRadio: Bool
	let isSelected: Bool
	@Environment(\.dynamicTypeSize) private var typeSize
	/// A copy of what the row shows. The row can outlive its node, and reading a deleted node
	/// traps. See NodeListItem.
	@State private var rowSummary: NodeListRowSummary?
	@State private var refreshGate = NodeListRowRefreshGate()

	var body: some View {
		if let summary = rowSummary ?? liveSummary() {
			TimelineView(.everyMinute) { _ in
				content(summary)
			}
			.onAppear { if rowSummary == nil { rowSummary = summary } }
			// Gate the identity on liveness too: `.task(id:)` reads the node during body construction.
			.task(id: isLive ? NodeRowRefreshKey(node) : nil) {
				guard isLive, refreshGate.shouldRefresh() else { return }
				rowSummary = liveSummary()
			}
		}
	}

	private var isLive: Bool { node.modelContext != nil && !node.isDeleted }

	private func liveSummary() -> NodeListRowSummary? {
		guard isLive else { return nil }
		return NodeListRowSummary(node: node, includeDeviceMetrics: isOwnRadio, includePosition: !isOwnRadio, includeLogAvailability: false)
	}

	@ViewBuilder
	private func content(_ summary: NodeListRowSummary) -> some View {
		let signal = isOwnRadio ? nil : NodeReach.signal(snr: summary.snr, hopsAway: summary.hopsAway, viaMqtt: summary.viaMqtt)
		let layout = typeSize.isAccessibilitySize
			? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
			: AnyLayout(HStackLayout(alignment: .center, spacing: 12))
		layout {
			TagView(text: summary.shortName ?? "?", isSelected: isSelected)
				.opacity(summary.isOnline || isOwnRadio ? 1 : 0.6)
			VStack(alignment: .leading, spacing: 3) {
				HStack(spacing: 6) {
					Text(summary.displayLongName.addingVariationSelectors)
						.font(.alt(.body, weight: .medium))
						.foregroundStyle(AltColor.text)
						.lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
					if summary.favorite {
						Image(systemName: "star.fill")
							.font(.caption2)
							.foregroundStyle(AltColor.accent)
					}
					if summary.pkiEncrypted && !summary.keyMatch {
						Image(systemName: "key.slash")
							.font(.caption)
							.foregroundStyle(AltColor.fault)
					}
				}
				Text(detail(summary))
					.font(.alt(.footnote))
					.foregroundStyle(AltColor.textSecondary)
					.lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			if !isOwnRadio {
				VStack(alignment: .trailing, spacing: 5) {
					if let age = age(summary) {
						Text(age)
							.font(.alt(.footnote))
							.foregroundStyle(summary.isOnline ? AltColor.text : AltColor.textSecondary)
							.monospacedDigit()
					}
					if let signal {
						SignalReadout(signal: signal)
					}
				}
				.fixedSize()
			}
		}
		.padding(.vertical, 4)
		.accessibilityElement(children: .ignore)
		.accessibilityLabel(spoken(summary, signal: signal))
	}

	/// A radio with its clock set wrong can say it was heard years from now.
	private func age(_ summary: NodeListRowSummary) -> String? {
		guard let heard = summary.lastHeard, heard.timeIntervalSince1970 > 0,
			  heard < Date.now.addingTimeInterval(86_400) else { return nil }
		return ShortAge.text(since: heard)
	}

	private func detail(_ summary: NodeListRowSummary) -> String {
		if isOwnRadio {
			let yours = String(localized: "Your radio", comment: "Detail line of the connected radio in the node list")
			guard let battery = summary.batteryLevel, battery > 0 else { return yours }
			return battery > 100
				? yours + " · " + "Plugged in".localized
				: yours + " · " + (Double(battery) / 100).formatted(.percent.precision(.fractionLength(0)))
		}
		var parts = [NodeReach.text(hopsAway: summary.hopsAway, viaMqtt: summary.viaMqtt)]
		if let distance = NodeReach.distance(to: summary.latestNodeCoordinate) { parts.append(distance) }
		if let status = summary.statusMessage {
			parts.append(status)
		} else if summary.unmessagable {
			parts.append(String(localized: "Doesn't read messages", comment: "A node that nobody reads messages on, such as a relay"))
		}
		return parts.joined(separator: " · ")
	}

	private func spoken(_ summary: NodeListRowSummary, signal: LoRaSignalStrength?) -> String {
		var parts = [summary.displayLongName, detail(summary)]
		if summary.favorite { parts.append(String(localized: "Favorite")) }
		if summary.pkiEncrypted && !summary.keyMatch { parts.append(String(localized: "Encryption key mismatch")) }
		if !isOwnRadio, let heard = summary.lastHeard, let age = age(summary) {
			_ = heard
			parts.append(String(localized: "Heard \(age)", comment: "How long ago a node was heard, for example Heard 4 min"))
		}
		if let signal { parts.append(String(localized: "Signal \(signal.description)", comment: "VoiceOver: LoRa signal quality of this directly-heard node")) }
		return parts.joined(separator: ", ")
	}
}
