//
//  ConnectionBar.swift
//  Meshtastic
//

import SwiftUI

/// Says that no radio is connected, with the way to fix it. Shows nothing while one is.
struct ConnectionBar: View {
	@EnvironmentObject private var accessoryManager: AccessoryManager
	@Environment(\.openRadio) private var openRadio

	var body: some View {
		if !accessoryManager.isConnected, let openRadio {
			HStack(spacing: 12) {
				if accessoryManager.isConnecting {
					ProgressView()
					Text(accessoryManager.isPairingWithNewRadio ? "Pairing with your radio" : "Connecting to your radio")
				} else {
					Text("No radio connected")
				}
				Spacer(minLength: 8)
				Button(accessoryManager.isConnecting ? "Show" : "Connect", action: openRadio)
					.buttonStyle(KeyButtonStyle(isSelected: !accessoryManager.isConnecting))
			}
			.font(.alt(.subheadline))
			.foregroundStyle(AltColor.text)
			.padding(.horizontal, 16)
			.padding(.vertical, 8)
			.background(AltColor.surface)
			.overlay(alignment: .bottom) { AltColor.line.frame(height: 1) }
		}
	}
}
