//
//  ConnectFailureTests.swift
//  MeshtasticTests
//
//  What the app says when connecting fails after its retries.
//

@preconcurrency import CoreBluetooth
import Foundation
import Testing

@testable import Meshtastic

@Suite("Connect failure")
struct ConnectFailureTests {
	private let timeout = SequentialSteps.SequentialStepError.timeout(stepNumber: 1, afterWaiting: .seconds(5))

	@Test func radioThatNeverAnswers() {
		#expect(ConnectFailure.reason(cause: timeout, step: 1, wasPairing: false) == .noAnswer)
	}

	@Test func pairingThatRunsOutOfTime() {
		#expect(ConnectFailure.reason(cause: timeout, step: 1, wasPairing: true) == .pairingTimedOut)
	}

	@Test func linkDroppedWhilePairing() {
		let drop = CBError(.peripheralDisconnected)
		#expect(ConnectFailure.reason(cause: drop, step: 1, wasPairing: true) == .droppedWhilePairing)
		#expect(ConnectFailure.reason(cause: drop, step: 1, wasPairing: false) == .dropped)
	}

	@Test func linkDroppedAfterPairing() {
		let drop = AccessoryError.disconnected("The link dropped while connecting")
		#expect(ConnectFailure.reason(cause: drop, step: 9, wasPairing: true) == .dropped)
	}

	@Test func wrongPIN() {
		let rejected = CBATTError(.insufficientAuthentication)
		#expect(ConnectFailure.reason(cause: rejected, step: 1, wasPairing: true) == .pinRejected)
	}

	@Test func radioThatStopsSendingSettings() {
		#expect(ConnectFailure.reason(cause: timeout, step: 3, wasPairing: false) == .stoppedAnswering)
	}

	@Test func unknownCause() {
		#expect(ConnectFailure.reason(cause: nil, step: nil, wasPairing: false) == .unknown)
		#expect(ConnectFailure.reason(cause: CancellationError(), step: 2, wasPairing: false) == .unknown)
	}

	@Test func weakSignalIsMentionedFirst() throws {
		let failure = ConnectFailure(cause: CBError(.connectionTimeout), step: 1, wasPairing: true, weakSignal: true)
		let text = try #require(failure.errorDescription)
		#expect(text.hasPrefix("The Bluetooth signal is weak here."))
		#expect(text.contains("while pairing"))
	}

	@Test func wrongPINDoesNotBlameTheSignal() throws {
		let failure = ConnectFailure(cause: CBATTError(.insufficientAuthentication), step: 1, wasPairing: true, weakSignal: true)
		let text = try #require(failure.errorDescription)
		#expect(!text.contains("signal"))
	}

	@Test func stepsRememberWhatFailedTheLastTry() async {
		let steps = SequentialSteps(maxRetries: 2, retryDelay: .milliseconds(1)) {
			Step { _ in }
			Step { _ in throw AccessoryError.disconnected("gone") }
		}
		await #expect(throws: AccessoryError.self) { try await steps.run() }
		let failure = await steps.lastFailure
		#expect(failure?.step == 1)
		guard let error = failure?.error, case AccessoryError.disconnected = error else {
			Issue.record("Expected the disconnect that failed the step")
			return
		}
	}
}

@Suite("Reconnect setting")
struct ReconnectSettingTests {
	private let radio = UUID()
	private let other = UUID()

	@Test func radiosReconnectUnlessTurnedOff() {
		#expect(UserDefaults.reconnectsAutomatically(to: radio, stored: ""))
		let stored = UserDefaults.manualReconnectIds("", setting: radio, reconnects: false)
		#expect(!UserDefaults.reconnectsAutomatically(to: radio, stored: stored))
		#expect(UserDefaults.reconnectsAutomatically(to: other, stored: stored))
	}

	@Test func turningItBackOnRemovesTheRadio() {
		var stored = UserDefaults.manualReconnectIds("", setting: radio, reconnects: false)
		stored = UserDefaults.manualReconnectIds(stored, setting: other, reconnects: false)
		stored = UserDefaults.manualReconnectIds(stored, setting: radio, reconnects: true)
		#expect(stored == other.uuidString)
	}
}
