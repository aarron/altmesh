//
//  Connect.swift
//  Meshtastic Apple
//
//  Copyright(c) Garth Vander Houwen 8/18/21.
//

import SwiftUI
import MapKit
@preconcurrency import SwiftData
import CoreLocation
import CoreBluetooth
import MeshtasticProtobufs
import OSLog

/// Reads of the connected node that are safe after the store it came from is gone.
enum Connect {
	/// Returns `node` only while it is still a live SwiftData object (`modelContext != nil`),
	/// otherwise nil. Reading attributes on a faulted/detached `@Model` traps, so callers gate
	/// every read through this. Static + value-in/value-out so it can be unit-tested directly.
	static func liveNode(_ node: NodeInfoEntity?) -> NodeInfoEntity? {
		guard let node, node.modelContext != nil, !node.isDeleted else { return nil }
		return node
	}

	/// The user a shutdown should be sent to, or nil when the shutdown must be safely skipped.
	///
	/// Resolved at confirm time — never captured ahead of the dialog — so a faulted/detached
	/// `@Model` is gated by `liveNode` rather than trapping (the #2006 crash class). It also
	/// verifies the live node still matches `expectedNum`, the identity captured when the menu was
	/// opened: the dialog deliberately survives connection changes, so without this check a radio
	/// switch between the long-press and tapping "Shutdown Node?" would shut down the newly
	/// connected node instead of the one the user chose.
	static func shutdownTarget(for node: NodeInfoEntity?, expectedNum: Int64?) -> UserEntity? {
		guard let expectedNum, let live = liveNode(node), live.num == expectedNum else { return nil }
		return live.user
	}
}

/// The list on Radio: the connected radio, or the ones nearby, above the settings rows it's given.
/// Settings owns the navigation stack around it.
struct RadioList<Rows: View>: View {
	
	@Environment(\.modelContext) private var context
	@EnvironmentObject var accessoryManager: AccessoryManager
	@EnvironmentObject var lockdown: LockdownCoordinator
	@Environment(\.openURL) private var openURL
	@EnvironmentObject private var router: Router
	/// Searching settings replaces everything above the rows with the results.
	let isSearching: Bool
	@ViewBuilder let rows: () -> Rows
	@State private var node: NodeInfoEntity?
	/// From the radio's last telemetry, for when it hasn't reported its battery since connecting.
	@State private var battery: Int32?
	@State private var firmwareUpdateNotice: FirmwareUpdateNotice?
	/// The update started from the Connect notice. Kept apart from the notice, which clears when
	/// the radio disconnects; the update disconnects it on purpose and the sheet has to stay up.
	@State private var firmwareUpdatePlan: FirmwareUpdatePlan?
	@State private var restoreRequest: RestoreRequest?
	@State private var showSecurityVersionNag = false
	@ObservedObject private var manualConnections = ManualConnectionList.shared
	@ObservedObject private var nymeaProvisioning = NymeaProvisioningManager.shared
	@Environment(\.scenePhase) private var scenePhase
	@Environment(\.eventFirmwarePresentation) private var eventPresentation
	@Environment(\.openEventFirmwareInfo) private var openEventFirmwareInfo
	@Environment(\.openRadioSetup) private var openRadioSetup
	@State private var pendingNymeaDevice: NymeaDiscoveredDevice?
	@State private var isSwitchingRadio = false
	@State private var showingSwitchFailure = false
	@State private var showingSwitchRadio = false
	/// Radios the app connects to only when asked.
	@AppStorage(UserDefaults.manualReconnectKey) private var manualReconnectIds = ""
	@State private var showingShutdownConfirm = false
	@State private var showingShareContactQR = false
	/// The connected node as a plain protobuf value, copied when the share menu item is tapped.
	/// The sheet outlives the row it was opened from, and reading a faulted @Model after a
	/// reconnect traps, so nothing SwiftData-backed is held here.
	@State private var shareContactNode: NodeInfo?
	/// Stable identity of the node whose context menu opened the shutdown dialog, captured at tap
	/// time so the confirmation can't drift to a different node if the connection changes first.
	@State private var pendingShutdownNodeNum: Int64?
	private var sortedAvailableDevices: [Device] {
		accessoryManager.devices.sorted { lhs, rhs in
			let preferredId = UserDefaults.preferredPeripheralId
			let lhsIsPreferred = lhs.id.uuidString == preferredId
			let rhsIsPreferred = rhs.id.uuidString == preferredId

			if lhsIsPreferred != rhsIsPreferred {
				return lhsIsPreferred
			}

			return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
		}
	}

	/// The connected node, but only while it's still a live SwiftData object.
	///
	/// `node` is cached in `@State` and survives across connection state changes, so after a
	/// disconnect/reconnect or node switch — which recreate the ModelContext/container — the
	/// cached reference can become faulted or detached. Reading any real attribute on a faulted
	/// `@Model` traps (`_SD_get_faulting_backingdata` → `SIGTRAP`), and because the Connect tab
	/// is always mounted and re-renders on `accessoryManager` state changes, that trap fires
	/// during render. `modelContext` is safe metadata (nil on a detached/deleted object), so
	/// gating every read through this accessor prevents the crash. (Same guard pattern as #1944.)
	private var safeNode: NodeInfoEntity? {
		Connect.liveNode(node)
	}

	/// The connected radio's LoRa preset, or "Custom" when it uses its own modem settings.
	/// Nil until the radio has sent its LoRa config, or if `node` is not the active radio.
	private var presetName: String? {
		guard let node = safeNode,
			  node.num == accessoryManager.activeDeviceNum,
			  let loRaConfig = node.loRaConfig,
			  loRaConfig.modelContext != nil else { return nil }
		if !loRaConfig.usePreset {
			return String(localized: "Custom", comment: "LoRa preset shown when the radio uses its own modem settings")
		}
		return ModemPresets(rawValue: Int(loRaConfig.modemPreset))?.description
	}

	/// The connected radio reported no LoRa region. Read from the manager, which the radio's
	/// config and the app's own LoRa saves keep current.
	private var isUnsetRegion: Bool {
		accessoryManager.connectedLoRaRegionCode == RegionCodes.unset.rawValue
	}

	var body: some View {
			AltList {
				if !isSearching {
					Section {
						// One row whatever the connection state. Each part used to be its own row, and the
						// rows came and went independently while connecting, which could leave the list's
						// row count out of step with UIKit's and crash (#3196).
						VStack(alignment: .leading, spacing: 14) {
							panel
							connectionActions
						}
						// The list rounds off this row's corners; this keeps the panel and keys clear of them.
						.padding(.vertical, 18)
						.listRowInsets(EdgeInsets())
						.listRowBackground(Color.clear)
						.listRowSeparator(.hidden)
					}
					MissingSettingsNotice(request: $restoreRequest)
					if let firmwareUpdateNotice, accessoryManager.isConnected {
						Section {
							FirmwareUpdateConnectNotice(
								notice: firmwareUpdateNotice,
								onUpdate: startFirmwareUpdate,
								onOpen: { openFirmwareUpdateDestination(firmwareUpdateNotice) }
							)
							.listRowBackground(AltColor.surface)
						}
					}
					if !(accessoryManager.isConnected || accessoryManager.isConnecting) {
						nearbyRadios
					}
				}
				rows()
			}
			.altScreen()
			.restoreSettingsSheet($restoreRequest)
			.hostedSheet(isPresented: $showingSwitchRadio) {
				SwitchRadio(currentName: accessoryManager.activeConnection?.device.longName ?? accessoryManager.activeConnection?.device.name ?? "") { device in
					Task {
						await performRadioSwitch(device, isSwitchingRadio: $isSwitchingRadio, accessoryManager: accessoryManager, router: router)
					}
				}
			}
			.disabled(isSwitchingRadio)
			.overlay {
				if isSwitchingRadio {
					ZStack {
						Color.black.opacity(0.2)
							.ignoresSafeArea()

						VStack(spacing: 14) {
							ProgressView()
								.controlSize(.large)
							Text("Switching Radio")
								.font(.headline)
						}
						.padding(.horizontal, 28)
						.padding(.vertical, 22)
						.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
					}
				}
			}
			.onChange(of: accessoryManager.radioSwitchFailure) { _, failure in
				if failure != nil { showingSwitchFailure = true }
			}
			.hostedAlert("Radio Not Switched", isPresented: $showingSwitchFailure) {
				Button("OK", role: .cancel) { accessoryManager.radioSwitchFailure = nil }
			} message: {
				Text(accessoryManager.radioSwitchFailure ?? "")
			}
			// Attached to the list (not the connected-device subtree, which unmounts
			// on disconnect) so the confirmation survives a connection state change between
			// the long-press and the user tapping "Shutdown Node?".
			.hostedConfirmation(
				"Are you sure?",
				isPresented: $showingShutdownConfirm,
				titleVisibility: .visible
			) {
				Button("Shutdown Node?", role: .destructive) {
					Task {
						// Resolve the target at confirm time rather than capturing it ahead of the
						// dialog: a cached @Model can fault if the context is recreated (disconnect/
						// reconnect, node switch) while the dialog is up, and reading a faulted model
						// traps. shutdownTarget gates on modelContext != nil and verifies the live
						// node still matches the identity captured when the menu was opened, so the
						// shutdown can't drift to a node connected after the long-press.
						guard let user = Connect.shutdownTarget(for: node, expectedNum: pendingShutdownNodeNum) else {
							Logger.mesh.warning("Shutdown skipped: no live connected node or connection changed")
							return
						}
						do {
							try await accessoryManager.sendShutdown(fromUser: user, toUser: user)
						} catch {
							Logger.mesh.error("Shutdown Failed: \(error)")
						}
					}
				}
			}
			// Attached here for the same reason as the dialog above: the connected-device
			// row unmounts on disconnect, which would tear the sheet down with it.
			.hostedSheet(isPresented: $showingShareContactQR) {
				if let shareContactNode {
					// This menu only ever shows on the connected radio, which is verified by
					// definition.
					ShareContactQRDialog(manuallyVerified: true, node: shareContactNode)
				}
			}
		.hostedSheet(item: $firmwareUpdatePlan) { plan in
			switch plan.file.firmwareType {
			case .otaZip:
				NRFDFUSheet(
					firmwareToFlash: plan.file.localUrl,
					bootloaderAdvice: plan.bootloaderAdvice,
					platformioTarget: plan.firmwareTarget,
					usbFirmware: plan.usbFirmware,
					onOpenBluetoothSettings: plan.blocksBluetoothUpdate ? {
						router.selectedTab = .settings
						router.settingsPath = [.bluetooth]
					} : nil
				)
					.environment(\.firmwareUpdateRadio, plan.radio)
					// An update has to keep running and can't be backed out of mid-transfer, which a page
					// on the cinema screen can't promise; it runs in the app window.
					.hostedWindowOnly()
			case .bin:
				ESP32OTAIntroSheet(binFileURL: plan.file.localUrl)
					.environment(\.firmwareUpdateRadio, plan.radio)
					.hostedWindowOnly()
			case .uf2:
				// Never planned: the phone only installs DFU zips and OTA bins.
				EmptyView()
			}
		}
		.hostedSheet(isPresented: $showSecurityVersionNag) {
			SecurityVersionNag(minimumSecureVersion: accessoryManager.securityVersion, version: accessoryManager.activeConnection?.device.firmwareVersion ?? "?.?.?")
				.presentationDetents([.large])
				.presentationDragIndicator(.automatic)
		}
		.onChange(of: self.accessoryManager.state) { _, state in
			if state != .subscribed {
				node = nil
				firmwareUpdateNotice = nil
			}
			refreshConnectedNodeState()
		}
		.hostedSheet(item: $pendingNymeaDevice, onDismiss: {
			updateNymeaDiscovery()
		}) { device in
			WifiProvisioningView(preselectedDevice: device)
		}
		.onAppear {
			updateNymeaDiscovery()
			refreshConnectedNodeState()
		}
		.onDisappear { nymeaProvisioning.stopDiscovery() }
		// A confirmed connect link for a TCP radio.
		.onReceive(router.$pendingTCPConnection) { connection in
			guard let connection else { return }
			router.pendingTCPConnection = nil
			Task { await connectManually(connection, transportType: .tcp, isSwitchingRadio: $isSwitchingRadio, accessoryManager: accessoryManager, router: router) }
		}
		.onChange(of: scenePhase) { _, _ in updateNymeaDiscovery() }
		.onChange(of: accessoryManager.isConnected) { _, _ in updateNymeaDiscovery() }
		.onChange(of: accessoryManager.isConnecting) { _, _ in updateNymeaDiscovery() }
	}

	// MARK: - Panel

	private var isActive: Bool { accessoryManager.isConnected || accessoryManager.isConnecting }

	private var panel: some View {
		let device = isActive ? accessoryManager.activeConnection?.device : nil
		let node = safeNode
		return RadioPanel(
			shortName: device == nil ? nil : node?.user?.shortName ?? device?.shortName,
			longName: device.map { ($0.num.flatMap(NodeDisplayNameStore.displayName(for:)) ?? $0.longName) ?? $0.name },
			status: status,
			battery: device == nil ? nil : node?.batteryLevel ?? battery,
			readings: device.map { readings(device: $0, node: node) } ?? []
		)
	}

	private var status: RadioPanel.Status {
		switch accessoryManager.state {
		case .subscribed:
			return .init(isLive: true, text: String(localized: "Connected"))
		case .retrievingDatabase(let count):
			guard let total = accessoryManager.expectedNodeDBSize, total > 0 else {
				return .init(text: String(localized: "Loading nodes (\(count))", comment: "Progress while the app copies the radio's node list"), isBusy: true)
			}
			return .init(
				text: String(localized: "Loading nodes (\(min(count, total)) of \(total))", comment: "Progress while the app copies the radio's node list"),
				progress: Double(count) / Double(total),
				isBusy: true
			)
		case .retrying(let attempt, let maxAttempts):
			return .init(text: String(localized: "Connecting, try \(attempt) of \(maxAttempts)", comment: "The app is trying again to connect to the radio"), isBusy: true)
		default:
			if accessoryManager.isConnected { return .init(isLive: true, text: String(localized: "Connected")) }
			if accessoryManager.isConnecting {
				let text = accessoryManager.isPairingWithNewRadio ? String(localized: "Pairing", comment: "The phone and a radio it hasn't used before are setting up Bluetooth") : String(localized: "Connecting")
				return .init(text: text, isBusy: true)
			}
			return .init(text: String(localized: "No radio connected"))
		}
	}

	private func readings(device: Device, node: NodeInfoEntity?) -> [RadioPanel.Reading] {
		var result: [RadioPanel.Reading] = []
		if let presetName, let region = RegionCodes(rawValue: accessoryManager.connectedLoRaRegionCode ?? 0), region != .unset {
			result.append(.init(id: "band", title: String(localized: "Preset", comment: "Radio display: the LoRa region and modem preset in use"), value: "\(region.topic) \(presetName)"))
		}
		var link = device.transportType.plainName
		if device.transportType == .ble, let strength = device.getSignalStrength() {
			link += ", " + Self.name(of: strength)
		}
		result.append(.init(id: "link", title: String(localized: "Link", comment: "Radio display: how the phone is connected to the radio"), value: link))
		if let version = node?.metadata?.firmwareVersion {
			result.append(.init(id: "firmware", title: String(localized: "Firmware"), value: version))
		}
		return result
	}

	static func name(of strength: BLESignalStrength) -> String {
		switch strength {
		case .weak: String(localized: "weak signal", comment: "Bluetooth signal between the phone and the radio")
		case .normal: String(localized: "fair signal", comment: "Bluetooth signal between the phone and the radio")
		case .strong: String(localized: "good signal", comment: "Bluetooth signal between the phone and the radio")
		}
	}

	@ViewBuilder
	private var connectionActions: some View {
		if isActive {
			// A radio with no region cannot talk to anyone. Not offered while the radio is locked,
			// which has to be dealt with first.
			if isUnsetRegion, !lockdown.isBlockingSession, let deviceNum = accessoryManager.activeDeviceNum {
				Text("This radio can't send or receive until you choose the region you're in.")
					.font(.callout)
					.foregroundStyle(AltColor.fault)
					.fixedSize(horizontal: false, vertical: true)
				Button {
					openRadioSetup(deviceNum)
				} label: {
					Text("Set up radio").frame(maxWidth: .infinity)
				}
				.buttonStyle(KeyButtonStyle(isSelected: true))
			}
			if accessoryManager.isConnecting, accessoryManager.isPairingWithNewRadio {
				Text("If your phone asks for a PIN, enter the radio's PIN. Pairing can take up to 90 seconds and works best close to the radio.")
					.font(.callout)
					.foregroundStyle(AltColor.textSecondary)
					.fixedSize(horizontal: false, vertical: true)
			}
			HStack(spacing: 8) {
				if accessoryManager.isConnected {
					Button {
						showingSwitchRadio = true
					} label: {
						Text("Switch radio").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
					}
					.buttonStyle(KeyButtonStyle())
				}
				if accessoryManager.allowDisconnect {
					Button {
						disconnect()
					} label: {
						Text(accessoryManager.isConnected ? "Disconnect" : "Cancel").lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
					}
					.buttonStyle(KeyButtonStyle())
				}
				if safeNode != nil { moreMenu }
			}
			if accessoryManager.firmwareEdition.isEvent, eventPresentation != nil {
				Button {
					openEventFirmwareInfo()
				} label: {
					Text(eventPresentation?.info.displayName ?? accessoryManager.firmwareEdition.name)
						.frame(maxWidth: .infinity)
				}
				.buttonStyle(KeyButtonStyle())
			}
		} else if let lastError = accessoryManager.lastConnectionError as? Error {
			Text(lastError.localizedDescription)
				.font(.callout)
				.foregroundStyle(AltColor.fault)
				.fixedSize(horizontal: false, vertical: true)
		}
	}

	private var moreMenu: some View {
		Menu {
			if accessoryManager.isConnected {
				Button {
					router.navigate(toSetting: .shareQRCode)
				} label: {
					Label("Share channels", systemImage: "square.and.arrow.up")
				}
			}
			if accessoryManager.isConnected, let device = accessoryManager.activeConnection?.device, device.transportType == .ble {
				// A toggle here shows as unavailable under the menu's button style, so the item
				// names what tapping it does.
				let reconnects = UserDefaults.reconnectsAutomatically(to: device.id, stored: manualReconnectIds)
				Button {
					manualReconnectIds = UserDefaults.manualReconnectIds(manualReconnectIds, setting: device.id, reconnects: !reconnects)
				} label: {
					if reconnects {
						Label("Stop reconnecting automatically", systemImage: "arrow.triangle.2.circlepath")
					} else {
						Label("Reconnect automatically", systemImage: "arrow.triangle.2.circlepath")
					}
				}
			}
			if let node = safeNode {
				if ShareContactQR.canShareContact(for: node) {
					Button {
						// The node captured when the menu opened can fault before the tap lands, and it
						// can lose its key in between, which would make a QR code of nothing.
						guard let live = Connect.liveNode(node),
							  ShareContactQR.canShareContact(for: live) else { return }
						shareContactNode = live.toProto()
						showingShareContactQR = true
					} label: {
						Label("Share my contact", systemImage: "qrcode")
					}
				}
				if !lockdown.isBlockingSession, let deviceNum = accessoryManager.activeDeviceNum {
					Button {
						openRadioSetup(deviceNum)
					} label: {
						Label("Guided setup", systemImage: "checklist")
					}
				}
				if accessoryManager.allowDisconnect {
					Button(role: .destructive) {
						// Reading a node that faulted since the menu opened would trap (#2006).
						pendingShutdownNodeNum = Connect.liveNode(node)?.num
						showingShutdownConfirm = true
					} label: {
						Label("Turn off radio", systemImage: "power")
					}
				}
			}
		} label: {
			AltIconView(.more)
		}
		.menuStyle(.button)
		.buttonStyle(KeyButtonStyle())
		.accessibilityLabel(String(localized: "More", comment: "VoiceOver: menu with more actions for the connected radio"))
	}

	private func disconnect() {
		guard accessoryManager.allowDisconnect else { return }
		Task { try await accessoryManager.disconnect() }
	}

	// MARK: - Nearby radios

	@ViewBuilder
	private var nearbyRadios: some View {
		Section {
			// The system "Bluetooth is turned off" alert is suppressed (#2162), so this is the only
			// thing that says why no radios appear (#2175). Shown with any found over the network.
			if accessoryManager.isBluetoothPoweredOff {
				BluetoothPoweredOffRow()
					.listRowBackground(AltColor.surface)
			}
			ForEach(sortedAvailableDevices) { device in
				DeviceConnectRow(device: device, isSwitchingRadio: $isSwitchingRadio)
			}
			if sortedAvailableDevices.isEmpty, !accessoryManager.isBluetoothPoweredOff {
				HStack(spacing: 12) {
					ProgressView()
					Text("Looking for radios. Make sure yours is on and close by.")
						.font(.callout)
						.foregroundStyle(AltColor.textSecondary)
				}
				.listRowBackground(AltColor.surface)
			}
			ManualConnectionMenu(isSwitchingRadio: $isSwitchingRadio)
				.listRowBackground(AltColor.surface)
		} header: {
			SectionTitle("Nearby radios")
		}
		if !manualConnections.connectionsList.isEmpty {
			Section {
				ForEach(manualConnections.connectionsList) { device in
					DeviceConnectRow(device: device, isSwitchingRadio: $isSwitchingRadio)
						#if targetEnvironment(macCatalyst)
						.contextMenu {
							Button {
								manualConnections.remove(device: device)
							} label: {
								Label("Delete", systemImage: "trash")
							}
						}
						#endif
				}
				.onDelete { offsets in
					manualConnections.remove(atOffsets: offsets)
				}
			} header: {
				SectionTitle("Saved addresses")
			}
		}
		// Devices broadcasting the nymea-networkmanager service (mPWRD-OS), found by the passive
		// scan started in .onAppear.
		if !nymeaProvisioning.discoverable.isEmpty {
			Section {
				ForEach(nymeaProvisioning.discoverable) { device in
					NymeaDeviceConnectRow(device: device) {
						pendingNymeaDevice = device
					}
				}
			} header: {
				SectionTitle("Wi-Fi setup")
			}
		}
	}

	/// Starts nymea passive discovery only when the Connect view is foreground-visible
	/// and the app has no primary transport in flight; otherwise stops it.
	private func updateNymeaDiscovery() {
		let canScan = scenePhase == .active
			&& !accessoryManager.isConnected
			&& !accessoryManager.isConnecting
			&& pendingNymeaDevice == nil
			&& !UserDefaults.firstLaunch
		if canScan {
			nymeaProvisioning.startDiscovery()
		} else {
			nymeaProvisioning.stopDiscovery()
		}
	}

	@MainActor
	private func refreshConnectedNodeState() {
		guard let deviceNum = accessoryManager.activeDeviceNum,
		      UserDefaults.preferredPeripheralId.count > 0,
		      accessoryManager.state == .subscribed else {
			firmwareUpdateNotice = nil
			return
		}

		var fetchNodeInfoRequest = FetchDescriptor<NodeInfoEntity>(
			predicate: #Predicate<NodeInfoEntity> { $0.num == deviceNum }
		)
		fetchNodeInfoRequest.fetchLimit = 1

		do {
			node = try context.fetch(fetchNodeInfoRequest).first
			battery = node?.latestDeviceMetrics?.batteryLevel
		} catch {
			node = nil
			firmwareUpdateNotice = nil
			Logger.data.error("💥 Error fetching node info: \(error.localizedDescription, privacy: .public)")
			return
		}

		refreshFirmwareUpdateNotice()
		if let firmwareVersion = accessoryManager.activeConnection?.device.firmwareVersion, firmwareVersion != "?.?.?" && !firmwareVersion.isEmpty {
			let meetsMinimumVersion = accessoryManager.checkIsVersionSupported(forVersion: accessoryManager.minimumVersion)
			let meetsSecurityVersion = accessoryManager.checkIsVersionSupported(forVersion: accessoryManager.securityVersion)
			showSecurityVersionNag = meetsMinimumVersion && !meetsSecurityVersion
		}
	}

	@MainActor
	private func refreshFirmwareUpdateNotice() {
		firmwareUpdateNotice = FirmwareUpdateNotifier.notice(accessoryManager: accessoryManager)
	}

	/// Downloads the newest stable build if needed, then opens the update screen. Falls back to
	/// the Firmware Updates page when there's no file the phone can install.
	@MainActor
	private func startFirmwareUpdate() async throws {
		guard var plan = FirmwareUpdateNotifier.updatePlan(accessoryManager: accessoryManager) else {
			if let firmwareUpdateNotice {
				openFirmwareUpdateDestination(firmwareUpdateNotice)
			}
			return
		}
		if plan.file.status != .downloaded {
			try await plan.file.download()
		}
		// The download can outlast the connection. If the radio it was for is gone, or another
		// radio is connected now, don't open the update for the wrong one.
		guard accessoryManager.isConnected, accessoryManager.activeDeviceNum == plan.nodeNum else { return }
		// The pairing mode can change while the file downloads; read it again for the sheet.
		if plan.file.firmwareType == .otaZip {
			let pairingMode = getNodeInfo(id: plan.nodeNum, context: accessoryManager.context)?.bluetoothConfig?.mode
			plan.blocksBluetoothUpdate = NRFUpdateOffers.blocksBluetoothUpdate(pairingMode: pairingMode)
		}
		if let node = getNodeInfo(id: plan.nodeNum, context: accessoryManager.context),
		   RadioSettingsKeeper.shared.keep(node.exportDeviceProfile(), nodeNum: plan.nodeNum) {
			plan.savedSettingsNodeNum = plan.nodeNum
		}
		firmwareUpdatePlan = plan
	}

	@MainActor
	private func openFirmwareUpdateDestination(_ notice: FirmwareUpdateNotice) {
		guard let url = notice.actionURL else { return }
		if AppLink.handles(url) {
			router.route(url: url)
		} else {
			openURL(url)
		}
	}
}

/// Inline "Bluetooth is off" row shown in Available Radios when `AccessoryManager
/// .isBluetoothPoweredOff` is true — i.e. the BLE transport's status has settled on
/// `.error(BLETransport.poweredOffStatusMessage)` (see #2161/#2163). The system "Bluetooth is
/// turned off" alert is intentionally suppressed (#2162), so this row is the only in-app
/// signal telling a BLE user why no devices are appearing. Tapping it opens Settings (#2175).
/// Not `private`: `SwiftUIViewSnapshotTests` renders it standalone for `docs/user/bluetooth.md`.
struct BluetoothPoweredOffRow: View {
	@Environment(\.openURL) private var openURL

	var body: some View {
		Button {
			if let url = URL(string: UIApplication.openSettingsURLString) {
				openURL(url)
			}
		} label: {
			HStack(alignment: .top, spacing: 10) {
				Image(systemName: "exclamationmark.triangle.fill")
					.foregroundColor(.orange)
					.accessibilityHidden(true)
				VStack(alignment: .leading, spacing: 2) {
					Text("Bluetooth is off")
						.font(.callout.weight(.semibold))
						.foregroundColor(.primary)
					Text("Turn on Bluetooth in Settings to see nearby radios.")
						.font(.caption)
						.foregroundColor(.secondary)
						.multilineTextAlignment(.leading)
						// Without this, the subtitle competes for space with the icon + Spacer inside
						// the HStack and can get compressed/truncated at larger Dynamic Type sizes
						// instead of wrapping and growing the row — matches FirmwareUpdateConnectNotice.
						.fixedSize(horizontal: false, vertical: true)
				}
				Spacer()
				Image(systemName: "chevron.right")
					.font(.caption)
					.foregroundColor(.secondary)
					.accessibilityHidden(true)
			}
			.padding(.vertical, 6)
		}
		.buttonStyle(.plain)
		.accessibilityElement(children: .combine)
		.accessibilityHint("Opens Settings")
	}
}

struct TransportIcon: View {
	var transportType: TransportType
	@EnvironmentObject var accessoryManager: AccessoryManager
	
	var body: some View {
		let transport = accessoryManager.transportForType(transportType)
		return HStack(spacing: 3.0) {
			if let icon = transport?.type.icon {
				icon
					.font(.title2)
					.foregroundColor(transport?.type == .ble ? Color.accentColor : Color.primary)
			} else {
				Image(systemName: "questionmark")
					.font(.title2)
			}
			Text(transport?.type.rawValue ?? "Unknown".localized)
				.font(.title3)
		}
	}
}

private struct FirmwareUpdateConnectNotice: View {
	let notice: FirmwareUpdateNotice
	/// Downloads the firmware and opens the update screen.
	let onUpdate: () async throws -> Void
	/// Opens Firmware Updates, or the Flasher for radios the phone can't update.
	let onOpen: () -> Void

	@State private var isDownloading = false
	@State private var downloadFailed = false

	var body: some View {
		switch notice.installMethod {
		case .appOTA:
			updateRow
		case .flasher:
			Button(action: onOpen) {
				HStack(alignment: .top, spacing: 12) {
					icon
					text
					Spacer(minLength: 8)
					Image(systemName: "chevron.right")
						.font(.footnote)
						.foregroundColor(.secondary)
						.padding(.top, 4)
						.accessibilityHidden(true)
				}
				.padding(.vertical, 6)
			}
			.buttonStyle(.plain)
			.accessibilityElement(children: .combine)
			.accessibilityHint(notice.accessibilityHint)
		}
	}

	private var updateRow: some View {
		HStack(alignment: .top, spacing: 12) {
			icon
			VStack(alignment: .leading, spacing: 10) {
				text
					.accessibilityElement(children: .combine)
				if downloadFailed {
					Text("Couldn't download the firmware. Check your internet connection and try again.")
						.font(.footnote)
						.foregroundColor(.red)
						.fixedSize(horizontal: false, vertical: true)
				}
				HStack(spacing: 10) {
					Button {
						Task { await update() }
					} label: {
						if isDownloading {
							HStack(spacing: 6) {
								ProgressView()
									.controlSize(.small)
								Text("Downloading")
							}
						} else {
							Text("Update")
						}
					}
					.buttonStyle(.borderedProminent)
					.tint(.accentFill)
					.disabled(isDownloading)
					Button(action: onOpen) {
						Text("Other Versions")
					}
					.buttonStyle(.bordered)
					.accessibilityHint(notice.accessibilityHint)
				}
				.controlSize(.small)
				// Rounded rectangles, not capsules. Bordered styles also keep each tap to its
				// own button; plain buttons in one list row would all fire together.
				.buttonBorderShape(.roundedRectangle(radius: 8))
			}
			Spacer(minLength: 0)
		}
		.padding(.vertical, 6)
	}

	private var icon: some View {
		Image(systemName: FirmwareUpdateNotice.symbolName)
			.font(.title3)
			.foregroundColor(.accentColor)
			.padding(.top, 2)
			.accessibilityHidden(true)
	}

	private var text: some View {
		VStack(alignment: .leading, spacing: 2) {
			Text("Firmware update available")
				.font(.callout)
				.fontWeight(.semibold)
				.foregroundColor(.primary)
			Text(notice.connectMessage)
				.font(.footnote)
				.foregroundColor(.secondary)
				.fixedSize(horizontal: false, vertical: true)
		}
	}

	private func update() async {
		isDownloading = true
		downloadFailed = false
		defer { isDownloading = false }
		do {
			try await onUpdate()
		} catch is CancellationError {
		} catch {
			downloadFailed = true
		}
	}
}

struct ManualConnectionMenu: View {

	@EnvironmentObject var accessoryManager: AccessoryManager
	@EnvironmentObject private var router: Router
	@Environment(\.modelContext) private var context
	@Binding var isSwitchingRadio: Bool

	private struct IterableTransport: Identifiable {
		let id: UUID
		let icon: Image
		let title: String
		let transport: any Transport
	}
	
	private var transports: [IterableTransport]
	
	init(isSwitchingRadio: Binding<Bool>) {
		self._isSwitchingRadio = isSwitchingRadio
		self.transports = AccessoryManager.shared.transports.filter { $0.supportsManualConnection }.map { transport in
			IterableTransport(id: UUID(), icon: transport.type.icon, title: transport.type.rawValue, transport: transport)
		}
	}
	
	@State private var selectedTransport: IterableTransport?
	@State private var showAlert: Bool = false
	@State private var connectionString = ""

	var body: some View {
		Menu {
			ForEach(transports) { transport in
				Button {
					self.selectedTransport = transport
					self.showAlert = true
				} label: {
					Label(title: { Text(transport.title)}, icon: { transport.icon })
				}
			}
		} label: {
			HStack(spacing: 14) {
				AltIconView(.plus)
				Text("Connect by address")
					.font(.alt(.body))
			}
			.foregroundStyle(AltColor.accent)
			.frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
		}.hostedFormAlert("Address of the radio", isPresented: $showAlert, presenting: selectedTransport) { selectedTransport in
			// This continues to be quick and dirty. A better system is needed.
			TextField("Enter hostname[:port]", text: $connectionString)
				.keyboardType(.URL)
				.autocapitalization(.none)
				.disableAutocorrection(true)
				.onChange(of: connectionString) { _, newValue in
					// Filter to only allow valid characters for hostname/IP:port
					let allowedCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:")
					let filtered = String(newValue.unicodeScalars.filter { allowedCharacters.contains($0) })
					if filtered != newValue {
						connectionString = filtered
					}
				}
			
			Button("OK", action: {
				if !connectionString.isEmpty {
					Task {
						await connectManually(connectionString, transportType: selectedTransport.transport.type, isSwitchingRadio: $isSwitchingRadio, accessoryManager: accessoryManager, router: router)
					}
				}
			})
		}
	}
}

/// A radio to connect to. The whole row is the button.
struct DeviceConnectRow: View {
	@EnvironmentObject var accessoryManager: AccessoryManager
	@EnvironmentObject private var router: Router
	let device: Device
	@Binding var isSwitchingRadio: Bool

	var body: some View {
		Button(action: connect) {
			DeviceRowLabel(device: device, action: "Connect")
		}
		.buttonStyle(.plain)
		.listRowBackground(AltColor.surface)
		.listRowSeparatorTint(AltColor.line)
		.accessibilityElement(children: .combine)
	}

	private var isPreferred: Bool { UserDefaults.preferredPeripheralId == device.id.uuidString }

	private func connect() {
		Task {
			if !UserDefaults.preferredPeripheralId.isEmpty, !isPreferred {
				await performRadioSwitch(device, isSwitchingRadio: $isSwitchingRadio, accessoryManager: accessoryManager, router: router)
			} else {
				try? await accessoryManager.connect(to: device)
			}
		}
	}
}

/// A radio's name, how it's reached and its signal, and what tapping it does.
struct DeviceRowLabel: View {
	let device: Device
	let action: LocalizedStringKey

	var body: some View {
		HStack(spacing: 14) {
			AltIconView(.radio)
				.foregroundStyle(AltColor.accent)
			VStack(alignment: .leading, spacing: 2) {
				Text(device.name.addingVariationSelectors)
					.font(.alt(.body, weight: .medium))
					.foregroundStyle(AltColor.text)
				Text(detail)
					.font(.footnote)
					.foregroundStyle(AltColor.textSecondary)
			}
			Spacer(minLength: 8)
			Text(action)
				.font(.alt(.subheadline, weight: .medium))
				.foregroundStyle(AltColor.accent)
				.fixedSize()
		}
		.padding(.vertical, 4)
		.contentShape(Rectangle())
	}

	private var isPreferred: Bool { UserDefaults.preferredPeripheralId == device.id.uuidString }

	private var detail: String {
		var parts: [String] = []
		if isPreferred { parts.append(String(localized: "Used last", comment: "The radio in the list that was connected most recently")) }
		parts.append(device.transportType.plainName)
		if let strength = device.getSignalStrength() {
			// Pairing needs a steadier link than finding the radio does.
			if strength == .weak, device.transportType == .ble, !UserDefaults.isPairedPeripheral(device.id) {
				parts.append(String(localized: "weak signal, move closer to pair", comment: "Bluetooth signal to a radio the phone hasn't paired with"))
			} else {
				parts.append(RadioList<EmptyView>.name(of: strength))
			}
		}
		if device.isManualConnection, let name = device.longName ?? device.shortName { parts.append(name) }
		return parts.joined(separator: " · ")
	}
}

/// A section heading in the app's type.
struct SectionTitle: View {
	private let title: Text

	init(_ title: LocalizedStringKey) { self.title = Text(title) }

	/// For a title that is already in the reader's language.
	init(verbatim title: String) { self.title = Text(verbatim: title) }

	var body: some View {
		title
			.font(.alt(.footnote, weight: .medium))
			.foregroundStyle(AltColor.textSecondary)
			.textCase(nil)
	}
}

/// Connects to a radio typed in by hand, or named by a connect link: reconnects when it is the
/// preferred radio, otherwise switches to it.
@MainActor
func connectManually(_ connectionString: String, transportType: TransportType, isSwitchingRadio: Binding<Bool>, accessoryManager: AccessoryManager, router: Router) async {
	guard let transport = accessoryManager.transportForType(transportType),
		  let device = transport.device(forManualConnection: connectionString) else {
		Logger.transport.error("🔗 Can't make a \(transportType.rawValue, privacy: .public) connection from \(connectionString, privacy: .private)")
		return
	}
	if UserDefaults.preferredPeripheralId == device.id.uuidString {
		try? await transport.manuallyConnect(toDevice: device)
	} else {
		await performRadioSwitch(device, isSwitchingRadio: isSwitchingRadio, accessoryManager: accessoryManager, router: router)
	}
}

@MainActor
func performRadioSwitch(_ device: Device, isSwitchingRadio: Binding<Bool>, accessoryManager: AccessoryManager, router: Router) async {
	isSwitchingRadio.wrappedValue = true

	await switchToDevice(
		device,
		accessoryManager: accessoryManager,
		appState: accessoryManager.appState,
		router: router,
		onRestoreComplete: {
			isSwitchingRadio.wrappedValue = false
		}
	)
}

// The caller resolves `currentNodeNum` BEFORE starting its switch flow. Re-deriving it
// here broke after the switch began writing the target's num into preferredPeripheralNum
// up front and disconnect nils activeDeviceNum — the "current" node resolved to the
// target and the backup was silently skipped on every switch, losing everything written
// since the previous backup.
/// Returns false when the current radio's data needed a backup and it failed. Callers clear the
/// store next, so they stop instead: the clear would delete that radio's messages for good.
@MainActor
@discardableResult
func backupCurrentDatabase(forTargetNode targetNodeNum: Int64?, currentNodeNum: Int64?, accessoryManager: AccessoryManager) async -> Bool {
	let currentNodeName = currentNodeNum.flatMap { num in
		accessoryManager.devices.first(where: { $0.num == num })?.longName
	}

	await MeshPackets.shared.flushDebouncedSaves()
	try? accessoryManager.context.save()

	if let currentNodeNum, currentNodeNum != targetNodeNum {
		Logger.backup.info("💾 Creating backup for current node \(currentNodeNum) before restore")
		let backupResult = await NodeBackupManager.shared.createBackup(
			forNode: currentNodeNum,
			deviceId: accessoryManager.connectedDeviceId,
			nodeName: currentNodeName
		)
		switch backupResult {
		case .success(let entry):
			Logger.backup.info("💾 Backup created: \(entry.fileSize) bytes for node \(currentNodeNum)")
		case .skipped(let reason):
			Logger.backup.error("💾 Backup failed: \(reason, privacy: .public)")
			return false
		case .noBackupFound:
			break
		}
	} else if currentNodeNum == targetNodeNum {
		Logger.backup.info("💾 Skipping current backup because target backup is for the active node")
	} else {
		Logger.backup.warning("💾 No current node num — skipping backup")
	}
	return true
}

/// The current radio's data could not be backed up, so nothing was cleared.
struct RadioSwitchBackupError: LocalizedError {
	var errorDescription: String? {
		String(localized: "This radio's messages and nodes could not be backed up, so nothing was deleted.")
	}
}

/// The store could not be emptied for another radio, so that radio's data was kept out of it.
struct RadioStoreResetError: LocalizedError {
	var errorDescription: String? {
		String(localized: "The app's database could not be reset for this radio. Close the app, open it again, and reconnect.")
	}
}

@MainActor
func backupCurrentAndRestoreDatabase(
	forNode targetNodeNum: Int64?,
	currentNodeNum: Int64?,
	accessoryManager: AccessoryManager,
	appState: AppState,
	router: Router,
	selectedTab: NavigationState.Tab,
	disconnectCurrentDevice: Bool = false
) async throws -> NodeBackupResult {
	guard await backupCurrentDatabase(forTargetNode: targetNodeNum, currentNodeNum: currentNodeNum, accessoryManager: accessoryManager) else {
		throw RadioSwitchBackupError()
	}

	if disconnectCurrentDevice, accessoryManager.allowDisconnect {
		Logger.backup.info("💾 Disconnecting current device before restore")
		try? await accessoryManager.disconnect()
	}

	// Every window drops the detail views that are about to point at a destroyed
	// store. Only the window that started the switch changes tab.
	appState.sceneRouters.popAllStacks()
	router.popAllStacks()
	router.selectedTab = selectedTab

	// Unmount every @Query holder (the gate replaces the tree AND the query-owning wrappers —
	// see ContentView.gatedContent / EventFirmwareTintScope) before touching the store. Stale
	// subscriptions process store-change notifications from ANY SwiftData save in the process
	// (TipKit's internal store saves on background queues) against the swapped-out container —
	// the switch-nodes SIGTRAP, Datadog 324bff02-6b22-11f1.
	//
	// The gate settles, swaps the tree without animation, and settles again before returning;
	// see `AppState.raiseDatabaseResetGate()` for why. It is counted, so a reset that overlaps
	// the switch cannot mount the views again while the switch is still working on the store.
	await appState.raiseDatabaseResetGate()
	defer { appState.lowerDatabaseResetGate() }

	await MeshPackets.shared.flushDebouncedSaves()

	// The clear is unconditional and IN PLACE, on the one process-lifetime container — a
	// switch must NEVER dump the new radio's nodes on top of the old radio's (nodes have no
	// owner column; the store is global). Deliberately no new container here:
	// replacing the container mints an immortal stale observer bridge — SwiftUI's
	// _SwiftData_SwiftUI bridges unregister from NotificationCenter only on dealloc and stay
	// retained after any amount of unmounting, so the next save's synchronous callout traps
	// in SwiftData (caught live in lldb: restore saves, and post-swap dump saves, on any
	// thread, gate up or down — every container-replacement variant died there). Keeping the
	// container's identity means every observer processes every save against the store it
	// actually belongs to. The mounted-view hazard that container recreation was introduced
	// for (#1922's "destroyed by ModelContext.reset") is covered by the reset gate above —
	// nothing is mounted during the clear — plus the databaseResetID remount below.
	let cleared = await MeshPackets.shared.clearDatabase(includeRoutes: false)
	if !cleared {
		// The per-model clear aborted part-way (e.g. a relationship constraint failed a batch
		// delete). A half-cleared store MUST NOT receive the next radio's dump, so escalate:
		// destroy the store files and reopen a guaranteed-empty container. This rare path
		// does replace the container (accepting the stale-bridge risk) because proceeding on
		// a half-cleared store is how one radio's nodes bleed into another's session.
		Logger.backup.error("💾 clearDatabase failed — escalating to store destruction before the switch")
		guard PersistenceController.shared.destroyStoreAndRecreateContainer() else {
			// Still on the old, half-cleared container. Stop before the restore or a connect.
			throw RadioStoreResetError()
		}
		// destroy… already recreated the container, so the escalation recreates exactly once
		// (every recreation mints a potential stale observer bridge).
		accessoryManager.rebindToCurrentContainer()
	}

	// The restore imports the backup's object graph into the SAME live container. With no
	// resolvable target node (first connect to a never-seen radio) there is no backup, and
	// the radio populates the now-empty store fresh.
	let restoreResult: NodeBackupResult
	if let targetNodeNum {
		restoreResult = await NodeBackupManager.shared.restoreFromBackup(
			forNode: targetNodeNum,
			into: PersistenceController.shared.container
		)
	} else {
		restoreResult = .noBackupFound
	}

	// The clear ran on the MeshPackets context and the restore imported through a separate
	// liveContext, neither of which the UI's main context observes — and a batch delete sends
	// no change notification, so the existing @Query views keep their previously-fetched
	// results (the previous node's nodes/pins linger; e.g. switching back to a local node
	// still shows the other node's map pins). Bumping databaseResetID re-identifies the root
	// view, forcing every @Query to re-execute its fetch and return only the restored data.
	appState.databaseResetID = UUID()

	return restoreResult
}

// MARK: - Node Switch Helper

/// Handles the full node-switch lifecycle: backup, clear, restore, connect.
///
/// Flow:
/// 1. Capture current node number
/// 2. Flush pending writes
/// 3. Create backup of current node's database (full SQLite file copy); stop here if it fails
/// 4. Disconnect from current device
/// 5. Clear database via MeshPackets actor (empties @Query results safely)
/// 6. Swap database files and recreate ModelContainer (full restore)
/// 7. Trigger UI reset so views rebind to the new container
/// 8. Connect to new device (radio sends updates on top of restored data)
@MainActor
func switchToDevice(
	_ device: Device,
	accessoryManager: AccessoryManager,
	appState: AppState,
	router: Router,
	onRestoreComplete: (@MainActor () -> Void)? = nil
) async {
	let resolvedTargetNodeNum = await NodeBackupManager.shared.resolveNodeNum(forPeripheralId: device.id.uuidString)
	let targetNodeNum = device.num ?? resolvedTargetNodeNum
	let currentNodeNum = accessoryManager.activeDeviceNum ?? {
		let num = Int64(UserDefaults.preferredPeripheralNum)
		return num > 0 ? num : nil
	}()
	Logger.backup.info("💾 Node switch — current: \(currentNodeNum.map { String($0) } ?? "nil", privacy: .public), target: \(targetNodeNum.map { String($0) } ?? "unknown", privacy: .public)")

	// The user's explicit choice IS the new preferred radio — record it at switch
	// initiation, not only deep in the connect flow (Step 5 writes it again on success).
	// When it moved only on a fully-successful connect, any failed switch left the OLD
	// preferred in place, so the error-path auto-reconnect bounced back to the previous
	// radio instead of retrying the node the user asked for — and that reconnect
	// (a plain connect, no clear) dumped the previous radio's nodes on top of the target's
	// freshly restored database. The node num moves with it (0 = unknown for a never-seen
	// radio) so nothing keyed on the num keeps pointing at the abandoned node.
	let previousPeripheralId = UserDefaults.preferredPeripheralId
	let previousPeripheralNum = UserDefaults.preferredPeripheralNum
	UserDefaults.preferredPeripheralId = device.id.uuidString
	UserDefaults.preferredPeripheralNum = Int(targetNodeNum ?? 0)

	// Mark the switch in flight so the disconnect's teardown doesn't re-arm discovery and
	// auto-connect can't launch a second connect + node dump while the store is mid-reset.
	accessoryManager.isSwitchingDevices = true
	defer {
		accessoryManager.isSwitchingDevices = false
		// closeConnection suppressed its usual discovery restart during the switch; if the
		// switch's connect didn't succeed, restart discovery now so devices reappear.
		if !accessoryManager.isConnected {
			accessoryManager.startDiscovery()
		}
	}

	// An endpoint we can't place yet may be the same radio reached another way (a hostname
	// and an IP for one TCP radio, or a BLE relay), and the same node number on both sides is
	// the same radio. Either way, keep the live store and reconnect: handleMyInfo checks the
	// radio that answers and backs up and clears the store if it belongs to a different one.
	// Clearing here instead loses everything written since the last backup.
	guard let targetNodeNum, targetNodeNum != currentNodeNum else {
		Logger.backup.info("💾 Keeping the live store; the radio's MyInfo decides whether it changes")
		if accessoryManager.allowDisconnect {
			try? await accessoryManager.disconnect()
		}
		router.popAllStacks()
		router.selectedTab = .connect
		onRestoreComplete?()
		clearNotifications()
		do {
			try await accessoryManager.connect(to: device, refreshDeviceHardwareFromAPI: true)
		} catch {
			Logger.backup.error("💾 Failed to connect to target: \(error.localizedDescription, privacy: .public)")
		}
		return
	}

	// A different, known radio: back up, disconnect, clear and restore its backup. The backup
	// comes before the disconnect so a failed one leaves the user where they were.
	let restoreResult: NodeBackupResult
	do {
		restoreResult = try await backupCurrentAndRestoreDatabase(
			forNode: targetNodeNum,
			currentNodeNum: currentNodeNum,
			accessoryManager: accessoryManager,
			appState: appState,
			router: router,
			selectedTab: .connect,
			disconnectCurrentDevice: true
		)
	} catch {
		Logger.backup.error("💾 Switch stopped before clearing: \(error.localizedDescription, privacy: .public)")
		UserDefaults.preferredPeripheralId = previousPeripheralId
		UserDefaults.preferredPeripheralNum = previousPeripheralNum
		accessoryManager.radioSwitchFailure = error.localizedDescription
		onRestoreComplete?()
		return
	}
	switch restoreResult {
	case .success:
		Logger.backup.info("💾 Backup restored for target node \(targetNodeNum, privacy: .public)")
	case .skipped(let reason):
		Logger.backup.warning("💾 Restore skipped: \(reason, privacy: .public)")
	case .noBackupFound:
		Logger.backup.info("💾 No backup for target node \(targetNodeNum, privacy: .public) — radio will populate fresh data")
	}

	onRestoreComplete?()

	// 8. Clear notifications and connect to new device
	clearNotifications()
	do {
		try await accessoryManager.connect(to: device, refreshDeviceHardwareFromAPI: true)
		Logger.backup.info("💾 Connected to target device successfully")
	} catch {
		Logger.backup.error("💾 Failed to connect to target: \(error.localizedDescription, privacy: .public)")
	}
}

// MARK: - Nymea (mPWRD-OS) discovery row

/// A row representing a discovered nymea-networkmanager device that needs Wi-Fi
/// provisioning. Tapping it begins the provisioning workflow targeted at the device.
struct NymeaDeviceConnectRow: View {
	let device: NymeaDiscoveredDevice
	let onSelect: () -> Void

	var body: some View {
		HStack {
			Image(systemName: "circle.fill")
				.foregroundColor(.gray)
			VStack(alignment: .leading) {
				Text(device.name).font(.callout)
				HStack(alignment: .center) {
					Image(systemName: "wifi.router")
						.foregroundColor(.accentColor)
					Text("Wi-Fi Setup")
						.font(.caption)
						.foregroundColor(.secondary)
				}.padding(.top, 3.0)
			}
			Spacer()
			SignalStrengthIndicator(signalStrength: rssiToSignalStrength(device.rssi))
		}
		.padding([.bottom, .top])
		.contentShape(Rectangle())
		.onTapGesture { onSelect() }
		.accessibilityElement(children: .combine)
		.accessibilityLabel(device.name)
		.accessibilityValue("\(String(localized: "Wi-Fi Setup")), \(signalStrengthAccessibilityDescription)")
		.accessibilityAddTraits(.isButton)
		.accessibilityAction {
			onSelect()
		}
	}

	private func rssiToSignalStrength(_ rssi: Int) -> BLESignalStrength {
		switch rssi {
		case ..<(-80): return .weak
		case -80 ..< -65: return .normal
		default: return .strong
		}
	}

	/// Mirrors `SignalStrengthIndicator.accessibilityDescription`. Combining this row into a
	/// single accessibility element (for the tap-gesture trait fix) replaces, rather than
	/// appends to, the indicator's own `.accessibilityValue` — so its "Signal strength
	/// weak/normal/strong" announcement has to be folded in here or VoiceOver users lose it.
	private var signalStrengthAccessibilityDescription: String {
		switch rssiToSignalStrength(device.rssi) {
		case .weak: return String(localized: "Signal strength weak")
		case .normal: return String(localized: "Signal strength normal")
		case .strong: return String(localized: "Signal strength strong")
		}
	}
}
