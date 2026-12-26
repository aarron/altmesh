//
//  SavedRadioSettingsTests.swift
//  MeshtasticTests
//

import CoreImage.CIFilterBuiltins
import Foundation
import MeshtasticProtobufs
import Testing
import UIKit
@testable import Meshtastic

private final class MemoryStore: RadioSettingsStore {
	var values: [String: String] = [:]
	var refusesWrites = false
	func read(_ key: String) -> String? { values[key] }
	func write(_ value: String, key: String) -> Bool {
		guard !refusesWrites else { return false }
		values[key] = value
		return true
	}
}

private func channel(_ name: String, _ key: Data) -> ChannelSettings {
	var settings = ChannelSettings()
	settings.name = name
	settings.psk = key
	return settings
}

private let publicKey = Data([1])
private let familyKey = Data(repeating: 7, count: 32)

private func profile(_ channels: [ChannelSettings], preset: Config.LoRaConfig.ModemPreset = .mediumFast, slot: UInt32 = 45) throws -> DeviceProfile {
	var profile = DeviceProfile()
	profile.longName = "Comm 1"
	profile.config.lora.usePreset = true
	profile.config.lora.region = .us
	profile.config.lora.modemPreset = preset
	profile.config.lora.channelNum = slot
	var set = ChannelSet()
	set.loraConfig = profile.config.lora
	set.settings = channels
	profile.channelURL = try MeshtasticChannelURL.urlString(for: set)
	return profile
}

@Suite("Saved radio settings")
@MainActor
struct SavedRadioSettingsTests {
	private let full = [channel("Primary", familyKey), channel("Family", familyKey)]
	private let blank = [channel("", publicKey)]

	@Test("A radio that comes back reset is reported, with what's missing")
	func reportsLoss() throws {
		let keeper = RadioSettingsKeeper(store: MemoryStore())
		#expect(keeper.keep(try profile(full), nodeNum: 1))
		keeper.expectUpdate(nodeNum: 1)
		var reset = try profile(blank, preset: .longFast, slot: 0)
		reset.longName = "Meshtastic 38b2"
		keeper.check(reset, nodeNum: 1)
		#expect(keeper.loss?.missing == MissingRadioSettings(channels: ["Primary", "Family"], radio: true, name: true))
	}

	@Test("Channels back but the preset still wrong is still a loss")
	func reportsPresetAlone() throws {
		let missing = MissingRadioSettings(saved: try profile(full), current: try profile(full, preset: .longFast, slot: 0))
		#expect(missing.channels.isEmpty)
		#expect(missing.radio)
		#expect(!missing.isEmpty)
	}

	@Test("A new security key is reported with the loss")
	func reportsIdentity() throws {
		var saved = try profile(full)
		saved.config.security.publicKey = Data(repeating: 1, count: 32)
		saved.config.security.privateKey = Data(repeating: 2, count: 32)
		var current = try profile(blank)
		current.config.security.publicKey = Data(repeating: 3, count: 32)
		#expect(MissingRadioSettings(saved: saved, current: current).identity)
	}

	@Test("Nothing is said when the update kept everything, or no update ran")
	func quietWhenIntact() throws {
		let keeper = RadioSettingsKeeper(store: MemoryStore())
		keeper.keep(try profile(full), nodeNum: 1)
		keeper.check(try profile(blank), nodeNum: 1)
		#expect(keeper.loss == nil, "no update was started")
		keeper.expectUpdate(nodeNum: 1)
		keeper.check(try profile(full), nodeNum: 1)
		#expect(keeper.loss == nil)
		#expect(keeper.saved(for: 1)?.awaitingCheck == false)
	}

	@Test("Restoring clears the notice; Not now does too, and keeps the copy")
	func clears() throws {
		let keeper = RadioSettingsKeeper(store: MemoryStore())
		keeper.keep(try profile(full), nodeNum: 1)
		keeper.expectUpdate(nodeNum: 1)
		keeper.check(try profile(blank), nodeNum: 1)
		keeper.check(try profile(full), nodeNum: 1)
		#expect(keeper.loss == nil)
		keeper.expectUpdate(nodeNum: 1)
		keeper.check(try profile(blank), nodeNum: 1)
		keeper.dismissLoss()
		keeper.check(try profile(blank), nodeNum: 1)
		#expect(keeper.loss == nil)
		#expect(keeper.saved(for: 1) != nil)
	}

	@Test("A reset radio, or one waiting to be checked, doesn't replace the good copy")
	func keepsGoodCopy() throws {
		let keeper = RadioSettingsKeeper(store: MemoryStore())
		keeper.keep(try profile(full), nodeNum: 1)
		let good = keeper.saved(for: 1)?.profile
		keeper.keep(try profile(blank), nodeNum: 1)
		#expect(keeper.saved(for: 1)?.profile == good)
		keeper.expectUpdate(nodeNum: 1)
		keeper.keep(try profile([channel("Other", familyKey)]), nodeNum: 1)
		#expect(keeper.saved(for: 1)?.profile == good)
	}

	@Test("Radios are kept apart, and an incomplete or refused copy isn't claimed as saved")
	func separateAndHonest() throws {
		let store = MemoryStore()
		let keeper = RadioSettingsKeeper(store: store)
		#expect(!keeper.keep(DeviceProfile(), nodeNum: 1))
		keeper.keep(try profile(full), nodeNum: 1)
		#expect(keeper.saved(for: 2) == nil)
		store.refusesWrites = true
		#expect(!keeper.keep(try profile(full), nodeNum: 2))
	}
}

@Suite("Finding a channel link")
struct ChannelLinkFinderTests {
	private func link(add: Bool = false) throws -> String {
		var set = ChannelSet()
		set.settings = [channel("Family", familyKey)]
		set.loraConfig.region = .us
		return try MeshtasticChannelURL.urlString(for: set, addChannels: add)
	}

	@Test("Takes a bare link, or one inside a note")
	func findsLink() throws {
		let text = try link()
		#expect(try ChannelLinkFinder.link(in: text).channelSet.settings.first?.name == "Family")
		#expect(try ChannelLinkFinder.link(in: "Our channels:\n(\(text))\nKeep private").channelSet.hasLoraConfig)
		#expect(try ChannelLinkFinder.link(in: link(add: true)).addChannels)
	}

	@Test("Refuses anything else", arguments: ["", "hello there", "https://example.com/e/#abc", "https://meshtastic.org/e/#", "https://meshtastic.org/docs"])
	func refuses(_ text: String) {
		#expect(throws: MeshtasticChannelURL.ParseError.self) { try ChannelLinkFinder.link(in: text) }
	}

	@Test("Reads the QR code in a picture")
	func readsPicture() throws {
		let text = try link()
		let filter = CIFilter.qrCodeGenerator()
		filter.message = Data(text.utf8)
		let output = try #require(filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)))
		let image = try #require(CIContext().createCGImage(output, from: output.extent))
		let size = CGSize(width: image.width + 80, height: image.height + 80)
		let data = UIGraphicsImageRenderer(size: size).pngData { context in
			UIColor.white.setFill()
			context.fill(CGRect(origin: .zero, size: size))
			UIImage(cgImage: image).draw(at: CGPoint(x: 40, y: 40))
		}
		#expect(ChannelLinkFinder.codes(in: data) == [text])
		#expect(ChannelLinkFinder.codes(in: Data()).isEmpty)
	}
}
