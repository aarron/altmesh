//
//  AppLink.swift
//  Meshtastic
//

import Foundation

/// The URL schemes the app understands. AltMesh registers and writes `altmesh:`, so its own
/// links never open the Meshtastic app when both are installed. It still reads `meshtastic:`,
/// which radios, tags and provisioning tools print.
enum AppLink {
	static let scheme = "altmesh"
	static let upstreamScheme = "meshtastic"

	static func handles(_ url: URL) -> Bool {
		let scheme = url.scheme?.lowercased()
		return scheme == Self.scheme || scheme == upstreamScheme
	}

	/// The same link in the app's own scheme, for handing to the system to open.
	static func own(_ url: URL) -> URL {
		guard handles(url), var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
		components.scheme = scheme
		return components.url ?? url
	}
}
