//
//  About.swift
//  Meshtastic
//
//  Copyright(c) Garth Vander Houwen 10/6/22.
//
import SwiftUI

struct AboutMeshtastic: View {

	var body: some View {
		AltList {
			Section {
				LabeledContent("Version", value: "\(Bundle.main.appVersionLong) (\(Bundle.main.appBuild))")
				Link("Source code", destination: URL(string: "https://github.com/aarron/altmesh")!)
			}
			Section {
				Link("Meshtastic for Apple", destination: URL(string: "https://github.com/meshtastic/Meshtastic-Apple")!)
				Link("Documentation", destination: URL(string: "https://meshtastic.org/docs/getting-started")!)
			} header: {
				Text("Based on")
			} footer: {
				Text("Independent of the Meshtastic project. Licensed under GPL 3.0. Meshtastic® is a trademark of Meshtastic LLC.")
			}
		}
		.navigationTitle("About")
		.navigationBarTitleDisplayMode(.inline)
	}
}

#Preview {
	NavigationView {
		AboutMeshtastic()
	}
}
