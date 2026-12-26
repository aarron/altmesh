//
//  AppLinkTests.swift
//  MeshtasticTests
//

import Foundation
import Testing
@testable import Meshtastic

@Suite("App links")
struct AppLinkTests {

	@Test("Reads its own scheme and Meshtastic's", arguments: ["altmesh:///nodes", "ALTMESH:///nodes", "meshtastic:///nodes"])
	func handled(value: String) throws {
		let url = try #require(URL(string: value))
		#expect(AppLink.handles(url))
		#expect(Router.isRoutable(url))
	}

	@Test("Leaves other schemes alone")
	func unhandled() throws {
		let url = try #require(URL(string: "https://meshtastic.org/e/#abc"))
		#expect(!AppLink.handles(url))
		#expect(AppLink.own(url) == url)
	}

	@Test("Rewrites a Meshtastic link to its own scheme and keeps the rest")
	func own() throws {
		let url = try #require(URL(string: "meshtastic:///nodes?nodenum=42&metrics=environment"))
		#expect(AppLink.own(url).absoluteString == "altmesh:///nodes?nodenum=42&metrics=environment")
	}

	@Test("The scheme it writes is the one it registers")
	func registered() throws {
		let types = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])
		let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
		#expect(schemes == [AppLink.scheme])
	}
}
