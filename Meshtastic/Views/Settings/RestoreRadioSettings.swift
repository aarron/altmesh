//
//  RestoreRadioSettings.swift
//  Meshtastic
//
//  Offers a radio's saved settings back after a firmware update cleared them.
//

import MeshtasticProtobufs
import OSLog
import SwiftData
import SwiftUI

/// A saved copy ready to review, for `.sheet(item:)`.
struct RestoreRequest: Identifiable {
	let id = UUID()
	let plan: DeviceProfileImportPlan
	let selection: Set<ImportSection>

	/// Nil when the radio isn't connected or has no usable copy.
	@MainActor
	init?(nodeNum: Int64, context: ModelContext, accessoryManager: AccessoryManager) {
		guard accessoryManager.activeDeviceNum == nodeNum,
			  let node = getNodeInfo(id: nodeNum, context: context),
			  let user = node.user?.toProto(),
			  let profile = RadioSettingsKeeper.shared.saved(for: nodeNum)?.deviceProfile,
			  let plan = try? DeviceProfileImportPlan(
				profile: profile,
				currentUser: user,
				currentSecurity: node.securityConfig?.protoConfig,
				firmwareVersion: accessoryManager.connectedVersion
			  ) else { return nil }
		self.plan = plan
		// The key in the copy is this radio's own, so it goes back too when the radio made a new one.
		let missing = MissingRadioSettings(saved: profile, current: node.exportDeviceProfile())
		selection = Set(plan.presentSections.filter { $0.defaultsOn || ($0 == .security && missing.identity) })
	}
}

/// The notice on Radio and Firmware updates while settings are missing.
struct MissingSettingsNotice: View {
	@ObservedObject private var keeper = RadioSettingsKeeper.shared
	@EnvironmentObject private var accessoryManager: AccessoryManager
	@Environment(\.modelContext) private var context
	@Binding var request: RestoreRequest?

	var body: some View {
		if let loss = keeper.loss, accessoryManager.isConnected, accessoryManager.activeDeviceNum == loss.nodeNum {
			Section {
				VStack(alignment: .leading, spacing: 12) {
					Text("Your radio lost some settings")
						.font(.alt(.headline, weight: .semibold))
						.foregroundStyle(AltColor.text)
						.accessibilityAddTraits(.isHeader)
					Text("The app saved them before the update, so you can put them back.")
						.font(.callout)
						.foregroundStyle(AltColor.textSecondary)
					VStack(alignment: .leading, spacing: 4) {
						if !loss.missing.channels.isEmpty {
							Text("Channels: \(loss.missing.channels.formatted(.list(type: .and)))")
						}
						if loss.missing.radio { Text("Preset, frequency or region") }
						if loss.missing.name { Text("Radio name") }
						if loss.missing.identity { Text("Security key for direct messages") }
					}
					.font(.callout)
					.foregroundStyle(AltColor.text)
					HStack(spacing: 10) {
						Button("Restore") {
							request = RestoreRequest(nodeNum: loss.nodeNum, context: context, accessoryManager: accessoryManager)
						}
						.buttonStyle(KeyButtonStyle(isSelected: true))
						Button("Not now") { keeper.dismissLoss() }
							.buttonStyle(KeyButtonStyle())
					}
				}
				.padding(.vertical, 8)
				.frame(maxWidth: .infinity, alignment: .leading)
				.listRowBackground(AltColor.surface)
			}
		}
	}
}

extension View {
	/// Goes on the screen, not the notice: the notice leaves as soon as the settings are back, and
	/// would take the results with it.
	func restoreSettingsSheet(_ request: Binding<RestoreRequest?>) -> some View {
		hostedSheet(item: request) { request in
			ImportDeviceProfileView(plan: request.plan, selection: request.selection)
		}
	}
}
