//
//  RadioGroup.swift
//  Meshtastic
//

import SwiftUI

/// One row that opens a settings screen: its name in plain words, what it's for, and an icon
/// where the row is on Radio itself.
struct RadioRow: View {
	let title: LocalizedStringKey
	var detail: String?
	var icon: AltIcon?
	let destination: SettingsNavigationState

	var body: some View {
		NavigationLink(value: destination) {
			HStack(spacing: 14) {
				if let icon {
					AltIconView(icon)
						.foregroundStyle(AltColor.accent)
				}
				VStack(alignment: .leading, spacing: 2) {
					Text(title)
						.font(.alt(.body))
						.foregroundStyle(AltColor.text)
					if let detail {
						Text(detail)
							.font(.footnote)
							.foregroundStyle(AltColor.textSecondary)
					}
				}
			}
			.padding(.vertical, 3)
		}
		.listRowBackground(AltColor.surface)
		.listRowSeparatorTint(AltColor.line)
	}
}

/// A group of settings screens. Radio shows the groups; this is the list one of them opens.
struct RadioGroupView: View {
	struct Item: Identifiable {
		let destination: SettingsNavigationState
		let title: LocalizedStringKey
		let detail: LocalizedStringResource
		var id: SettingsNavigationState { destination }
	}

	let group: SettingsNavigationState
	/// Whether the radio being edited, or this build of the app, has the screen.
	let isAvailable: (SettingsNavigationState) -> Bool
	let isManaged: Bool
	let showsBackup: Bool
#if os(iOS) && !targetEnvironment(macCatalyst)
	@ObservedObject private var liveActivities = MeshLiveActivityManager.shared
	@ObservedObject private var widgetInventory = WidgetInventory.shared
	@State private var showingWidgetsSheet = false
#endif

	var body: some View {
		let items = Self.items(in: group).filter { isAvailable($0.destination) }
		AltList {
			Section {
				ForEach(items) { item in
					RadioRow(title: item.title, detail: String(localized: item.detail), destination: item.destination)
				}
				if items.isEmpty {
					Text("This radio doesn't have any of these features.")
						.font(.callout)
						.foregroundStyle(AltColor.textSecondary)
						.listRowBackground(AltColor.surface)
				}
			}
			if group == .firmwareBackup, showsBackup {
				BackupRestoreSection(isManaged: isManaged)
			}
			#if os(iOS) && !targetEnvironment(macCatalyst)
			if group == .app {
				WidgetsSection(liveActivities: liveActivities, inventory: widgetInventory) {
					showingWidgetsSheet = true
				}
			}
			#endif
		}
		.navigationTitle(Self.title(of: group))
		.navigationBarTitleDisplayMode(.inline)
		#if os(iOS) && !targetEnvironment(macCatalyst)
		.hostedSheet(isPresented: $showingWidgetsSheet) {
			WidgetsSheet(liveActivities: liveActivities, inventory: widgetInventory)
		}
		#endif
	}

	static func title(of group: SettingsNavigationState) -> LocalizedStringKey {
		switch group {
		case .devicePower: "Device & power"
		case .soundsAlerts: "Sounds & alerts"
		case .messagingExtras: "Messaging extras"
		case .sensors: "Sensors"
		case .integrations: "Integrations"
		case .meshTools: "Mesh tools"
		case .firmwareBackup: "Firmware & backup"
		default: "App"
		}
	}

	/// The group a screen is listed in, or nil when it is on Radio itself.
	static func group(of screen: SettingsNavigationState) -> SettingsNavigationState? {
		groups.first { items(in: $0).contains { $0.destination == screen } }
	}

	/// What the row that opens a screen calls it.
	static func title(ofScreen screen: SettingsNavigationState) -> LocalizedStringKey? {
		switch screen {
		case .user: "Name"
		case .lora: "Region & preset"
		case .channels: "Channels"
		case .position: "Location"
		case .security: "Security"
		case .shareQRCode: "Share channels"
		default: groups.lazy.flatMap(items(in:)).first { $0.destination == screen }?.title
		}
	}

	static let groups: [SettingsNavigationState] = [
		.devicePower, .soundsAlerts, .messagingExtras, .sensors, .integrations, .meshTools, .firmwareBackup, .app
	]

	static func items(in group: SettingsNavigationState) -> [Item] {
		switch group {
		case .devicePower: [
			.init(destination: .device, title: "Device", detail: "Its role in the mesh, buttons and time zone"),
			.init(destination: .display, title: "Display", detail: "The radio's own screen"),
			.init(destination: .power, title: "Power", detail: "Sleep and battery saving"),
			.init(destination: .bluetooth, title: "Bluetooth", detail: "Pairing and PIN"),
			.init(destination: .network, title: "Network", detail: "Wi-Fi and Ethernet")
		]
		case .soundsAlerts: [
			.init(destination: .externalNotification, title: "Alerts", detail: "Buzzer, light and vibration for new messages"),
			.init(destination: .ringtone, title: "Ringtone", detail: "The tune the buzzer plays"),
			.init(destination: .ambientLighting, title: "Lights", detail: "Color and brightness of the radio's LED"),
			.init(destination: .audio, title: "Audio", detail: "Voice over the mesh, on radios that support it")
		]
		case .messagingExtras: [
			.init(destination: .cannedMessages, title: "Quick replies", detail: "Ready-made messages to send from the radio itself"),
			.init(destination: .storeAndForward, title: "Store & forward", detail: "Keeps messages for people who were out of range")
		]
		case .sensors: [
			.init(destination: .telemetry, title: "Telemetry", detail: "How often battery, weather and air readings are sent"),
			.init(destination: .detectionSensor, title: "Detection sensor", detail: "Sends an alert when a switch or motion sensor trips"),
			.init(destination: .paxCounter, title: "People counter", detail: "Counts nearby phones by Wi-Fi and Bluetooth")
		]
		case .integrations: [
			.init(destination: .mqtt, title: "MQTT", detail: "Links your mesh to others over the internet"),
			.init(destination: .tak, title: "TAK server", detail: "Shares positions with ATAK and iTAK"),
			.init(destination: .serial, title: "Serial", detail: "Connects other hardware to the radio by wire")
		]
		case .meshTools: [
			.init(destination: .localMeshDiscovery, title: "Find local meshes", detail: "Scans for the settings radios near you are using"),
			.init(destination: .traceRoutes, title: "Trace routes", detail: "The paths your messages took"),
			.init(destination: .rangeTest, title: "Range test", detail: "Sends numbered messages to test how far they carry"),
			.init(destination: .neighborInfo, title: "Neighbors", detail: "Shares which nodes your radio hears directly"),
			.init(destination: .meshBeacon, title: "Mesh beacon", detail: "Invites nearby radios to your mesh"),
			.init(destination: .routes, title: "Routes", detail: "Saved paths to show on the map"),
			.init(destination: .routeRecorder, title: "Record a route", detail: "Saves where you go as you move")
		]
		case .firmwareBackup: [
			.init(destination: .firmwareUpdates, title: "Firmware updates", detail: "The software that runs on the radio")
		]
		case .app: [
			.init(destination: .appSettings, title: "App settings", detail: "Connection, weather and stored data"),
			.init(destination: .helpDocs, title: "Help", detail: "Guides for the app and your radio"),
			.init(destination: .tools, title: "NFC tools", detail: "Read and write NFC tags"),
			.init(destination: .debugLogs, title: "Logs", detail: "What the app and radio have been doing"),
			.init(destination: .backupManagement, title: "Stored backups", detail: "Copies of each radio's messages and nodes"),
			.init(destination: .coreDataBrowser, title: "Data browser", detail: "Everything in the app's database"),
			.init(destination: .appFiles, title: "App files", detail: "Files the app has saved"),
			.init(destination: .about, title: "About AltMesh", detail: "Version and credits")
		]
		default: []
		}
	}
}
