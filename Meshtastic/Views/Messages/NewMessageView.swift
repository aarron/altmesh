//
//  NewMessageView.swift
//  Meshtastic
//

import SwiftData
import SwiftUI

/// Picks who to write to. Lists only the nodes that read messages and whose key the radio has,
/// since it refuses to send to the others.
struct NewMessageView: View {
	let ownNodeNum: Int64
	let onSelect: (Int64) -> Void

	private struct Contact: Identifiable {
		let id: Int64
		let shortName: String
		let name: String
		let lastHeard: Date?
		let isFavorite: Bool
	}

	@Environment(\.modelContext) private var context
	@Environment(\.dismiss) private var dismiss
	@State private var contacts: [Contact]?
	@State private var searchText = ""

	private var matches: [Contact] {
		let query = searchText.trimmingCharacters(in: .whitespaces)
		guard let contacts else { return [] }
		guard !query.isEmpty else { return contacts }
		return contacts.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.shortName.localizedCaseInsensitiveContains(query) }
	}

	var body: some View {
		SheetNavigationStack {
			List(matches) { contact in
				Button {
					onSelect(contact.id)
					dismiss()
				} label: {
					HStack(spacing: 12) {
						TagView(text: contact.shortName)
						Text(contact.name.addingVariationSelectors)
							.font(.alt(.body, weight: .medium))
							.foregroundStyle(AltColor.text)
							.lineLimit(2)
						if contact.isFavorite {
							Image(systemName: "star.fill")
								.font(.caption2)
								.foregroundStyle(AltColor.accent)
								.accessibilityLabel(String(localized: "Favorite", comment: "VoiceOver label for a favorited contact"))
						}
						Spacer(minLength: 8)
						if let heard = contact.lastHeard, heard.timeIntervalSince1970 > 0 {
							Text(ShortAge.text(since: heard))
								.font(.alt(.footnote))
								.foregroundStyle(AltColor.textSecondary)
						}
					}
					.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.listRowBackground(AltColor.background)
				.listRowSeparatorTint(AltColor.line)
				.listRowSeparator(.hidden, edges: .top)
				.alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
			}
			.listStyle(.plain)
			.altScreen()
			.overlay {
				if contacts != nil, matches.isEmpty {
					if searchText.isEmpty {
						ContentUnavailableView {
							Text("Nobody to message yet").font(.alt(.title3, weight: .semibold))
						} description: {
							Text("People appear here once your radio has heard from them.")
						}
					} else {
						ContentUnavailableView.search
					}
				}
			}
			.searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search people")
			.autocorrectionDisabled(true)
			.navigationTitle("New message")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button("Cancel") { dismiss() }
				}
			}
			.onAppear(perform: load)
		}
	}

	private func load() {
		let users = (try? context.fetch(FetchDescriptor<UserEntity>())) ?? []
		contacts = users
			.filter { $0.num != ownNodeNum && $0.showsDirectMessageAction && $0.userNode?.ignored != true }
			.map {
				Contact(
					id: $0.num,
					shortName: $0.shortName ?? "?",
					name: $0.displayLongName,
					lastHeard: $0.userNode?.lastHeard,
					isFavorite: $0.userNode?.favorite ?? false
				)
			}
			.sorted {
				if $0.isFavorite != $1.isFavorite { return $0.isFavorite }
				return ($0.lastHeard ?? .distantPast) > ($1.lastHeard ?? .distantPast)
			}
	}
}
