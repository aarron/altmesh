# AltMesh redesign plan

**Goal:** make messaging people and seeing who is out there quick and obvious, with radio setup easy to find and out of the way.

**Scope:** interface only. No changes to the protocol, Bluetooth, storage or firmware update code, apart from the fork fixes listed in `EVALUATION.md`. iPhone first. iPad keeps working; Watch, TV, Mac and Vision are not part of the first builds.

## Navigation: five tabs become three

| Tab | Holds | Replaces |
|---|---|---|
| **Messages** | One list of channels and direct messages, newest first, with a filter for either | Messages menu, then list |
| **Nodes** | One set of nodes with a List / Map switch. Search, filters and selection carry over. | Nodes, Map |
| **Radio** | The connected radio, switching radios, its settings, app settings | Connect, Settings |

**Connection is a status, not a tab.** Every screen shows the radio's name and state at the top right. Tapping it opens Radio. With no radio connected, Messages and Nodes show a "No radio connected" bar with a Connect button. Saved messages and nodes stay readable.

Trade-off: people used to a Settings tab have to learn that it now lives under Radio. A fourth Settings tab is the fallback, but it brings back the question of which one a setting is in.

## Radio: about 41 rows become 13

| Row | Contains |
|---|---|
| Name | User |
| Region & preset | LoRa, duty cycle |
| Channels | Channels, share QR code |
| Location | Position |
| Security | Security |
| Device & power | Device, Display, Power, Bluetooth, Network |
| Sounds & alerts | External Notification, Ringtone, Ambient Lighting, Audio |
| Messaging extras | Canned Messages, Store & Forward |
| Sensors | Telemetry, Detection Sensor, PAX Counter (as "People counter") |
| Integrations | MQTT, TAK Server, TAK module, Serial |
| Mesh tools | Local Mesh Discovery, Trace Routes, Range Test, Neighbor Info, Mesh Beacon, Routes, Route Recorder |
| Firmware & backup | Firmware Updates, Backup, Restore |
| App | App Settings, Widgets & Live Activity, NFC Tools, Help, About, Logs, developer screens |

Nothing is removed. Settings search still finds everything by its original name, so online guides still work. Choosing a remote node to manage moves to the top of Radio, and the screen states plainly which radio you are changing.

## Visual direction

After Soundbites and Teenage Engineering: warm olive-black, one amber accent, monospaced labels, boxed tags, segmented meters and keys you press. Light theme in sand for direct sun. Colors, type and parts are in `DESIGN-SYSTEM.md`.

- Node tiles are neutral and show the short name, so color is left for status.
- Node row, two lines: name and age, then distance, hops or signal. Everything else is in detail.
- Node detail opens with Message, Locate and Trace.
- Standard iOS gestures and Dynamic Type throughout.

## Language

| Now | Becomes |
|---|---|
| Subscribed | Connected |
| Retreiving nodes . . | Loading nodes (42 of 80) |
| Hops Away: 2 | 2 hops |
| 12/26/26, 9:14 AM | 4 min |
| Request PKI Admin | Request remote access |
| Unmonitored | Doesn't read messages |

Existing translations are kept where the English is unchanged. New wording ships in English first.

## Order of work

1. **Baseline.** Build it, run upstream's tests, capture every main screen with the built-in demo data, correct the evaluation.
2. **Make it AltMesh.** Name, icon, bundle ID, own link scheme, reporting and update check off. First TestFlight build, to prove the delivery path early.
3. **Navigation.** Three tabs, tappable status, existing links redirected.
4. **Nodes.** List / Map switch, new row, new detail.
5. **Messages.** Combined list.
6. **Radio.** Connection card, regrouped settings, rewritten copy.
7. **Finish.** Light theme, large text, VoiceOver, contrast, then the full evaluation again.

New screens go in their own folder and reuse upstream's data and connection code, which keeps upstream updates mergeable.

## Done when

- From launch, a conversation opens in one tap and any node's detail in two.
- Switching List / Map keeps search, filters and selection.
- All of the original settings are reachable and searchable.
- Text meets WCAG AA contrast, and every main screen works at the largest text size.
- Upstream's tests pass, apart from those that assert the old tab bar, which are updated.
- It connects to a real radio, and sends and receives a message on your phone.
