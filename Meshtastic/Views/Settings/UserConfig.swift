//
//  User.swift
//  Meshtastic Apple
//
//  Copyright (c) Garth Vander Houwen 6/27/22.
//
import SwiftData
import MeshtasticProtobufs
import SwiftUI

struct UserConfig: View {
	
	@Environment(\.modelContext) private var context
	@EnvironmentObject var accessoryManager: AccessoryManager
	@Environment(\.dismiss) private var goBack
	
	var node: NodeInfoEntity?
	
	enum Field: Hashable {
		case frequencyOverride
	}
	
	@State private var isPresentingFactoryResetConfirm: Bool = false
	@State private var isPresentingSaveConfirm: Bool = false
	@State var hasChanges = false
	@State var shortName = ""
	@State var longName: String = ""
	@State var callSign: String = ""
	@State var hamLongName: String = ""
	@State var isUnmessagable: Bool = false
	@State var isLicensed = false
	@State var overrideDutyCycle = false
	@State var overrideFrequency: Float = 0.0
	@State var txPower = 0
	@FocusState var focusedField: Field?
	
	public var minimumVersion = "2.6.9"
	/// From this version a radio stores peers in `NodeInfoLite`, which holds 24 bytes of long
	/// name rather than 39.
	private let minimumCompactNameVersion = "2.8.0"
	let floatFormatter = frequencyOverrideFormatter
	
	/// Bytes the radio being edited will keep of a long name.
	private var longNameLimit: Int {
		NodeNameLimits.longNameBytes(
			storesCompactNames: accessoryManager.checkIsVersionSupported(forVersion: minimumCompactNameVersion)
		)
	}

	var body: some View {
		
		AltForm {
			Section {
				
				if isLicensed {
					VStack(alignment: .leading) {
						HStack {
							Text("Call Sign")
							TextField("Call Sign", text: $callSign)
								.onChange(of: callSign) {
									callSign = HamName.limitCallSign(callSign.withoutVariationSelectors)
									longName = HamName(callSign: callSign, longName: hamLongName).composed
								}
						}
						Text("Up to 7 characters.")
							.foregroundStyle(AltColor.textSecondary)
							.font(.footnote)
						if callSign.isEmpty {
							Label("Call Sign must not be empty", systemImage: "exclamationmark.square")
								.foregroundColor(.red)
						}
						HStack {
							Text("Long Name")
							TextField("Long Name", text: $hamLongName)
								.onChange(of: hamLongName) {
									hamLongName = HamName.limitLongName(hamLongName.withoutVariationSelectors)
									longName = HamName(callSign: callSign, longName: hamLongName).composed
								}
						}
						Text("Optional. Up to 14 characters.")
							.foregroundStyle(AltColor.textSecondary)
							.font(.footnote)
					}
					.keyboardType(.default)
					.disableAutocorrection(true)
				} else {
					VStack(alignment: .leading) {
						HStack {
							Text("Long Name")
							// Limit through the binding, not onChange: onAppear assigns the stored
							// name straight to the state, and trimming there would shorten a name
							// the radio is perfectly happy with and mark the form dirty before the
							// user has touched anything.
							TextField("Long Name", text: Binding(
								get: { longName },
								set: { typed in
									longName = NodeNameLimits.trimmed(
										typed.withoutVariationSelectors, toBytes: longNameLimit
									)
								}
							))
							.onChange(of: longName) {
								if longName.contains("📵") {
									isUnmessagable = true
								}
							}
						}
						Text("What people see in their lists. Up to \(longNameLimit) characters, or fewer with emoji.")
							.foregroundStyle(AltColor.textSecondary)
							.font(.footnote)
					}
					.keyboardType(.default)
					.disableAutocorrection(true)
				}
				VStack(alignment: .leading) {
					HStack {
						Text("Short Name")
						TextField("Short Name", text: $shortName)
							.foregroundStyle(AltColor.textSecondary)
							.onChange(of: shortName) {
								let newValue = shortName.withoutVariationSelectors
								let totalBytes = newValue.utf8.count
								// Only mess with the value if it is too big
								if totalBytes > 4 {
									// If too long, drop the last thing entered
									shortName = String(shortName.dropLast())
								} else if shortName != newValue {
									// If not too long, make sure the stripped
									// variant is placed back in text field if necessary
									shortName = newValue
								}
							}
							.foregroundStyle(AltColor.textSecondary)
					}
					.keyboardType(.default)
					.disableAutocorrection(true)
					Text("Your tag on the map and in chats. Four letters or one emoji.")
						.foregroundStyle(AltColor.textSecondary)
						.font(.footnote)
				}
				VStack(alignment: .leading) {
					Toggle("Doesn't read messages", isOn: $isUnmessagable)
						.toggleStyle(SwitchToggleStyle(tint: .accentColor))
						.disabled(!accessoryManager.checkIsVersionSupported(forVersion: minimumVersion))
					Text("For a relay or sensor nobody watches. Others won't be offered a way to message it.")
						.foregroundStyle(AltColor.textSecondary)
						.font(.footnote)
				}
				// Only manage ham mode for the locally connected node
				if node?.num ?? 0 > 0 && node?.num ?? 0 == accessoryManager.activeDeviceNum ?? 0 {
					Toggle(isOn: $isLicensed) {
						Text("Licensed Operator")
					}
					.toggleStyle(SwitchToggleStyle(tint: .accentColor))
					if isLicensed {
						
						Text("For licensed amateur radio operators. Check your local rules before you transmit.")
							.foregroundStyle(AltColor.textSecondary)
							.font(.footnote)
						Text("This turns off encryption, so anyone can read your messages. It also uses your call sign as your name, sends it every 10 minutes, and lets you set your own frequency and power.")
							.foregroundStyle(AltColor.textSecondary)
							.font(.footnote)
						
						HStack {
							Text("Frequency")
							Spacer()
							TextField("Frequency Override", value: $overrideFrequency, formatter: floatFormatter)
								.multilineTextAlignment(.trailing)
								#if !os(visionOS)
								.toolbar {
									ToolbarItemGroup(placement: .keyboard) {
										Button("Dismiss") {
											focusedField = nil
										}
										.font(.subheadline)
									}
								}
								#endif
								.keyboardType(.decimalPad)
								.dismissesKeyboardOnScroll()
								.focused($focusedField, equals: .frequencyOverride)
						}
						Stepper("Power \(txPower) dBm", value: $txPower, in: 1...30, step: 1)
					}
				}
			}
		}
		.disabled(!accessoryManager.isConnected)
		.safeAreaInset(edge: .bottom, alignment: .center) {
			HStack(spacing: 0) {
				if accessoryManager.isConnected && hasChanges {
					Button("Save") {
						isPresentingSaveConfirm = true
					}
					.buttonStyle(KeyButtonStyle(isSelected: true))
					.padding(.bottom)
					.hostedConfirmation(
						"Save these changes?",
						isPresented: $isPresentingSaveConfirm,
						titleVisibility: .visible
					) {
						Button("Save to \(node?.user?.localLongName ?? String(localized: "Unknown"))") {
							if isLicensed && !HamName.hasCallSign(callSign) {
								return
							}
							
							let connectedUser = getUser(id: accessoryManager.activeDeviceNum ?? -1, context: context)
							let connectedNode = getNodeInfo(id: accessoryManager.activeDeviceNum ?? -1, context: context)
							if node != nil && connectedNode != nil {
								
								if !isLicensed {
									var u = User()
									u.shortName = shortName
									u.longName = longName
									u.isUnmessagable = isUnmessagable
									
									Task {
										_ = try await accessoryManager.saveUser(config: u, fromUser: connectedUser, toUser: node!.user!)
										Task { @MainActor in
											hasChanges = false
											goBack()
										}
									}
								} else {
									var ham = HamParameters()
									ham.shortName = shortName
									// ham.isUnmessagable = isUnmessagable
									ham.callSign = callSign
									ham.longName = hamLongName
									ham.txPower = Int32(txPower)
									ham.frequency = overrideFrequency
									Task {
										_ = try await accessoryManager.saveLicensedUser(ham: ham, fromUser: connectedUser, toUser: node!.user!)
										Task { @MainActor in
											hasChanges = false
											goBack()
										}
									}
								}
							}
						}
					} message: {
						Text("Your radio restarts after saving.")
					}
				}
			}
		}
		.navigationTitle("Name")
		.toolbar {
			ToolbarItem(placement: .topBarTrailing) {
				ConnectedDevice(deviceConnected: accessoryManager.isConnected, name: accessoryManager.activeConnection?.device.shortName ?? "?")
			}
		}
		.onAppear {
			self.shortName = node?.user?.shortName ?? ""
			self.longName = node?.user?.longName ?? ""
			let hamName = HamName(composed: longName)
			self.callSign = hamName.callSign
			self.hamLongName = hamName.longName
			self.isUnmessagable = node?.user?.unmessagable ?? false
			self.isLicensed = node?.user?.isLicensed ?? false
			self.txPower = Int(node?.loRaConfig?.txPower ?? 0)
			self.overrideFrequency = node?.loRaConfig?.overrideFrequency ?? 0.00
			self.hasChanges = false
		}
		.onChange(of: shortName) { oldShort, newShort in
			if oldShort != newShort && newShort != node?.user?.shortName ?? "Unknown" { hasChanges = true }
		}
		.onChange(of: longName) { oldLong, newLong in
			if oldLong != newLong && newLong != node?.user?.longName ?? "Unknown" { hasChanges = true }
		}
		.onChange(of: isUnmessagable) { oldIsUnmessagable, newIsUnmessagable in
			if oldIsUnmessagable != newIsUnmessagable && newIsUnmessagable != node?.user?.unmessagable ?? true { hasChanges = true }
		}
		.onChange(of: isLicensed) { _, newIsLicensed in
			if let user = node?.user {
				if newIsLicensed != user.isLicensed {
					hasChanges = true
					if newIsLicensed {
						longName = HamName.forOnboarding(longName)
					} else {
						longName = HamName.forUnlicensing(longName)
					}
					let hamName = HamName(composed: longName)
					callSign = hamName.callSign
					hamLongName = hamName.longName
				}
			}
		}
		.onChange(of: overrideFrequency) {
			if isLicensed { hasChanges = true }
		}
		.onChange(of: txPower) {
			if isLicensed { hasChanges = true }
		}
	}
}

#Preview {
	UserConfig(node: nil)
		.environmentObject(AccessoryManager.shared)
		.modelContainer(PersistenceController.preview.container)
}
