//
//  ConversationRow.swift
//  Meshtastic
//

import SwiftUI

struct ConversationRow: View {
	let conversation: Conversation
	let isSelected: Bool
	@Environment(\.dynamicTypeSize) private var typeSize

	private var isUnread: Bool { conversation.unreadCount > 0 }

	var body: some View {
		let layout = typeSize.isAccessibilitySize
			? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
			: AnyLayout(HStackLayout(alignment: .top, spacing: 12))
		layout {
			HStack {
				TagView(text: conversation.tag, isSelected: isSelected)
				if typeSize.isAccessibilitySize {
					Spacer()
					age
				}
			}
			VStack(alignment: .leading, spacing: 3) {
				HStack(alignment: .firstTextBaseline, spacing: 6) {
					Text(conversation.title.addingVariationSelectors)
						.font(.alt(.body, weight: isUnread ? .bold : .medium))
						.foregroundStyle(AltColor.text)
						.lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
					if conversation.isFavorite {
						Image(systemName: "star.fill").font(.caption2).foregroundStyle(AltColor.accent)
					}
					if conversation.caution == .keyMismatch {
						Image(systemName: "key.slash").font(.caption).foregroundStyle(AltColor.fault)
					}
					if conversation.isMuted {
						Image(systemName: "bell.slash").font(.caption).foregroundStyle(AltColor.textSecondary)
					}
					Spacer(minLength: 4)
					if !typeSize.isAccessibilitySize { age }
				}
				HStack(alignment: .top, spacing: 8) {
					Group {
						if let preview = conversation.preview {
							MessagePreviewText(preview)
						} else {
							Text(conversation.caution == .publicChannel ? "Public channel, no messages yet" : "No messages yet")
						}
					}
					.font(.subheadline)
					.foregroundStyle(isUnread ? AltColor.text : AltColor.textSecondary)
					.lineLimit(2)
					Spacer(minLength: 4)
					if isUnread {
						Text(conversation.unreadCount, format: .number)
							.font(.alt(.caption, weight: .semibold))
							.foregroundStyle(AltColor.onAccent)
							.padding(.horizontal, 6)
							.padding(.vertical, 2)
							.background(AltColor.accent, in: RoundedRectangle(cornerRadius: 4))
							.fixedSize()
					}
				}
			}
		}
		.padding(.vertical, 6)
		.accessibilityElement(children: .ignore)
		.accessibilityLabel(spoken)
	}

	@ViewBuilder
	private var age: some View {
		if let date = conversation.date {
			TimelineView(.everyMinute) { _ in
				Text(ShortAge.text(since: date))
			}
			.font(.alt(.footnote))
			.foregroundStyle(isUnread ? AltColor.accent : AltColor.textSecondary)
			.fixedSize()
		}
	}

	private var spoken: String {
		var parts = [conversation.title]
		if conversation.isChannel { parts.append(String(localized: "Channel", comment: "VoiceOver: this conversation is a channel, not a person")) }
		if isUnread { parts.append(String(localized: "\(conversation.unreadCount) unread", comment: "VoiceOver: number of unread messages in a channel")) }
		if conversation.isFavorite { parts.append(String(localized: "Favorite")) }
		if conversation.isMuted { parts.append(String(localized: "Muted", comment: "VoiceOver: channel notifications are muted")) }
		if conversation.caution == .keyMismatch { parts.append(String(localized: "Encryption key mismatch", comment: "VoiceOver label for a contact whose public key no longer matches")) }
		parts.append(conversation.preview ?? String(localized: "No messages yet"))
		if let date = conversation.date { parts.append(ShortAge.text(since: date)) }
		return parts.joined(separator: ", ")
	}
}
