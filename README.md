# AltMesh

A redesigned iPhone app for [Meshtastic](https://meshtastic.org) radios. AltMesh is a personal fork of [Meshtastic-Apple](https://github.com/meshtastic/Meshtastic-Apple), with a simpler layout and a new look. It works with the same radios and the same mesh.

AltMesh is not an official Meshtastic app and isn't affiliated with or supported by the Meshtastic project.

<p>
  <img src="design/screens/messages.png" width="24%" alt="Messages tab with channel and direct conversations in one list">
  <img src="design/screens/nodes.png" width="24%" alt="Nodes tab listing radios with hops, signal and when each was last heard">
  <img src="design/screens/map.png" width="24%" alt="Nodes tab showing radios on a map">
  <img src="design/screens/radio.png" width="24%" alt="Radio tab with the connected radio's status and settings">
</p>

The screenshots use demo data.

## What's different

- **Three tabs.** Messages, Nodes and Radio. Channels and direct messages share one list, the map is part of Nodes, and settings are part of Radio.
- **Switch radio.** Move from one radio to another without disconnecting first.
- **Channel links and QR codes.** Paste a link, scan a code or pick a picture of one, then review the channels before saving them.
- **Settings protection.** AltMesh keeps a copy of a radio's settings before a firmware update and offers to restore them if the update wipes them.
- **No analytics or promotions.**

Most other features come from Meshtastic-Apple. [design/EVALUATION.md](design/EVALUATION.md) and [design/PLAN.md](design/PLAN.md) explain the thinking behind the redesign.

## Status

AltMesh is in private testing through TestFlight and isn't on the App Store. It has mostly been tested on iPhone. It should also run on iPad and Mac, but those have had little or no testing since the redesign. The Apple Watch, Apple TV and Vision Pro apps have been removed.

Channel links, QR codes and settings restore haven't been tried on a real radio yet. Keep your own copy of your channels and settings before you update a radio's firmware.

## Build it

You need a Mac with Xcode. The iPhone app runs on iOS 17.5 or later.

1. Clone the repo.
    ```sh
    git clone https://github.com/aarron/altmesh.git
    cd altmesh
    ```
2. To run it on your own device, copy the signing example, then set your team ID, bundle ID prefix and app group in the copy. The simulator doesn't need this.
    ```sh
    cp Config/Local.xcconfig.example Config/Local.xcconfig
    ```
3. Open the workspace, then build and run the `Meshtastic` scheme. The project, scheme and folders keep their original names.
    ```sh
    open Meshtastic.xcworkspace
    ```

`Meshtastic.xcodeproj` is generated from [project.yml](project.yml) by [XcodeGen](https://github.com/yonaskolb/XcodeGen). You only need XcodeGen to change targets, build settings or dependencies.

### Icons

The app in the screenshots uses the Central icon set, whose licence doesn't allow publishing it here. Without it, the app uses Apple's SF Symbols.

## Documentation

The guides in [docs](docs) and the [Meshtastic user guide](https://meshtastic.github.io/Meshtastic-Apple/) describe the original app. The features mostly still apply, but the screens look different and may be in other places.

## Credits and license

AltMesh is built on the work of the [Meshtastic-Apple contributors](https://github.com/meshtastic/Meshtastic-Apple/graphs/contributors). Like the original, it is licensed under the GPL v3. See [LICENSE](LICENSE).
