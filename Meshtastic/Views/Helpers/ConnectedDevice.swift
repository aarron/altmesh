/*
 Abstract:
 A view draws the indicator used in the upper right corner for views using BLE
 */

import SwiftUI

struct ConnectedDevice: View {

	let deviceConnected: Bool
	let name: String
	let mqttProxyConnected: Bool
	let mqttUplinkEnabled: Bool
	let mqttDownlinkEnabled: Bool
	let mqttTopic: String
	let phoneOnly: Bool
	@Environment(\.openRadio) private var openRadio

	init(
		deviceConnected: Bool,
		name: String,
		mqttProxyConnected: Bool = false,
		mqttUplinkEnabled: Bool = false,
		mqttDownlinkEnabled: Bool = false,
		mqttTopic: String = "",
		phoneOnly: Bool = false
	) {
		self.deviceConnected = deviceConnected
		self.name = name
		self.mqttProxyConnected = mqttProxyConnected
		self.mqttUplinkEnabled = mqttUplinkEnabled
		self.mqttDownlinkEnabled = mqttDownlinkEnabled
		self.mqttTopic = mqttTopic
		self.phoneOnly = phoneOnly
	}

	var body: some View {
		if !phoneOnly || UIDevice.current.userInterfaceIdiom == .phone {
			if let openRadio {
				Button(action: openRadio) { readout }
					.buttonStyle(.plain)
					.accessibilityLabel(spokenStatus)
					.accessibilityHint(String(localized: "Opens Radio", comment: "VoiceOver hint for the radio status in the bar"))
			} else {
				readout
					.accessibilityElement(children: .ignore)
					.accessibilityLabel(spokenStatus)
			}
		}
	}

	private var readout: some View {
		// The bar doesn't always have room for everything: in landscape on the open iPhone Duo the
		// item gets a narrow slot. Drop the name rather than overflow it.
		ViewThatFits(in: .horizontal) {
			indicator(showName: true)
			indicator(showName: false)
		}
		.padding(.horizontal, 6)
		.frame(minWidth: 44, minHeight: 44)
		.contentShape(Rectangle())
		.dynamicTypeSize(...DynamicTypeSize.xxLarge)
	}

	private func indicator(showName: Bool) -> some View {
		HStack(spacing: 6) {
			if deviceConnected {
				if mqttUplinkEnabled || mqttDownlinkEnabled {
					MQTTIcon(connected: mqttProxyConnected, uplink: mqttUplinkEnabled, downlink: mqttDownlinkEnabled, topic: mqttTopic)
				}
				Circle()
					.fill(AltColor.live)
					.frame(width: 9, height: 9)
			} else {
				// Hollow, so the two states differ by more than color.
				Circle()
					.strokeBorder(AltColor.textSecondary, lineWidth: 1.5)
					.frame(width: 9, height: 9)
			}
			// Where the readout opens Radio, the bar under it already says there's no radio.
			if showName, deviceConnected || openRadio == nil {
				Text(deviceConnected ? name.addingVariationSelectors : String(localized: "No radio", comment: "Status in the bar when no radio is connected"))
					.font(.alt(.subheadline, weight: .medium))
					.foregroundStyle(deviceConnected ? AltColor.text : AltColor.textSecondary)
					.lineLimit(1)
			}
		}
		.fixedSize()
	}

	private var spokenStatus: String {
		deviceConnected
			? String(localized: "Connected to \(name.formatNodeNameForVoiceOver())", comment: "VoiceOver label for the connected radio in the bar")
			: String(localized: "No radio connected")
	}
}

#Preview("Multiple variants") {
	VStack(alignment: .trailing) {
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: true)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: false, mqttUplinkEnabled: true, mqttDownlinkEnabled: true)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: true, mqttUplinkEnabled: true, mqttDownlinkEnabled: true, mqttTopic: "msh/US/2/e/#")
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: false, mqttUplinkEnabled: true, mqttDownlinkEnabled: false)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: true, mqttUplinkEnabled: true, mqttDownlinkEnabled: false)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: false, mqttUplinkEnabled: false, mqttDownlinkEnabled: true)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: true, mqttUplinkEnabled: false, mqttDownlinkEnabled: true)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: true)
		ConnectedDevice(deviceConnected: false, name: "MEMO", mqttProxyConnected: false)
	}
	.environmentObject(AccessoryManager.shared)
}
