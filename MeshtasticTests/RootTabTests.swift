//
//  RootTabTests.swift
//  MeshtasticTests
//

import Foundation
import Testing
@testable import Meshtastic

@Suite("Root tabs", .serialized)
@MainActor
struct RootTabTests {

	@Test func everyScreenBelongsToATab() {
		#expect(RootTab(.messages) == .messages)
		#expect(RootTab(.nodes) == .nodes)
		#expect(RootTab(.map) == .nodes)
		#expect(RootTab(.connect) == .radio)
		#expect(RootTab(.settings) == .radio)
	}

	@Test func opensOnRadioUntilOneHasBeenUsed() {
		#expect(Router.launchTab(hasUsedRadio: false) == .connect)
		#expect(Router.launchTab(hasUsedRadio: true) == .messages)
	}

	@Test func nodesReturnsToTheViewLastShown() {
		let router = Router()
		router.selectedTab = .map
		router.select(.messages)
		#expect(router.rootTab == .messages)
		router.select(.nodes)
		#expect(router.selectedTab == .map)
	}

	@Test func openingRadioFromElsewhereKeepsTheOpenSetting() {
		let router = Router()
		router.navigate(toSetting: .lora)
		router.select(.messages)
		router.select(.radio)
		#expect(router.rootTab == .radio)
		#expect(router.settingsPath == [.lora])
	}

	@Test func openConversationShowsMessages() {
		let router = Router()
		router.openConversation(withNode: 42)
		#expect(router.selectedTab == .messages)
		#expect(router.messagesState == .directMessages(userNum: 42))
	}
}

@Suite("Conversation list")
struct ConversationOrderTests {

	private func conversation(_ id: Conversation.ID, _ seconds: TimeInterval?, archived: Bool = false) -> Conversation {
		Conversation(id: id, tag: "", title: "", date: seconds.map(Date.init(timeIntervalSince1970:)), isArchived: archived)
	}

	@Test func newestFirstThenEmptyThenArchived() {
		let sorted = Conversation.sorted([
			conversation(.channel(0), 10),
			conversation(.channel(1), nil),
			conversation(.channel(2), nil),
			conversation(.channel(-5), 99, archived: true),
			conversation(.direct(7), 20)
		])
		#expect(sorted.map(\.id) == [.direct(7), .channel(0), .channel(1), .channel(2), .channel(-5)])
	}

	@Test func filtersSplitChannelsFromPeople() {
		let channel = conversation(.channel(0), nil), person = conversation(.direct(1), nil)
		#expect(ConversationFilter.all.includes(channel) && ConversationFilter.all.includes(person))
		#expect(ConversationFilter.channels.includes(channel) && !ConversationFilter.channels.includes(person))
		#expect(!ConversationFilter.direct.includes(channel) && ConversationFilter.direct.includes(person))
	}
}

@Suite("Readouts")
struct ReadoutTests {

	@Test func meterLightsAtLeastOneSegmentForAnyLevel() {
		#expect(MeterView.litSegments(level: 0, of: 20) == 0)
		#expect(MeterView.litSegments(level: 0.01, of: 20) == 1)
		#expect(MeterView.litSegments(level: 0.5, of: 20) == 10)
		#expect(MeterView.litSegments(level: 1.4, of: 20) == 20)
		#expect(MeterView.litSegments(level: .nan, of: 20) == 0)
	}

	@Test func agesUseOneUnit() {
		let now = Date(timeIntervalSince1970: 1_000_000)
		#expect(ShortAge.text(since: now.addingTimeInterval(-59), now: now) == ShortAge.text(since: now, now: now))
		#expect(ShortAge.text(since: now.addingTimeInterval(-119), now: now).contains("1"))
		#expect(ShortAge.text(since: now.addingTimeInterval(-3 * 3600 - 1800), now: now).contains("3"))
	}

	@Test func hopsReadAsWords() {
		#expect(NodeReach.text(hopsAway: 0, viaMqtt: false) == String(localized: "Direct"))
		#expect(NodeReach.text(hopsAway: 3, viaMqtt: true) == NodeReach.text(hopsAway: 0, viaMqtt: true))
		// Through other nodes, the signal is the last relay's, not this node's.
		#expect(NodeReach.signal(snr: 5, hopsAway: 2, viaMqtt: false) == nil)
	}

	@Test func everySettingsGroupHasScreens() {
		for group in RadioGroupView.groups {
			#expect(!RadioGroupView.items(in: group).isEmpty)
		}
	}
}
