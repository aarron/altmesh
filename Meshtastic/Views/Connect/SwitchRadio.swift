//
//  SwitchRadio.swift
//  Meshtastic
//
//  Lists nearby radios while one is connected, to move to another in one step.
//

import SwiftUI

struct SwitchRadio: View {
	@Environment(\.dismiss) private var dismiss
	@Environment(\.scenePhase) private var scenePhase
	@EnvironmentObject private var accessoryManager: AccessoryManager
	/// The name of the radio in use, copied when the list opens.
	let currentName: String
	let onPick: (Device) -> Void

	private var others: [Device] {
		accessoryManager.devices
			.filter { $0.id != accessoryManager.activeConnection?.device.id }
			.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
	}

	var body: some View {
		SheetNavigationStack {
			AltList {
				Section(header: SectionTitle("Connected now")) {
					HStack(spacing: 14) {
						AltIconView(.radio)
							.foregroundStyle(AltColor.live)
						Text(currentName.addingVariationSelectors)
							.font(.alt(.body, weight: .medium))
							.foregroundStyle(AltColor.text)
						Spacer(minLength: 8)
						Text("Connected")
							.font(.alt(.subheadline))
							.foregroundStyle(AltColor.live)
					}
					.padding(.vertical, 4)
					.accessibilityElement(children: .combine)
				}
				Section {
					if accessoryManager.isBluetoothPoweredOff {
						BluetoothPoweredOffRow()
					}
					ForEach(others) { device in
						Button {
							onPick(device)
							dismiss()
						} label: {
							DeviceRowLabel(device: device, action: "Switch")
						}
						.buttonStyle(.plain)
						.accessibilityElement(children: .combine)
					}
					if others.isEmpty, !accessoryManager.isBluetoothPoweredOff {
						HStack(spacing: 12) {
							ProgressView()
							Text("Looking for radios…")
								.font(.callout)
								.foregroundStyle(AltColor.textSecondary)
						}
					}
				} header: {
					SectionTitle("Nearby radios")
				} footer: {
					Text("Not listed? Check that it's on, and that no other phone or computer is connected to it.")
				}
			}
			.navigationTitle("Switch radio")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button("Cancel") { dismiss() }
				}
			}
		}
		.onAppear { accessoryManager.startLookingWhileConnected() }
		.onDisappear { accessoryManager.stopLookingWhileConnected() }
		.onChange(of: scenePhase) { _, phase in
			if phase == .active {
				accessoryManager.startLookingWhileConnected()
			} else if phase == .background {
				accessoryManager.stopLookingWhileConnected()
			}
		}
		// The connection dropped, so the Radio screen has its own list again.
		.onChange(of: accessoryManager.isConnected) { _, isConnected in
			if !isConnected { dismiss() }
		}
	}
}
