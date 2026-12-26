//
//  Conversation.swift
//  Meshtastic
//

import Foundation
import OSLog
@preconcurrency import SwiftData

/// A channel or a person, as the conversation list shows it. Holds copies rather than model
/// objects, so a row can't read one that a radio switch has removed.
struct Conversation: Identifiable, Equatable {
	enum ID: Hashable {
		/// A channel by its index, or an archived one by its negative key.
		case channel(Int32)
		case direct(Int64)
	}

	enum Caution: Equatable {
		/// Anyone with a radio nearby can read the channel.
		case publicChannel
		case keyMismatch
	}

	let id: ID
	/// The box at the start of the row: a channel's number or a node's short name.
	let tag: String
	let title: String
	/// The last message, with its sender's short name when it's on a channel. Nil when there's none.
	var preview: String?
	var date: Date?
	var unreadCount = 0
	var isMuted = false
	var isFavorite = false
	var isArchived = false
	var caution: Caution?

	var isChannel: Bool {
		if case .channel = id { return true }
		return false
	}

	/// Newest first, then channels nobody has written on yet in their own order, then the archived ones.
	static func sorted(_ conversations: [Conversation]) -> [Conversation] {
		conversations.enumerated().sorted { lhs, rhs in
			if lhs.element.isArchived != rhs.element.isArchived { return !lhs.element.isArchived }
			switch (lhs.element.date, rhs.element.date) {
			case let (left?, right?) where left != right: return left > right
			case (_?, nil): return true
			case (nil, _?): return false
			default: return lhs.offset < rhs.offset
			}
		}.map(\.element)
	}
}

enum ConversationFilter: Hashable {
	case all, channels, direct

	func includes(_ conversation: Conversation) -> Bool {
		switch self {
		case .all: true
		case .channels: conversation.isChannel
		case .direct: !conversation.isChannel
		}
	}
}

/// Loads the conversations of the connected radio, or the last one while none is connected.
@MainActor
final class ConversationStore: ObservableObject {
	@Published private(set) var conversations: [Conversation] = []
	@Published private(set) var hasLoaded = false

	func refresh(ownNodeNum: Int64, context: ModelContext) async {
		let generation = PersistenceController.shared.containerGeneration
		guard context.container === PersistenceController.shared.container else { return }

		var result: [Conversation] = []
		if let myInfo = getNodeInfo(id: ownNodeNum, context: context)?.myInfo {
			result = channels(of: myInfo)
		}
		result += ChannelConversations.archivedConversations(in: context).map(archived)

		let users = ((try? context.fetch(FetchDescriptor<UserEntity>(predicate: #Predicate { $0.lastMessage != nil }))) ?? [])
			.filter { $0.num != ownNodeNum && $0.userNode?.ignored != true }
		// Copied before the wait below: by the time it ends, the users may be gone.
		let people = users.map { user in
			Conversation(
				id: .direct(user.num),
				tag: user.shortName ?? "?",
				title: user.displayLongName,
				isMuted: user.mute,
				isFavorite: user.userNode?.favorite ?? false,
				caution: user.pkiEncrypted && !user.keyMatch ? .keyMismatch : nil
			)
		}
		if !people.isEmpty {
			do {
				let actor = DirectMessageSummaryActor(modelContainer: PersistenceController.shared.container)
				let summaries = try await actor.summaries(for: Set(users.map(\.num)))
				guard generation == PersistenceController.shared.containerGeneration else { return }
				result += people.compactMap { person in
					guard case .direct(let num) = person.id, let summary = summaries[num] else { return nil }
					var person = person
					person.preview = summary.payload
					person.date = Date(timeIntervalSince1970: TimeInterval(summary.timestamp))
					person.unreadCount = summary.unreadCount
					return person
				}
			} catch is CancellationError {
				return
			} catch {
				Logger.data.error("Failed to load direct message summaries: \(error.localizedDescription, privacy: .public)")
			}
		}
		guard !Task.isCancelled else { return }
		let sorted = Conversation.sorted(result)
		if sorted != conversations { conversations = sorted }
		hasLoaded = true
	}

	private func channels(of myInfo: MyInfoEntity) -> [Conversation] {
		var byIndex: [Int32: ChannelEntity] = [:]
		for channel in myInfo.channels { byIndex[channel.index] = channel }
		// Module channels (reserved names) carry protocol traffic, not messages.
		// ChannelForm warns when one of these names is entered, since a hidden
		// channel with no explanation reads as data loss (#2275).
		return byIndex.values
			.filter { !ChannelEntity.isReservedModuleName($0.name ?? "") }
			.sorted { $0.index < $1.index }
			.map { channel in
				var conversation = Conversation(id: .channel(channel.index), tag: "#\(channel.index)", title: Self.title(of: channel))
				conversation.isMuted = channel.mute
				if (channel.psk?.count ?? 0) <= 1 { conversation.caution = .publicChannel }
				fill(&conversation, from: channel)
				return conversation
			}
	}

	private func archived(_ record: ChannelConversationRecord) -> Conversation {
		let channel = ChannelConversations.archivedChannel(for: record)
		var conversation = Conversation(id: .channel(record.key), tag: "#", title: Self.title(of: channel), isArchived: true)
		fill(&conversation, from: channel)
		return conversation
	}

	private func fill(_ conversation: inout Conversation, from channel: ChannelEntity) {
		guard let message = channel.mostRecentPrivateMessage else { return }
		let text = message.messagePayload ?? ""
		if let sender = message.fromUser?.shortName, !sender.isEmpty {
			conversation.preview = "\(sender): \(text)"
		} else {
			conversation.preview = text
		}
		conversation.date = Date(timeIntervalSince1970: TimeInterval(message.messageTimestamp))
		conversation.unreadCount = channel.unreadMessages
	}

	static func title(of channel: ChannelEntity) -> String {
		if let name = channel.name, !name.isEmpty { return name }
		return channel.role == 1
			? String(localized: "Primary Channel")
			: String(localized: "Channel \(channel.index)")
	}
}
