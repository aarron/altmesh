import SwiftUI
import SwiftData

/// What stands between the reader and this radio's settings, or whose settings they are when it
/// isn't their own. Says nothing for the connected radio: Radio already names it.
struct ConfigHeader<T>: View {
	@EnvironmentObject var accessoryManager: AccessoryManager

	let title: String
	let config: KeyPath<NodeInfoEntity, T?>
	let node: NodeInfoEntity?
	/// Loads a remote radio's settings. The connected radio's load through `loadsConnectedConfig`.
	let onAppear: () -> Void

	var body: some View {
		if let node {
			if node.num != accessoryManager.activeDeviceNum ?? 0 {
				let name = node.user?.localLongName ?? String(localized: "Unknown")
				if node.metadata == nil {
					notice("\(name) hasn't answered yet. It may be out of range, or it may not accept changes from your radio.")
				} else if node[keyPath: config] == nil {
					notice("Waiting for \(name) to send these settings.")
				} else {
					Text("Changing settings on \(name)")
						.onFirstAppear(onAppear)
				}
			}
		} else {
			notice("Connect your radio to change these.")
		}
	}

	private func notice(_ text: LocalizedStringKey) -> some View {
		Text(text)
			.font(.callout)
			.foregroundStyle(AltColor.textSecondary)
	}
}

extension View {
	/// Runs `action` once, when `node` is the connected radio.
	func loadsConnectedConfig(of node: NodeInfoEntity?, perform action: @escaping () -> Void) -> some View {
		modifier(ConnectedConfigLoader(node: node, action: action))
	}
}

private struct ConnectedConfigLoader: ViewModifier {
	@EnvironmentObject private var accessoryManager: AccessoryManager
	@State private var hasLoaded = false
	let node: NodeInfoEntity?
	let action: () -> Void

	func body(content: Content) -> some View {
		content.onChange(of: node != nil && node?.num == accessoryManager.activeDeviceNum, initial: true) { _, isConnected in
			guard isConnected, !hasLoaded else { return }
			hasLoaded = true
			action()
		}
	}
}

#Preview {
	ConfigHeader(
		title: "Bluetooth Configuration",
		config: \NodeInfoEntity.bluetoothConfig,
		node: nil,
		onAppear: { }
	)
	.environmentObject(AccessoryManager.shared)
}
