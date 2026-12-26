//
//  NodesTab.swift
//  Meshtastic
//

import SwiftUI

/// The nodes as a list or on the map. Both stay loaded once shown, so switching keeps the
/// scroll position, the map's region and any open node. Search and filters are shared.
struct NodesTab: View {
	@EnvironmentObject private var router: Router
	@State private var hasShownList = false
	@State private var hasShownMap = false

	private var showsMap: Bool { router.lastNodesTab == .map }

	var body: some View {
		#if targetEnvironment(macCatalyst)
		// On the Mac both would put their toolbar items in the window's one toolbar.
		if showsMap {
			MeshMapMK(router: router)
		} else {
			NodeList()
		}
		#else
		ZStack {
			if hasShownList || !showsMap {
				NodeList()
					.opacity(showsMap ? 0 : 1)
					.allowsHitTesting(!showsMap)
					.accessibilityHidden(showsMap)
					.onAppear { hasShownList = true }
			}
			if hasShownMap || showsMap {
				MeshMapMK(router: router)
					.opacity(showsMap ? 1 : 0)
					.allowsHitTesting(showsMap)
					.accessibilityHidden(!showsMap)
					.onAppear { hasShownMap = true }
			}
		}
		#endif
	}
}

/// The List and Map keys in the middle of the bar, in the same place on both views.
struct NodesViewSwitch: View {
	@EnvironmentObject private var router: Router

	var body: some View {
		KeySwitch(
			options: [(value: NavigationState.Tab.nodes, title: "List" as LocalizedStringKey), (value: .map, title: "Map" as LocalizedStringKey)],
			selection: Binding(
				get: { router.lastNodesTab },
				set: { router.selectedTab = $0 }
			)
		)
	}
}
