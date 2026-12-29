//
//  ConnectFailure.swift
//  Meshtastic
//
//  What to say when connecting to a radio fails after its retries, in place of "Too Many Retries".
//

@preconcurrency import CoreBluetooth
import Foundation

struct ConnectFailure: LocalizedError, Equatable {
	enum Reason: Equatable {
		/// The radio never answered the connect request.
		case noAnswer
		/// The link came up and went away again before the radio was ready.
		case dropped
		/// The link went away while the phone and radio were pairing.
		case droppedWhilePairing
		/// Pairing was still waiting, usually on the PIN, when time ran out.
		case pairingTimedOut
		case pinRejected
		/// The radio connected, then stopped sending its settings.
		case stoppedAnswering
		case unknown
	}

	let reason: Reason
	let weakSignal: Bool

	/// - Parameters:
	///   - cause: The error that failed the last attempt.
	///   - step: The connect step it failed in. Step 1 sets up the link and pairs.
	///   - wasPairing: The phone had not paired with this radio before.
	init(cause: Error?, step: Int?, wasPairing: Bool, weakSignal: Bool) {
		self.reason = Self.reason(cause: cause, step: step, wasPairing: wasPairing)
		self.weakSignal = weakSignal
	}

	static func reason(cause: Error?, step: Int?, wasPairing: Bool) -> Reason {
		guard let cause else { return .unknown }
		if BLEConnection.isPairingFailure(cause) { return .pinRejected }
		let inLinkSetup = (step ?? 0) <= 1
		if cause is SequentialSteps.SequentialStepError {
			if !inLinkSetup { return .stoppedAnswering }
			return wasPairing ? .pairingTimedOut : .noAnswer
		}
		let isDrop: Bool
		switch cause {
		case let cbError as CBError:
			isDrop = cbError.code == .connectionTimeout || cbError.code == .peripheralDisconnected
		case AccessoryError.disconnected, AccessoryError.connectionFailed:
			isDrop = true
		default:
			isDrop = false
		}
		guard isDrop else { return .unknown }
		return wasPairing && inLinkSetup ? .droppedWhilePairing : .dropped
	}

	var errorDescription: String? {
		let text: String
		switch reason {
		case .noAnswer:
			text = String(localized: "The radio didn't answer. It may be off, out of range, or connected to another phone or computer.")
		case .dropped:
			text = String(localized: "The connection dropped before the radio was ready. Move closer to it and try again.")
		case .droppedWhilePairing:
			text = String(localized: "The connection dropped while pairing. Move closer to the radio and try again.")
		case .pairingTimedOut:
			text = String(localized: "Pairing didn't finish in time. Try again and enter the PIN when your phone asks. If the PIN box closes before you can type, move closer to the radio.")
		case .pinRejected:
			text = String(localized: "The radio didn't accept the PIN. Try again and check the PIN carefully.")
		case .stoppedAnswering:
			text = String(localized: "The radio connected, then stopped answering. Move closer to it or restart it, then try again.")
		case .unknown:
			text = String(localized: "Couldn't connect to the radio after several tries.")
		}
		guard weakSignal, reason != .pinRejected else { return text }
		return String(localized: "The Bluetooth signal is weak here.") + " " + text
	}
}
