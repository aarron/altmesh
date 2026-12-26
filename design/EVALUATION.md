# AltMesh: usability evaluation of the upstream iOS app

- **Baseline:** upstream `30d681b1`, version 2.7.32
- **Date:** 2026-12-26
- **Method:** expert review against Nielsen's 10 heuristics and iOS conventions, for someone who mostly messages people and checks who is on the mesh.
- **Limits:** done from the source code. The app has not been run yet, and no users were tested. Findings marked † depend on how a screen renders and need checking on a device.

Severity: 4 blocks a task or misleads, 3 major, 2 minor, 1 cosmetic.

## Root causes

1. **The app is organized like the firmware.** Tabs and settings follow protocol sections (Radio, Device and Module Configuration), not what a person wants to do.
2. **Connection is treated as a place.** It is a state that affects every screen, but it has its own tab, and the indicator shown elsewhere can't be tapped.
3. **Everything has the same weight.** Rows show every field available, so the few that matter don't stand out.

## Findings

| # | Sev | Heuristic | Finding | Evidence |
|---|---|---|---|---|
| 1 | 3 | H4, H6 | Nodes and Map show the same nodes in two tabs. Filters are shared, but nothing on screen says so, and moving between a node in the list and on the map means changing tabs. | `ContentView.swift:448-453`, `NodeList.swift`, `MeshMapMK.swift:645` |
| 2 | 3 | H1, H6 | Connect is the last tab, though nothing works until a radio is connected. | `ContentView.swift:463` |
| 3 | 3 | H1, H7 | The connection indicator is on most screens but does nothing when tapped. Disconnected is a red icon with no words. | `ConnectedDevice.swift` |
| 4 | 3 | H3, H6 | Disconnect, Share Contact and Power Off are hidden behind a long press on the radio card; Disconnect is also a swipe. No visible control for them on the card. | `Connect.swift`, `.contextMenu` |
| 5 | 3 | H2, H8 | Settings has up to about 41 destinations on one screen, grouped by firmware section. About and Help come before anything you would configure. | `Settings.swift:270-790` |
| 6 | 3 | H2, H4 | Overlapping names: "Settings", "App Settings", "Device Configuration", "Device", "Edit Radio Settings", "Radio Configuration". | `Settings.swift` |
| 7 | 3 | H7 | Reading a message takes an extra step: Messages opens on a two-row menu (Channels, Direct Messages), not conversations. | `Messages.swift` |
| 8 | 3 | H8 | A standard node row can stack about ten lines: status, connected, last heard, role, unmonitored, store and forward, distance, channel, MQTT, log icons, hops. † | `NodeListItem.swift`, `rowContent` |
| 9 | 3 | H8 | Node detail runs Node, Environment, Air Quality, Power, Host, Logs, then Actions. Message sits under all of the data. | `NodeDetail.swift:226-233` |
| 10 | 2 | H2, H8 | Widgets sits between your radio and the list of radios. It is there because a Live Activity can track the mesh, but it has nothing to do with connecting. When disconnected it splits Available Radios from Manual Connections. | `Connect.swift`, `widgetsSection` |
| 11 | 2 | H2 | Protocol terms used as status: "Subscribed" for connected, "Request PKI Admin", "PAX Counter", "paxcounter.log". | `Connect.swift`, `Settings.swift`, `NodeDetail.swift:951` |
| 12 | 2 | H8, H10 | Expert advice sits in the main list. The duty cycle row carries a 276-character paragraph in caption2. | `Settings.swift:308-313` |
| 13 | 2 | H6 | The map has a stack of four or five icon-only buttons. A "map" icon opens the legend and an "info" icon opens settings. | `MeshMapMK.swift:625-670` |
| 14 | 2 | H4 | Last heard is an absolute date and time by default, so you have to work out how recent it is. | `NodeListItem.swift` |
| 15 | 2 | H4 | Color has no fixed meaning. Orange marks offline, connecting, retrying and advice; avatar colors come from the node number and compete with status. | 77 orange, 56 red, 29 green uses in `Views/` |
| 16 | 2 | H8 | Text is small. Caption styles are the most used in the app: 313 uses of caption and caption2 against 21 of body. | `Views/`, literal counts |
| 17 | 1 | H4 | Spelling and punctuation slips: "Retreiving nodes . .", "Connecting . .", "avaliable". | `Connect.swift:374`, `UserConfig.swift:143` |

## Keep

- Settings search, including jumping to the field it found.
- Thorough VoiceOver labels.
- Config screens built from shared field definitions, so labels and grouping can change in one place.
- Deep links to nearly every screen.
- Crash guards around database objects. The code comments explain past crashes, and the redesign must not undo those guards.

## Problems the fork inherits

These aren't design issues, but they matter once this ships under a different name.

| Issue | Effect | Fix |
|---|---|---|
| Usage and crash reporting is on by default and uses Meshtastic's own Datadog token. | Your testers' data would go to the Meshtastic project. | Remove the token and turn it off. |
| The app calls `meshtastic:///` links on itself, in about 50 places, including the node row's Message button. | With both apps installed, iOS may open the official app. | Give AltMesh its own scheme for internal links. |
| `meshtastic.org` links are tied to the official app's identity. | Channel share links from the web won't open AltMesh. | Import by QR scan or paste. |
| The update checker looks up the official App Store app. | Could send testers to the wrong app. | Turn it off. |
| CarPlay messaging and critical alerts need Apple's approval for each app. | Signing fails without it. | Leave both out of the first builds. |
