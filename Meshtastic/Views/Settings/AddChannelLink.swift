//
//  AddChannelLink.swift
//  Meshtastic
//
//  Takes a channel link by paste, camera or picture, then shows what's in it to review.
//

import AVFoundation
import CoreImage
import PhotosUI
import SwiftUI

/// Finds a channel link in text or a picture.
enum ChannelLinkFinder {
	/// The first channel link in the text, which may be a whole message or note.
	static func link(in text: String) throws -> MeshtasticChannelURL {
		let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
		for word in words {
			let trimmed = word.trimmingCharacters(in: CharacterSet(charactersIn: "<>()[]\"'“”,"))
			guard let url = URL(string: trimmed), MeshtasticChannelURL.canHandle(url) else { continue }
			let link = try MeshtasticChannelURL.parse(trimmed)
			guard !link.channelSet.settings.isEmpty else { throw MeshtasticChannelURL.ParseError.missingPayload }
			return link
		}
		throw words.isEmpty ? MeshtasticChannelURL.ParseError.empty : MeshtasticChannelURL.ParseError.notChannelURL
	}

	/// The text of every QR code in a picture.
	static func codes(in imageData: Data) -> [String] {
		guard let image = CIImage(data: imageData),
			  let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
		else { return [] }
		return detector.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
	}
}

struct AddChannelLink: View {
	@Environment(\.dismiss) private var dismiss
	@EnvironmentObject private var accessoryManager: AccessoryManager

	@State private var link: SaveChannelLinkData?
	@State private var text = ""
	@State private var problem: String?
	@State private var picture: PhotosPickerItem?
	@State private var isScanning = false

	var body: some View {
		if let link {
			SaveChannelQRCode(channelSetLink: link.data, addChannels: link.add, accessoryManager: accessoryManager)
		} else {
			SheetNavigationStack {
				AltList {
					Section {
						TextField("Channel link", text: $text, axis: .vertical)
							.lineLimit(1...4)
							.textInputAutocapitalization(.never)
							.autocorrectionDisabled()
							.keyboardType(.URL)
							.listRowBackground(AltColor.surface)
						HStack {
							// The system's own button, so iOS doesn't ask to allow the paste.
							PasteButton(payloadType: String.self) { strings in
								guard let pasted = strings.first else { return }
								Task { @MainActor in open(pasted) }
							}
							.buttonBorderShape(.roundedRectangle(radius: 6))
							.tint(AltColor.accent)
							Spacer()
							Button("Continue") { open(text) }
								.buttonStyle(KeyButtonStyle(isSelected: true))
								.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
						}
						.listRowBackground(AltColor.surface)
						if let problem {
							Text(problem)
								.font(.footnote)
								.foregroundStyle(AltColor.fault)
								.listRowBackground(AltColor.surface)
						}
					} header: {
						SectionTitle("Paste a link")
					} footer: {
						Text("It starts with meshtastic.org/e/. You'll see what's in it before anything changes.")
					}
					Section(header: SectionTitle("Use a QR code")) {
						#if !os(visionOS)
						Button {
							Task { await startScanning() }
						} label: {
							Label("Scan with the camera", systemImage: "qrcode.viewfinder")
						}
						.listRowBackground(AltColor.surface)
						if isScanning {
							QRCodeCamera { code in open(code) } onUnavailable: {
								isScanning = false
								problem = String(localized: "The camera isn't available. Paste the link or choose a picture.")
							}
							.frame(height: 280)
							.clipShape(RoundedRectangle(cornerRadius: 6))
							.accessibilityLabel(Text("Camera. Point it at the QR code."))
							.listRowBackground(AltColor.surface)
						}
						#endif
						PhotosPicker(selection: $picture, matching: .images) {
							Label("Choose a picture", systemImage: "photo")
						}
						.listRowBackground(AltColor.surface)
					}
				}
				.navigationTitle("Open a link")
				.navigationBarTitleDisplayMode(.inline)
				.tint(AltColor.accent)
				.toolbar {
					ToolbarItem(placement: .cancellationAction) {
						Button("Cancel") { dismiss() }
					}
				}
			}
			.onChange(of: picture) { _, item in
				guard let item else { return }
				Task { await read(item) }
			}
			.onChange(of: problem) { _, problem in
				if let problem { AccessibilityNotification.Announcement(problem).post() }
			}
		}
	}

	private func open(_ text: String) {
		guard link == nil else { return }
		do {
			let found = try ChannelLinkFinder.link(in: text)
			isScanning = false
			problem = nil
			link = SaveChannelLinkData(data: found.payload, add: found.addChannels)
		} catch {
			problem = error.localizedDescription
		}
	}

	private func read(_ item: PhotosPickerItem) async {
		defer { picture = nil }
		let data = try? await item.loadTransferable(type: Data.self)
		guard let code = data.map(ChannelLinkFinder.codes)?.first else {
			problem = String(localized: "There's no QR code in that picture.")
			return
		}
		open(code)
	}

	#if !os(visionOS)
	private func startScanning() async {
		guard await AVCaptureDevice.requestAccess(for: .video) else {
			problem = String(localized: "Allow the camera for AltMesh in the Settings app, or paste the link.")
			return
		}
		problem = nil
		isScanning = true
	}
	#endif
}

#if !os(visionOS)
/// The back camera, reporting each QR code it sees.
private struct QRCodeCamera: UIViewRepresentable {
	let onCode: (String) -> Void
	let onUnavailable: () -> Void

	func makeUIView(context: Context) -> PreviewView {
		let view = PreviewView()
		view.onCode = onCode
		view.onUnavailable = onUnavailable
		view.start()
		return view
	}

	func updateUIView(_ view: PreviewView, context: Context) {
		view.onCode = onCode
		view.onUnavailable = onUnavailable
	}

	static func dismantleUIView(_ view: PreviewView, coordinator: ()) {
		view.stop()
	}

	final class PreviewView: UIView, AVCaptureMetadataOutputObjectsDelegate {
		override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
		var onCode: ((String) -> Void)?
		var onUnavailable: (() -> Void)?
		private let session = AVCaptureSession()
		private let queue = DispatchQueue(label: "QRCodeCamera")
		private var lastCode: String?

		func start() {
			backgroundColor = .black
			let output = AVCaptureMetadataOutput()
			guard let device = AVCaptureDevice.default(for: .video),
				  let input = try? AVCaptureDeviceInput(device: device),
				  session.canAddInput(input), session.canAddOutput(output) else {
				DispatchQueue.main.async { [weak self] in self?.onUnavailable?() }
				return
			}
			session.addInput(input)
			session.addOutput(output)
			output.setMetadataObjectsDelegate(self, queue: .main)
			output.metadataObjectTypes = output.availableMetadataObjectTypes.filter { $0 == .qr }
			if let preview = layer as? AVCaptureVideoPreviewLayer {
				preview.videoGravity = .resizeAspectFill
				preview.session = session
			}
			queue.async { [session] in session.startRunning() }
		}

		func stop() {
			queue.async { [session] in session.stopRunning() }
		}

		nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
			guard let code = objects.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first else { return }
			MainActor.assumeIsolated {
				// The camera reports the same code many times a second.
				guard code != lastCode else { return }
				lastCode = code
				onCode?(code)
			}
		}
	}
}
#endif
