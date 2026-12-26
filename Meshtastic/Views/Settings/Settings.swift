//
//  Settings.swift
//  MeshtasticApple
//
//  Copyright (c) Garth Vander Houwen 6/9/22.
//

import SwiftUI
import SwiftData
import OSLog
import TipKit
import MeshtasticProtobufs

// MARK: - SettingsNodeSnapshot

/// Settings data captured while the corresponding node is still live.
///
/// Settings retains its node list between periodic fetches. Keeping only value data here stops
/// `body` from reading a node or relationship invalidated by a store reset.
struct SettingsNodeSnapshot: Identifiable, Equatable {
	let num: Int64
	let favorite: Bool
	let canRemoteAdmin: Bool
	let hasSessionPasskey: Bool
	let hasTAKConfig: Bool
	let userLongName: String?
	let userIsLicensed: Bool
	/// Hardware model, for hiding GPS pin settings on boards with maker-wired GPS.
	let hwModelId: Int32?
	let userIsPkiEncrypted: Bool
	let role: Int32?
	let regionCode: Int?
	/// The modem preset's name, or "Custom". Nil until the radio has sent its LoRa settings.
	let presetName: String?
	let excludedModules: Int
	/// The node's own reported firmware, for the module version gates.
	let firmwareVersion: String?
	let isManaged: Bool

	var id: Int64 { num }

	@MainActor init?(node: NodeInfoEntity) {
		guard node.modelContext != nil, !node.isDeleted else { return nil }

		num = node.num
		favorite = node.favorite
		canRemoteAdmin = node.canRemoteAdmin
		hasSessionPasskey = node.sessionPasskey != nil

		// `SecurityConfig.is_managed` is where this lives now — `DeviceConfig.is_managed`
		// is deprecated upstream and marked "Moved to SecurityConfig", so reading only the
		// device copy misses a radio that sets the current field. Android reads security.
		//
		// A radio that sends a SecurityConfig at all has the field, so its answer is the
		// answer, including `false`. OR-ing the two would let a stale `true` left in the
		// device copy keep saying managed after it was turned off. Only a radio too old to
		// send SecurityConfig falls back to the deprecated field.
		var managed = false
		if let securityConfig = node.securityConfig,
			securityConfig.modelContext != nil,
			!securityConfig.isDeleted {
			managed = securityConfig.isManaged
		} else if let deviceConfig = node.deviceConfig,
			deviceConfig.modelContext != nil,
			!deviceConfig.isDeleted {
			managed = deviceConfig.isManaged
		}
		isManaged = managed

		if let user = node.user,
			user.modelContext != nil,
			!user.isDeleted {
			userLongName = user.localLongName
			hwModelId = user.hwModelId
			userIsLicensed = user.isLicensed
			userIsPkiEncrypted = user.pkiEncrypted
			let userRole = user.role
			if let deviceConfig = node.deviceConfig,
				deviceConfig.modelContext != nil,
				!deviceConfig.isDeleted {
				role = deviceConfig.role
			} else {
				role = userRole
			}
		} else {
			userLongName = nil
			hwModelId = nil
			userIsLicensed = false
			userIsPkiEncrypted = false
			if let deviceConfig = node.deviceConfig,
				deviceConfig.modelContext != nil,
				!deviceConfig.isDeleted {
				role = deviceConfig.role
			} else {
				role = nil
			}
		}

		if let loRaConfig = node.loRaConfig,
			loRaConfig.modelContext != nil,
			!loRaConfig.isDeleted {
			regionCode = Int(loRaConfig.regionCode)
			presetName = loRaConfig.usePreset
				? ModemPresets(rawValue: Int(loRaConfig.modemPreset))?.description
				: String(localized: "Custom", comment: "LoRa preset shown when the radio uses its own modem settings")
		} else {
			regionCode = nil
			presetName = nil
		}

		if let metadata = node.metadata,
			metadata.modelContext != nil,
			!metadata.isDeleted {
			excludedModules = Int(metadata.excludedModules)
			firmwareVersion = metadata.firmwareVersion
		} else {
			excludedModules = 0
			firmwareVersion = nil
		}

		if let takConfig = node.takConfig,
			takConfig.modelContext != nil,
			!takConfig.isDeleted {
			hasTAKConfig = true
		} else {
			hasTAKConfig = false
		}
	}
}

struct Settings: View {
	@Environment(\.modelContext) private var context
	@EnvironmentObject var accessoryManager: AccessoryManager
	/// Node snapshots for the admin picker / config gating, refreshed on a throttled cadence (see the
	/// `.task` in `body`) instead of a live `@Query`. A live query re-evaluated this whole view's
	/// `body` on every node write — and TabView keeps Settings alive on other tabs, so under heavy
	/// ingestion (large mesh, TCP replay) it burned main-thread CPU while completely off-screen.
	@State private var nodes: [SettingsNodeSnapshot] = []

	private func refreshNodes() {
		let descriptor = FetchDescriptor<NodeInfoEntity>(sortBy: [SortDescriptor(\NodeInfoEntity.lastHeard, order: .reverse)])
		nodes = ((try? context.fetch(descriptor)) ?? []).compactMap(SettingsNodeSnapshot.init)
	}

	/// Nodes for the admin / configuration picker, ordered favorites-first while
	/// preserving the snapshot fetch's `lastHeard`-descending order within each group. The
	/// favorite-on-top behavior can't be expressed as a SwiftData `@Query` sort
	/// because `favorite` is a `Bool` and `Bool` isn't `Comparable` (so it's not a
	/// valid `SortDescriptor` key); it's applied here as a cheap stable partition over value data.
	private var sortedNodes: [SettingsNodeSnapshot] {
		nodes.filter(\.favorite) + nodes.filter { !$0.favorite }
	}

	private func nodeSnapshot(for nodeNum: Int) -> SettingsNodeSnapshot? {
		sortedNodes.first(where: { $0.num == Int64(nodeNum) })
	}

	private func liveNode(for nodeNum: Int) -> NodeInfoEntity? {
		guard nodeNum > 0,
			let node = getNodeInfo(id: Int64(nodeNum), context: context),
			node.modelContext != nil,
			!node.isDeleted
		else { return nil }
		return node
	}

	@State private var searchText = ""
	@State private var selectedNode: Int = 0
	@State private var preferredNodeNum: Int = 0

	@EnvironmentObject
	var router: Router

	// MARK: Helper

	private var moduleConfigurationNode: SettingsNodeSnapshot? {
		let nodeNum = selectedNode > 0 ? selectedNode : preferredNodeNum
		return nodeSnapshot(for: nodeNum)
	}

	/// The `ModuleConfig` field tag for each module whose settings this screen offers.
	/// The schema states on that field which firmware first reads the module, so the
	/// version lives upstream instead of being written out here.
	private enum ModuleField {
		static let statusMessage = 14
		static let tak = 16
		static let meshBeacon = 17
	}

	private func isMeshBeaconModuleSupported(_ node: SettingsNodeSnapshot?) -> Bool {
		guard let node else { return false }
		return isModuleSupported(.meshbeaconConfig, excludedModules: node.excludedModules, tag: ModuleField.meshBeacon, node: node)
	}

	/// Whether a module's settings belong on this node's list. Two separate questions:
	/// whether the build left the module out, which is the `excluded_modules` bitmask,
	/// and whether the firmware is new enough to read it at all, which is the schema's
	/// `since_firmware`. Neither substitutes for the other - firmware older than a
	/// module has no bit for it either way - and a module needs both to pass.
	private func isModuleSupported(
		_ module: ExcludedModules,
		excludedModules: Int,
		tag: Int? = nil,
		node: SettingsNodeSnapshot? = nil
	) -> Bool {
		guard excludedModules & module.rawValue == 0 else { return false }
		guard let tag else { return true }
		return firmwareReadsModule(tag: tag, node: node)
	}

	/// Whether the node's firmware reads this module, from the version the schema puts
	/// on its `ModuleConfig` field. A module with no annotation, or a node that has
	/// never reported a version, is offered: hiding settings on a guess is worse than
	/// offering ones the radio ignores.
	private func firmwareReadsModule(tag: Int, node: SettingsNodeSnapshot?) -> Bool {
		guard let since = FieldMetadataRegistry.get("meshtastic.ModuleConfig", tag: tag)?.sinceFirmware
		else { return true }
		return NodeInfoEntity.firmware(node?.firmwareVersion, isAtLeast: since)
	}

	// MARK: Views

	/// The node whose settings are on screen: the one picked for remote access, else the connected radio.
	private var editsConnectedRadio: Bool { selectedNode == 0 || selectedNode == preferredNodeNum }

	@ViewBuilder
	private var radioRows: some View {
		let snapshot = nodeSnapshot(for: preferredNodeNum)
		if let snapshot {
			if snapshot.isManaged {
				Section {
					Label("This radio is managed and can only be changed by a remote admin.", systemImage: "lock.shield")
						.font(.callout)
						.foregroundStyle(AltColor.text)
						.listRowBackground(AltColor.surface)
				}
			} else {
				if accessoryManager.isConnected, snapshot.canRemoteAdmin {
					remoteAccessSection
				}
				configurationRows(connected: snapshot, target: moduleConfigurationNode ?? snapshot)
			}
		}
		Section {
			row("Mesh tools", detail: String(localized: "Discovery, trace routes, range test"), .compass, .meshTools)
			row("Firmware & backup", detail: String(localized: "Updates and saved settings"), .refresh, .firmwareBackup)
			row("App", detail: String(localized: "Preferences, widgets, help, logs"), .knob, .app)
		}
	}

	private func row(_ title: LocalizedStringKey, detail: String?, _ icon: AltIcon, _ destination: SettingsNavigationState) -> RadioRow {
		RadioRow(title: title, detail: detail, icon: icon, destination: destination)
	}

	@ViewBuilder
	private func configurationRows(connected: SettingsNodeSnapshot, target: SettingsNodeSnapshot) -> some View {
		Section {
			row("Name", detail: target.userLongName?.addingVariationSelectors, .person, .user)
			row("Region & preset", detail: regionDetail(target), .tower, .lora)
			row("Channels", detail: String(localized: "Who you share messages with"), .channel, .channels)
				.disabled(!editsConnectedRadio)
			row("Location", detail: String(localized: "What you share and how often"), .location, .position)
			row("Security", detail: String(localized: "Keys and remote access"), .shield, .security)
			row("Device & power", detail: String(localized: "Role, display, battery, Bluetooth, Wi-Fi"), .chip, .devicePower)
			row("Sounds & alerts", detail: String(localized: "Buzzer, ringtone, lights"), .bell, .soundsAlerts)
		} header: {
			VStack(alignment: .leading, spacing: 2) {
				SectionTitle(editsConnectedRadio ? "Radio settings" : "Remote radio settings")
				if !accessoryManager.isConnected {
					Text("Connect your radio to change these.")
						.font(.footnote)
						.foregroundStyle(AltColor.textSecondary)
						.textCase(nil)
				}
			}
		} footer: {
			if accessoryManager.isConnected, let limit = dutyCycle(of: connected) {
				Text("Your region lets a radio send for \(limit)% of each hour. It stops sending when it reaches the limit, so keep position and telemetry intervals long.")
			}
		}
		.disabled(!accessoryManager.isConnected)
		Section {
			row("Messaging extras", detail: String(localized: "Quick replies, store & forward"), .messages, .messagingExtras)
			row("Sensors", detail: String(localized: "Telemetry, detection, people counter"), .sensors, .sensors)
			row("Integrations", detail: String(localized: "MQTT, TAK, serial"), .globe, .integrations)
		}
		.disabled(!accessoryManager.isConnected)
	}

	private func regionDetail(_ node: SettingsNodeSnapshot) -> String? {
		guard let code = node.regionCode, let region = RegionCodes(rawValue: code) else { return nil }
		guard region != .unset else { return String(localized: "Region not set") }
		return [region.topic, node.presetName].compactMap { $0 }.joined(separator: " · ")
	}

	/// The share of each hour the region allows, where it's limited. Licensed operators are exempt.
	private func dutyCycle(of node: SettingsNodeSnapshot) -> Int? {
		guard !node.userIsLicensed, let code = node.regionCode, let region = RegionCodes(rawValue: code),
			  region.dutyCycle > 0, region.dutyCycle < 100 else { return nil }
		return region.dutyCycle
	}

	private var remoteAccessSection: some View {
		Section {
			Picker("Settings for", selection: $selectedNode) {
				if selectedNode == 0 {
					Text("Choose a radio").tag(0)
				}
				ForEach(sortedNodes) { node in
					let name = node.userLongName?.addingVariationSelectors ?? "Unknown".localized
					if node.num == accessoryManager.activeDeviceNum ?? 0 {
						Text("\(name) (this radio)").tag(Int(node.num))
					} else if node.canRemoteAdmin && node.hasSessionPasskey {
						Text("\(name) (remote access on)").tag(Int(node.num))
					} else if node.canRemoteAdmin && node.userIsPkiEncrypted {
						Text("Request remote access: \(name)").tag(Int(node.num))
					}
				}
			}
			.pickerStyle(.navigationLink)
			.font(.alt(.body))
			.listRowBackground(AltColor.surface)
			.onChange(of: selectedNode) { _, newValue in
				handleSelectedNodeChange(newValue)
			}
		}
	}

	/// Whether a screen inside a group applies to the radio being edited and to this build.
	private func isAvailable(_ destination: SettingsNavigationState) -> Bool {
		let node = moduleConfigurationNode
		let excluded = node?.excludedModules ?? 0
		func supports(_ module: ExcludedModules) -> Bool { isModuleSupported(module, excludedModules: excluded) }
		// The radio's own module settings need a radio; what the app keeps doesn't.
		let hasRadio = node != nil && accessoryManager.isConnected && !connectedNodeIsManaged
		switch destination {
		case .ambientLighting: return supports(.ambientlightingConfig)
		case .audio: return supports(.audioConfig)
		case .cannedMessages: return supports(.cannedmsgConfig)
		case .detectionSensor: return supports(.detectionsensorConfig)
		case .externalNotification, .ringtone: return supports(.extnotifConfig)
		case .mqtt: return supports(.mqttConfig)
		case .paxCounter: return supports(.paxcounterConfig)
		case .serial: return supports(.serialConfig)
		case .storeAndForward: return supports(.storeforwardConfig)
		case .telemetry: return supports(.telemetryConfig)
		case .neighborInfo: return hasRadio && supports(.neighborinfoConfig)
		case .rangeTest: return hasRadio && supports(.rangetestConfig)
		case .meshBeacon: return hasRadio && isMeshBeaconModuleSupported(node)
		case .firmwareUpdates: return editsConnectedRadio
		case .backupManagement, .coreDataBrowser, .appFiles: return showsDevelopersSection
		case .tools:
			#if !targetEnvironment(macCatalyst) && !os(visionOS)
			if #available(iOS 18, *) { return showsDevelopersSection && NFCReader.isAvailable }
			#endif
			return false
		default: return true
		}
	}

	private var showsDevelopersSection: Bool {
		Bundle.main.isDebug || Bundle.main.isTestFlight
	}

	private var isSearching: Bool {
		searchText.trimmingCharacters(in: .whitespacesAndNewlines).count
			>= SettingsSearchEngine.minimumQueryLength
	}

	/// Recomputed per keystroke. The index is static; only availability moves.
	private var searchResults: [SettingsSearchResult] {
		SettingsSearchEngine.search(
			searchText,
			in: SettingsSearchIndex.entries,
			availability: searchAvailability
		)
	}

	private var searchAvailability: SettingsSearchEngine.Availability {
		SettingsSearchEngine.Availability(
			isConnected: accessoryManager.isConnected,
			hasFixedGPS: configTargetHasFixedGPS,
			isManaged: connectedNodeIsManaged,
			// The same condition the Developers section itself renders on, so search
			// never offers a screen this build does not show.
			showsDeveloperSettings: showsDevelopersSection
		)
	}

	private var connectedNodeIsManaged: Bool {
		nodes.first(where: { $0.num == Int64(preferredNodeNum) })?.isManaged ?? false
	}

	/// The node the config screens edit: the one picked for remote admin, else the connected radio.
	/// Search hides GPS pin settings by this node's hardware, as the Position screen does.
	private var configTargetHasFixedGPS: Bool {
		let nodeNum = selectedNode > 0 ? selectedNode : preferredNodeNum
		guard let node = nodes.first(where: { $0.num == Int64(nodeNum) }) else { return false }
		return FixedGPSHardware.hasFixedGPS(hwModelId: node.hwModelId)
	}

	var body: some View {
		NavigationStack(
			path: $router.settingsPath
		) {
			RadioList(isSearching: isSearching) {
				if isSearching {
					SettingsSearchResultsView(
						results: searchResults,
						docs: DocumentationSearch.search(searchText),
						onSelect: { entry in
							// The screen scrolls to the control the result named; screens
							// that are still hand-written just open as before.
							router.navigate(toSetting: entry.destination, focusing: entry.field)
						}
					)
				} else {
					radioRows
				}
			}
			.searchable(
				text: $searchText,
				placement: .navigationBarDrawer(displayMode: .always),
				prompt: "Search settings"
			)
			.navigationDestination(for: SettingsNavigationState.self) { destination in
				let node = liveNode(for: preferredNodeNum)
				let configNode = liveNode(for: selectedNode)
				Group {
					switch destination {
					case .about:
						AboutMeshtastic()
					case .appSettings:
						AppSettings()
					case .routes:
						Routes()
					case .routeRecorder:
						RouteRecorder()
					case .lora:
						LoRaConfig(node: configNode)
					case .channels:
						if let node = node {
							Channels(node: node)
						} else {
							Text("Loading...")
						}
					case .shareQRCode:
						ShareChannels(node: node)
					case .user:
						UserConfig(node: configNode)
					case .bluetooth:
						BluetoothConfig(node: configNode)
					case .device:
						DeviceConfig(node: configNode)
					case .display:
						DisplayConfig(node: configNode)
					case .network:
						NetworkConfig(node: configNode)
					case .position:
						PositionConfig(node: configNode)
					case .power:
						PowerConfig(node: configNode)
					case .ambientLighting:
						AmbientLightingConfig(node: configNode)
					case .audio:
						AudioConfig(node: configNode)
					case .cannedMessages:
						CannedMessagesConfig(node: configNode)
					case .detectionSensor:
						DetectionSensorConfig(node: configNode)
					case .meshBeacon:
						MeshBeaconConfig(node: configNode)
					case .externalNotification:
						ExternalNotificationConfig(node: configNode)
					case .mqtt:
						MQTTConfig(node: configNode)
					case .neighborInfo:
						NeighborInfoConfig(node: configNode)
					case .rangeTest:
						RangeTestConfig(node: configNode)
					case .paxCounter:
						PaxCounterConfig(node: configNode)
					case .ringtone:
						RtttlConfig(node: configNode)
					case .security:
						SecurityConfig(node: configNode)
					case .serial:
						SerialConfig(node: configNode)
					case .storeAndForward:
						StoreForwardConfig(node: configNode)
					case .telemetry:
						TelemetryConfig(node: configNode)
					case .debugLogs:
						AppLog()
					case .traceRoutes:
						AllTraceRoutesLog()
					case .appFiles:
						AppData()
					case .firmwareUpdates:
						Firmware(node: node)
					case .tools:
						if #available(iOS 18, *) {
							Tools()
						}
					case .tak:
						TAKServerConfig()
					case .takConfig:
						TAKModuleConfig(node: configNode)
					case .coreDataBrowser:
						CoreDataBrowser()
					case .localMeshDiscovery:
						DiscoveryScanView()
					case .helpDocs:
						// Carries the settings-search query through, so a documentation
						// result opens filtered. Empty when reached from the list row.
						DocBrowserView(initialSearch: searchText)
					case .backupManagement:
						BackupManagement()
					case .devicePower, .soundsAlerts, .messagingExtras, .sensors, .integrations, .meshTools, .firmwareBackup, .app:
						RadioGroupView(
							group: destination,
							isAvailable: isAvailable,
							isManaged: connectedNodeIsManaged,
							// A remote radio's settings aren't what this phone would back up.
							showsBackup: editsConnectedRadio
						)
					}
				}
				.altScreen()
				// Handed to the pushed screen itself: the schema-driven ones scroll to
				// the control a search result named and take it, so going back and
				// returning does not scroll again. Set on the destination rather than on
				// the stack's content, which does not reliably reach a pushed screen.
				.environment(\.settingsFieldFocus, SettingsFieldFocus(
					target: router.settingsFieldFocus,
					clear: { router.clearSettingsFieldFocus() }
				))
			}
			.onChange(of: UserDefaults.preferredPeripheralNum ) { _, newConnectedNode in
				// If the preferred node changes, then select the newly preferred node
				// This should only happen during connect
				preferredNodeNum = newConnectedNode
				selectedNode = Int(accessoryManager.isConnected ? newConnectedNode : 0)
			}
			.onChange(of: accessoryManager.isConnected) { _, isConnectedNow in
				// If we are on this screen, haven't iniatialized the selection yet,
				// And we transition, to connected, then initialize the selection
				if isConnectedNow, self.selectedNode == 0 {
					self.preferredNodeNum = UserDefaults.preferredPeripheralNum
					setSelectedNode(to: UserDefaults.preferredPeripheralNum)
				}
			}
			.onChange(of: accessoryManager.activeDeviceNum) { oldDevice, newDevice in
				if newDevice == nil {
					// The transport dropped — often just the radio rebooting after a config
					// save, not a real device change. preferredNodeNum tracks
					// UserDefaults.preferredPeripheralNum (see the onChange above), which a
					// reboot doesn't touch, so leave it alone: zeroing it here collapsed the
					// Configure/Radio/Device/Module/Logging sections every time a save
					// rebooted the node, even though it's still the preferred node. Only the
					// remote-admin target is genuinely invalid without a live link.
					selectedNode = 0
				} else if oldDevice != newDevice {
					// Physical connection changed — any prior remote admin session is invalid
					preferredNodeNum = Int(newDevice!)
					selectedNode = Int(newDevice!)
				}
			}
			.onAppear {
				// If the selection hasn't be initialized yet, try to initalize it.
				// If we are not fully connected yet, then setSelectedNode will
				// not select the node and it will remain 0
				refreshNodes()
				if self.preferredNodeNum <= 0 {
					self.preferredNodeNum = UserDefaults.preferredPeripheralNum
					setSelectedNode(to: UserDefaults.preferredPeripheralNum)
				}
			}
			.task(id: router.rootTab) {
				// Refresh the node snapshot on a gentle cadence, and only while Settings is
				// the frontmost tab — the stale snapshot is invisible from other tabs, this
				// task re-fires on every tab switch (so the guard comes first), and switching
				// here restarts it for an immediate refresh.
				guard router.rootTab == .radio else { return }
				refreshNodes()
				while !Task.isCancelled {
					do {
						try await Task.sleep(for: .seconds(2))
					} catch {
						break
					}
					guard !Task.isCancelled else { break }
					refreshNodes()
				}
			}
			.navigationTitle("Radio")
		}
	}

	func setSelectedNode(to nodeNum: Int) {
		guard nodeSnapshot(for: nodeNum) != nil else {
			selectedNode = 0
			return
		}

		if sortedNodes.count > 1 {
			if selectedNode == 0 {
				self.selectedNode = Int(accessoryManager.isConnected ? nodeNum : 0)
			}
		} else {
			self.selectedNode = Int(accessoryManager.isConnected ? nodeNum: 0)
		}
	}

	private func handleSelectedNodeChange(_ newValue: Int) {
		guard selectedNode > 0,
			let destinationNode = liveNode(for: newValue),
			let connectedNode = liveNode(for: preferredNodeNum),
			let fromUser = connectedNode.user,
			connectedNode.myInfo != nil,
			let toUser = destinationNode.user else { return }

		preferredNodeNum = Int(connectedNode.num)
		Task {
			_ = try await accessoryManager.requestDeviceMetadata(fromUser: fromUser, toUser: toUser)
			Task { @MainActor in
				Logger.mesh.info("Sent node metadata request from node details")
			}
		}
	}
}
