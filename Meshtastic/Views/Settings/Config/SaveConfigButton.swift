import SwiftUI

struct SaveConfigButton: View {
	@EnvironmentObject var accessoryManager: AccessoryManager
	@State private var isPresentingSaveConfirm = false
	let node: NodeInfoEntity?
	@Binding var hasChanges: Bool
	let confirmationMessage: String
	let onConfirmation: () -> Void

	init(
		node: NodeInfoEntity?,
		hasChanges: Binding<Bool>,
		confirmationMessage: String = String(localized: "Your radio restarts after saving."),
		onConfirmation: @escaping () -> Void
	) {
		self.node = node
		_hasChanges = hasChanges
		self.confirmationMessage = confirmationMessage
		self.onConfirmation = onConfirmation
	}
	
	var body: some View {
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
				let nodeName = node?.user?.localLongName ?? "Unknown".localized
				Button(String(localized: "Save to \(nodeName)", comment: "Confirms writing settings to the named radio")) {
					onConfirmation()
				}
			} message: {
				Text(confirmationMessage)
			}
			// Tints the dialog's actions, not the button above.
			.tint(.accentColor)
		}
	}
}

#Preview {
	SaveConfigButton(node: nil, hasChanges: .constant(true), onConfirmation: { })
		.environmentObject(AccessoryManager.shared)
}
