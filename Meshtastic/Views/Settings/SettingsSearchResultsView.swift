//
//  SettingsSearchResultsView.swift
//  Meshtastic
//
//  Copyright(c) Garth Vander Houwen 9/13/26.
//
import SwiftUI

/// The Settings list while a search is active.
///
/// Replaces the list in place rather than pushing a results screen, so clearing the
/// field returns the user exactly where they were. Results are grouped by the same
/// sections the full list uses, so a result sits where the user would have found it
/// by scrolling.
struct SettingsSearchResultsView: View {
	let results: [SettingsSearchResult]
	let docs: [DocumentationSearch.Page]
	/// Opens the result's screen. A plain `NavigationLink` cannot do it: the row names a
	/// control as well as a screen, and only the tap knows which one was chosen.
	let onSelect: (SettingsSearchEntry) -> Void

	var body: some View {
		if results.isEmpty && docs.isEmpty {
			ContentUnavailableView.search
		} else {
			if !results.isEmpty {
				Section {
					ForEach(results) { result in
						Button {
							onSelect(result.entry)
						} label: {
							HStack {
								row(for: result)
								Spacer(minLength: 8)
								// A Button has no disclosure indicator of its own, and
								// these rows push a screen like the ones above them.
								Image(systemName: "chevron.forward")
									.font(.footnote.weight(.semibold))
									.foregroundStyle(.tertiary)
									.accessibilityHidden(true)
							}
							.contentShape(Rectangle())
						}
						.buttonStyle(.plain)
					}
				}
			}

			// Documentation last, under its own heading, and never dimmed: a page
			// reads the same with or without a radio.
			if !docs.isEmpty {
				Section {
					ForEach(docs) { page in
						NavigationLink(value: SettingsNavigationState.helpDocs) {
							VStack(alignment: .leading, spacing: 2) {
								Text(page.title)
									.font(.alt(.body))
								Text("Help page")
									.font(.footnote)
									.foregroundStyle(AltColor.textSecondary)
							}
							.padding(.vertical, 2)
							.frame(minHeight: 44, alignment: .leading)
						}
					}
				}
			}
		}
	}

	@ViewBuilder
	private func row(for result: SettingsSearchResult) -> some View {
		let dimmed: Bool = {
			if case .deEmphasised = result.visibility { return true }
			return false
		}()

		VStack(alignment: .leading, spacing: 2) {
			// Matching uses the names other Meshtastic apps use; what is shown is what the
			// screen is called here.
			title(of: result.entry)
				.font(.alt(.body))
			// "Enabled" labels six different controls, so the screen is what tells them apart.
			place(of: result.entry)
				.font(.footnote)
				.foregroundStyle(AltColor.textSecondary)
			if case .deEmphasised(let reason) = result.visibility {
				Text(reason)
					.font(.caption2)
					.foregroundStyle(.tertiary)
			}
		}
		.padding(.vertical, 2)
		// 44pt is the minimum comfortable target, and the row must survive the
		// largest Dynamic Type size without clipping.
		.frame(minHeight: 44, alignment: .leading)
		.opacity(dimmed ? 0.55 : 1)
		.accessibilityElement(children: .combine)
	}

	private func title(of entry: SettingsSearchEntry) -> Text {
		if entry.label == entry.screenTitle, let title = RadioGroupView.title(ofScreen: entry.destination) { return Text(title) }
		return Text(verbatim: entry.label)
	}

	private func place(of entry: SettingsSearchEntry) -> Text {
		if entry.label == entry.screenTitle {
			return Text(RadioGroupView.group(of: entry.destination).map(RadioGroupView.title(of:)) ?? "Radio settings")
		}
		return RadioGroupView.title(ofScreen: entry.destination).map { Text($0) } ?? Text(verbatim: entry.screenTitle)
	}
}
