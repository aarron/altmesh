//
//  RootTab.swift
//  Meshtastic
//

import SwiftUI

/// The three tabs on screen. `NavigationState.Tab` names five places, which links, widgets and
/// restored state still use: Nodes shows both the list and the map, Radio both the connection
/// and the settings.
enum RootTab: String, CaseIterable, Identifiable {
	case messages, nodes, radio

	var id: String { rawValue }

	init(_ tab: NavigationState.Tab) {
		switch tab {
		case .messages: self = .messages
		case .nodes, .map: self = .nodes
		case .settings, .connect: self = .radio
		}
	}

	var title: LocalizedStringKey {
		switch self {
		case .messages: "Messages"
		case .nodes: "Nodes"
		case .radio: "Radio"
		}
	}

	var icon: AltIcon {
		switch self {
		case .messages: .messages
		case .nodes: .nodes
		case .radio: .radio
		}
	}
}

extension Router {
	/// Where the app opens: the conversations once a radio has been connected before, and Radio
	/// until then, since nothing else works without one.
	nonisolated static func launchTab(hasUsedRadio: Bool) -> NavigationState.Tab {
		hasUsedRadio ? .messages : .connect
	}

	var rootTab: RootTab { RootTab(selectedTab) }

	/// Opens the direct conversation with a node.
	func openConversation(withNode nodeNum: Int64) {
		messagesState = .directMessages(userNum: nodeNum)
		messagesSection = .directMessages()
		selectedTab = .messages
	}

	/// Shows a tab the way it was left, or takes it back to its first screen when it's already showing.
	func select(_ root: RootTab) {
		guard root != rootTab else {
			switch root {
			case .messages: popToRoot(tab: .messages)
			case .nodes: popToRoot(tab: selectedTab)
			case .radio: popToRoot(tab: .settings)
			}
			return
		}
		switch root {
		case .messages: selectedTab = .messages
		case .nodes: selectedTab = lastNodesTab
		case .radio: selectedTab = settingsPath.isEmpty ? .connect : .settings
		}
	}
}

extension EnvironmentValues {
	/// Opens Radio. Set on Messages and Nodes; nil elsewhere, so the status readout is only a
	/// button where tapping it goes somewhere.
	@Entry var openRadio: (@MainActor () -> Void)?
}
