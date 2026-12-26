//
//  Messages.swift
//  Meshtastic
//
//  Copyright(c) Garth Vander Houwen 8/29/23.
//

import OSLog
import SwiftData
import SwiftUI

/// Every conversation in one list, channels and people together, newest first.
struct Messages: View {

	@Environment(\.modelContext) private var context
	@Environment(\.horizontalSizeClass) private var horizontalSizeClass
	@EnvironmentObject private var accessoryManager: AccessoryManager
	@EnvironmentObject private var appState: AppState
	@ObservedObject var router: Router
	@StateObject private var store = ConversationStore()
	/// The open conversation, by number. The channel or person is looked up from the live context
	/// each time it's shown; a kept model object traps once a radio switch replaces the store.
	@State private var selection: Conversation.ID?
	@State private var filter = ConversationFilter.all
	@State private var isWritingNew = false
	@State private var conversationToDelete: Conversation?
	@State private var isConfirmingDelete = false
	@State private var columnVisibility = NavigationSplitViewVisibility.all

	private var ownNodeNum: Int64 { Int64(UserDefaults.preferredPeripheralNum) }

	/// The open iPhone Duo is regular width but too narrow for two columns. See NodeList.
	private var prefersStack: Bool {
		horizontalSizeClass == .regular && UIDevice.current.userInterfaceIdiom == .phone
	}

	/// Everything that changes the list without a message arriving.
	private struct RefreshID: Equatable {
		let unread: Int
		let node: Int64?
		let isSubscribed: Bool
		let isShowing: Bool
		let selection: Conversation.ID?
		let generation: Int
	}

	private var refreshID: RefreshID {
		RefreshID(
			unread: appState.totalUnreadMessages,
			node: accessoryManager.activeDeviceNum,
			isSubscribed: accessoryManager.state == .subscribed,
			isShowing: router.selectedTab == .messages,
			selection: selection,
			generation: PersistenceController.shared.containerGeneration
		)
	}

	var body: some View {
		Group {
			if prefersStack {
				NavigationStack(path: Binding(get: { selection.map { [$0] } ?? [] }, set: { selection = $0.first })) {
					list.navigationDestination(for: Conversation.ID.self) { id in
						conversation(id)
					}
				}
			} else {
				NavigationSplitView(columnVisibility: $columnVisibility) {
					list.navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 460)
				} detail: {
					NavigationStack {
						Group {
							if let selection {
								conversation(selection)
							} else {
								Text("Choose a conversation")
									.font(.alt(.body))
									.foregroundStyle(AltColor.textSecondary)
									.frame(maxWidth: .infinity, maxHeight: .infinity)
									.background(AltColor.background.ignoresSafeArea())
							}
						}
						.navigationDestination(for: Int64.self) { nodeNum in
							if let node = getNodeInfo(id: nodeNum, context: context) {
								NodeDetail(node: node, nodeNum: nodeNum)
							}
						}
					}
				}
				.navigationSplitViewStyle(.balanced)
			}
		}
		.task(id: refreshID) {
			// A burst of messages changes the unread count once each; a newer change cancels this one.
			if store.hasLoaded {
				do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
			}
			await store.refresh(ownNodeNum: ownNodeNum, context: context)
			// A link to a channel can arrive before the channels do.
			consumeDeepLink(router.messagesState)
		}
		// New messages, reads, deletes, and a reconcile that moved messages all post this.
		.onReceive(
			NotificationCenter.default.publisher(for: .meshMessagesDidChange)
				.debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
		) { _ in
			refresh()
		}
		// Handles the link set by `route(url:)` before this view began observing.
		.onAppear { consumeDeepLink(router.messagesState) }
		.onChange(of: router.messagesState) { _, state in consumeDeepLink(state) }
		// The router keeps the kind of conversation that's open, so clearing it closes the conversation.
		.onChange(of: router.messagesSection) { _, section in
			if section == nil { selection = nil }
		}
		.onChange(of: selection) { _, selection in
			switch selection {
			case .channel: router.messagesSection = .channels()
			case .direct: router.messagesSection = .directMessages()
			case nil: if router.messagesState == nil { router.messagesSection = nil }
			}
		}
	}

	private func refresh() {
		Task { await store.refresh(ownNodeNum: ownNodeNum, context: context) }
	}

	// MARK: - List

	private var list: some View {
		let visible = store.conversations.filter(filter.includes)
		return List(selection: $selection) {
			ForEach(visible) { conversation in
				row(conversation)
			}
		}
		.listStyle(.plain)
		.altScreen()
		.overlay { if store.hasLoaded, visible.isEmpty { emptyList } }
		.safeAreaInset(edge: .top, spacing: 0) {
			VStack(alignment: .leading, spacing: 0) {
				ConnectionBar()
				KeySwitch(
					options: [(value: ConversationFilter.all, title: "All" as LocalizedStringKey), (value: .channels, title: "Channels" as LocalizedStringKey), (value: .direct, title: "Direct" as LocalizedStringKey)],
					selection: $filter
				)
				.padding(.horizontal, 16)
				.padding(.vertical, 4)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(AltColor.background)
		}
		.navigationTitle("Messages")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .topBarLeading) {
				Button {
					isWritingNew = true
				} label: {
					AltIconView(.plus)
				}
				.disabled(ownNodeNum <= 0)
				.accessibilityLabel(String(localized: "New message", comment: "VoiceOver label for the button that starts a new direct message"))
			}
			ToolbarItem(placement: .topBarTrailing) {
				ConnectedDevice(
					deviceConnected: accessoryManager.isConnected,
					name: accessoryManager.activeConnection?.device.shortName ?? "?",
					phoneOnly: true
				)
			}
		}
		.hostedSheet(isPresented: $isWritingNew) {
			NewMessageView(ownNodeNum: ownNodeNum) { nodeNum in
				selection = .direct(nodeNum)
			}
		}
		.hostedConfirmation(
			"This conversation will be deleted.",
			isPresented: $isConfirmingDelete,
			titleVisibility: .visible
		) {
			Button("Delete", role: .destructive) { deleteConversation() }
		}
	}

	private func row(_ conversation: Conversation) -> some View {
		NavigationLink(value: conversation.id) {
			ConversationRow(conversation: conversation, isSelected: conversation.id == selection)
		}
		.listRowBackground(conversation.id == selection ? AltColor.selected : AltColor.background)
		.listRowSeparatorTint(AltColor.line)
		.listRowSeparator(.hidden, edges: .top)
		.alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
		.contextMenu { actions(conversation) }
		.swipeActions(edge: .trailing, allowsFullSwipe: false) {
			if conversation.preview != nil {
				Button("Delete", role: .destructive) { confirmDelete(conversation) }
					.tint(.red)
			}
		}
	}

	private var emptyList: some View {
		ContentUnavailableView {
			Text("No messages yet").font(.alt(.title3, weight: .semibold))
		} description: {
			Text(ownNodeNum > 0
				? "Tap + to write to someone your radio has heard."
				: "Connect a radio to start sending messages.")
		}
	}

	@ViewBuilder
	private func actions(_ conversation: Conversation) -> some View {
		if case .direct(let num) = conversation.id, accessoryManager.isConnected {
			Button {
				toggleFavorite(num)
			} label: {
				Label(conversation.isFavorite ? "Un-Favorite" : "Favorite", systemImage: conversation.isFavorite ? "star.slash.fill" : "star.fill")
			}
		}
		if !conversation.isArchived {
			Button {
				toggleMute(conversation)
			} label: {
				Label(conversation.isMuted ? "Show Alerts" : "Hide Alerts", systemImage: conversation.isMuted ? "bell" : "bell.slash")
			}
		}
		if conversation.preview != nil {
			Button(role: .destructive) {
				confirmDelete(conversation)
			} label: {
				Label("Delete Messages", systemImage: "trash")
			}
		}
	}

	// MARK: - Conversation

	@ViewBuilder
	private func conversation(_ id: Conversation.ID) -> some View {
		switch id {
		case .channel(let index):
			if let myInfo = getNodeInfo(id: ownNodeNum, context: context)?.myInfo, let channel = channel(index, in: myInfo) {
				ChannelMessageList(myInfo: myInfo, channel: channel)
					// Keep conversation state separate when the split view reuses its detail pane.
					.id(id)
			}
		case .direct(let num):
			if let user = user(num) {
				UserMessageList(user: user).id(id)
			}
		}
	}

	private func channel(_ index: Int32, in myInfo: MyInfoEntity) -> ChannelEntity? {
		if index < 0 {
			return ChannelConversations.archivedConversations(in: context)
				.first { $0.key == index }
				.map(ChannelConversations.archivedChannel)
		}
		return myInfo.channels.first { $0.index == index }
	}

	private func user(_ num: Int64) -> UserEntity? {
		var descriptor = FetchDescriptor<UserEntity>(predicate: #Predicate { $0.num == num })
		descriptor.fetchLimit = 1
		return try? context.fetch(descriptor).first
	}

	// MARK: - Actions

	private func toggleFavorite(_ num: Int64) {
		guard let userNode = user(num)?.userNode else { return }
		let connectedNum = accessoryManager.activeDeviceNum ?? ownNodeNum
		userNode.favorite.toggle()
		let isFavorite = userNode.favorite
		Task {
			do {
				if isFavorite {
					try await accessoryManager.setFavoriteNode(node: userNode, connectedNodeNum: connectedNum)
				} else {
					try await accessoryManager.removeFavoriteNode(node: userNode, connectedNodeNum: connectedNum)
				}
			} catch {
				Logger.mesh.error("Unable to save the favorite on the radio: \(error.localizedDescription, privacy: .public)")
			}
		}
		save()
	}

	private func toggleMute(_ conversation: Conversation) {
		switch conversation.id {
		case .direct(let num):
			user(num)?.mute.toggle()
			save()
		case .channel(let index):
			guard let node = getNodeInfo(id: ownNodeNum, context: context), let user = node.user,
				  let myInfo = node.myInfo, let channel = channel(index, in: myInfo) else { return }
			channel.mute.toggle()
			Task {
				do {
					_ = try await accessoryManager.saveChannel(channel: channel.protoBuf, fromUser: user, toUser: user, refreshShareSnapshot: true)
				} catch {
					Logger.mesh.error("Unable to save channel")
				}
				save()
			}
		}
	}

	private func save() {
		do {
			try context.save()
		} catch {
			Logger.data.error("Unable to save the conversation: \(error.localizedDescription, privacy: .public)")
		}
		refresh()
	}

	private func confirmDelete(_ conversation: Conversation) {
		conversationToDelete = conversation
		isConfirmingDelete = true
	}

	private func deleteConversation() {
		guard let conversation = conversationToDelete else { return }
		conversationToDelete = nil
		Task {
			switch conversation.id {
			case .channel(let key) where key < 0: await MeshPackets.shared.deleteArchivedConversation(key: key)
			case .channel(let index): await MeshPackets.shared.deleteChannelMessages(channelIndex: index)
			case .direct(let num): await MeshPackets.shared.deleteUserMessages(userNum: num)
			}
			if selection == conversation.id, conversation.isArchived || !conversation.isChannel { selection = nil }
			refresh()
		}
	}

	/// Opens the conversation a link names, then clears the link so it's used exactly once. A channel
	/// that isn't loaded yet, on a cold launch, leaves it in place for the next refresh to retry.
	private func consumeDeepLink(_ state: MessagesNavigationState?) {
		guard let state else { return }
		switch state {
		case .channels(channelId: let channelId?, messageId: _):
			guard getNodeInfo(id: ownNodeNum, context: context)?.myInfo?.channels.contains(where: { $0.index == channelId }) == true else { return }
			selection = .channel(channelId)
		case .directMessages(userNum: let userNum?, messageId: _):
			// Always resolves, making a placeholder for someone the radio hasn't described yet.
			_ = getUser(id: userNum, context: context)
			selection = .direct(userNum)
		case .channels:
			filter = .channels
			selection = nil
		case .directMessages:
			filter = .direct
			selection = nil
		}
		router.messagesState = nil
	}
}
