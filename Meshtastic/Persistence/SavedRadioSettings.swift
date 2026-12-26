//
//  SavedRadioSettings.swift
//  Meshtastic
//
//  A copy of a radio's settings, kept in this device's keychain when a firmware update opens,
//  and compared with what the radio reports once it's back.
//

import Foundation
import MeshtasticProtobufs
import OSLog
import Security
import SwiftData

/// What a radio no longer has, compared with its saved copy.
struct MissingRadioSettings: Equatable {
	var channels: [String] = []
	/// The preset, frequency slot or region is different.
	var radio = false
	var name = false
	/// The radio's own security key is different, so direct messages to it fail until people have the new one.
	var identity = false

	var isEmpty: Bool { channels.isEmpty && !radio }

	init(channels: [String] = [], radio: Bool = false, name: Bool = false, identity: Bool = false) {
		self.channels = channels
		self.radio = radio
		self.name = name
		self.identity = identity
	}

	/// Only channels and the radio settings count as a loss. The name and key are reported with them.
	init(saved: DeviceProfile, current: DeviceProfile) {
		let have = Set(Self.channels(in: current).map(Self.key))
		channels = Self.channels(in: saved)
			.filter { !have.contains(Self.key($0)) }
			.map { $0.name.isEmpty ? String(localized: "Primary", comment: "A radio's main channel, when it has no name") : $0.name }
		let was = saved.config.lora, now = current.config.lora
		if saved.config.hasLora, current.config.hasLora {
			radio = was.usePreset != now.usePreset || was.channelNum != now.channelNum || was.region != now.region
				|| was.overrideFrequency != now.overrideFrequency
			if was.usePreset {
				radio = radio || was.modemPreset != now.modemPreset
			} else {
				radio = radio || was.bandwidth != now.bandwidth || was.spreadFactor != now.spreadFactor || was.codingRate != now.codingRate
			}
		}
		name = !saved.longName.isEmpty && saved.longName != current.longName
		let key = saved.config.security.publicKey
		identity = !key.isEmpty && !saved.config.security.privateKey.isEmpty && key != current.config.security.publicKey
	}

	static func channels(in profile: DeviceProfile) -> [ChannelSettings] {
		(try? MeshtasticChannelURL.parse(profile.channelURL))?.channelSet.settings ?? []
	}

	private static func key(_ channel: ChannelSettings) -> String {
		"\(channel.name)|\(channel.psk.base64EncodedString())"
	}
}

struct SavedRadioSettings: Codable, Equatable {
	let nodeNum: Int64
	let date: Date
	/// A serialized `DeviceProfile`. Holds channel keys and the radio's private key.
	let profile: Data
	/// Set when an update starts, and cleared once the radio is back with everything or the person says no.
	var awaitingCheck = false

	var deviceProfile: DeviceProfile? { try? DeviceProfile(serializedBytes: profile) }
}

/// Where the copies go. The keychain in the app; a dictionary in tests.
protocol RadioSettingsStore {
	func read(_ key: String) -> String?
	func write(_ value: String, key: String) -> Bool
}

struct KeychainRadioSettingsStore: RadioSettingsStore {
	func read(_ key: String) -> String? {
		KeychainHelper.standard.read(key: key, synchronizable: false)
	}

	/// Stays on this device, and out of iCloud Keychain and backups moved to another one.
	func write(_ value: String, key: String) -> Bool {
		KeychainHelper.standard.save(
			key: key,
			value: value,
			accessibility: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
			synchronizable: false
		) == errSecSuccess
	}
}

@MainActor
final class RadioSettingsKeeper: ObservableObject {
	static let shared = RadioSettingsKeeper()

	struct Loss: Equatable {
		let nodeNum: Int64
		let missing: MissingRadioSettings
	}

	/// The connected radio came back from an update without some of its settings.
	@Published private(set) var loss: Loss?
	private let store: RadioSettingsStore

	init(store: RadioSettingsStore = KeychainRadioSettingsStore()) {
		self.store = store
	}

	func saved(for nodeNum: Int64) -> SavedRadioSettings? {
		guard let text = store.read(Self.key(nodeNum)), let data = text.data(using: .utf8) else { return nil }
		return try? JSONDecoder().decode(SavedRadioSettings.self, from: data)
	}

	/// Keeps a copy of the radio's settings. False when there is nothing complete enough to keep.
	///
	/// A copy still waiting to be checked is left alone, and a radio that has already lost its
	/// channels doesn't replace the copy that still has them.
	@discardableResult
	func keep(_ profile: DeviceProfile, nodeNum: Int64, date: Date = Date()) -> Bool {
		let channels = MissingRadioSettings.channels(in: profile)
		guard !channels.isEmpty, profile.config.hasLora else { return false }
		if let old = saved(for: nodeNum), let oldProfile = old.deviceProfile {
			let keepsMore = Self.looksReset(channels) && !Self.looksReset(MissingRadioSettings.channels(in: oldProfile))
			if old.awaitingCheck || keepsMore { return true }
		}
		guard let data = try? profile.serializedData() else { return false }
		return write(SavedRadioSettings(nodeNum: nodeNum, date: date, profile: data))
	}

	/// An update is starting: compare the radio with its copy when it's next back.
	func expectUpdate(nodeNum: Int64) {
		guard var copy = saved(for: nodeNum), !copy.awaitingCheck else { return }
		copy.awaitingCheck = true
		write(copy)
	}

	/// The radio has just sent its whole configuration.
	func check(_ current: DeviceProfile, nodeNum: Int64) {
		guard var copy = saved(for: nodeNum), copy.awaitingCheck, let profile = copy.deviceProfile else {
			loss = nil
			return
		}
		let missing = MissingRadioSettings(saved: profile, current: current)
		if missing.isEmpty {
			copy.awaitingCheck = false
			write(copy)
			loss = nil
		} else {
			loss = Loss(nodeNum: nodeNum, missing: missing)
		}
	}

	/// The person doesn't want them back. The copy stays, under Firmware & backup.
	func dismissLoss() {
		if let loss, var copy = saved(for: loss.nodeNum) {
			copy.awaitingCheck = false
			write(copy)
		}
		loss = nil
	}

	/// One unnamed channel on the public key is what a radio has out of the box.
	static func looksReset(_ channels: [ChannelSettings]) -> Bool {
		channels.count == 1 && channels[0].name.isEmpty && channels[0].psk.count <= 1
	}

	private static func key(_ nodeNum: Int64) -> String { "radio-settings-\(nodeNum)" }

	@discardableResult
	private func write(_ copy: SavedRadioSettings) -> Bool {
		guard let data = try? JSONEncoder().encode(copy), let text = String(data: data, encoding: .utf8) else { return false }
		let written = store.write(text, key: Self.key(copy.nodeNum))
		if !written { Logger.data.error("Couldn't save the radio's settings to the keychain") }
		return written
	}
}
