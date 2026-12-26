//
//  AltIcon.swift
//  Meshtastic
//

import SwiftUI
import UIKit

/// The app's icons. Each is a Central icon with an SF Symbol to stand in for it: Central's
/// license keeps the files out of this public repository, so a build without them uses the symbols.
enum AltIcon: String, CaseIterable {
	case messages = "IconBubbleWide"
	case channel = "IconHashtag"
	case person = "IconUser"
	case nodes = "IconAgentNetwork"
	case map = "IconMap"
	case radio = "IconRadio"
	case tower = "IconSignalTower"
	case knob = "IconSettingsKnob"
	case search = "IconMagnifyingGlass"
	case filter = "IconFilter1"
	case pin = "IconMapPin"
	case location = "IconLocation"
	case shield = "IconShieldKeyhole"
	case chip = "IconChip"
	case bell = "IconBell"
	case star = "IconStar"
	case refresh = "IconArrowRotateClockwise"
	case plus = "IconPlusMedium"
	case sensors = "IconHeartBeat"
	case compass = "IconCompassRound"
	case more = "IconDotGrid1x3Horizontal"
	case globe = "IconGlobe"

	var symbolName: String {
		switch self {
		case .messages: "message"
		case .channel: "number"
		case .person: "person"
		case .nodes: "point.3.connected.trianglepath.dotted"
		case .map: "map"
		case .radio: "radio"
		case .tower: "antenna.radiowaves.left.and.right"
		case .knob: "dial.medium"
		case .search: "magnifyingglass"
		case .filter: "line.3.horizontal.decrease"
		case .pin: "mappin"
		case .location: "location"
		case .shield: "lock.shield"
		case .chip: "memorychip"
		case .bell: "bell"
		case .star: "star"
		case .refresh: "arrow.clockwise"
		case .plus: "plus"
		case .sensors: "waveform.path.ecg"
		case .compass: "safari"
		case .more: "ellipsis"
		case .globe: "globe"
		}
	}

	var image: Image {
		UIImage(named: rawValue) == nil ? Image(systemName: symbolName) : Image(rawValue)
	}
}

/// An icon that grows with the text beside it. Decorative: the label or the control names it.
struct AltIconView: View {
	let icon: AltIcon
	@ScaledMetric private var size: CGFloat

	init(_ icon: AltIcon, size: CGFloat = 22) {
		self.icon = icon
		_size = ScaledMetric(wrappedValue: size, relativeTo: .body)
	}

	var body: some View {
		icon.image
			.resizable()
			.scaledToFit()
			.frame(width: size, height: size)
			.accessibilityHidden(true)
	}
}
