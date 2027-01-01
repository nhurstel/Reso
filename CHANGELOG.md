# Changelog

Changes visible to users, most recent version first. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Unreleased

### Changed

- Reso looks for a new version at each launch, instead of once a day. If there is one, a window lets you install it, postpone it or skip it.

### Fixed

- The icon of the app is rounded on macOS 13 to 15. It was square since Beta 1.3.

## Beta 1.7, January 1, 2027

### Added

- Language setting: English or French. By default, Reso follows the language of macOS.

### Changed

- Reso is in English. French remains available, in full.
- Dates, numbers and units follow the language and region of the Mac.
- Reso becomes free software, under the MIT License.

### Security

- Updates use Sparkle 2.11.2. It fixes a vulnerability that let another program get administrator rights during an update that asks for the password.

## Beta 1.6.1, December 30, 2026

### Fixed

- The app opens on a Mac where System Integrity Protection (SIP) is enabled, the normal setting of macOS. Versions 1.5 and 1.6 quit at launch.

## Beta 1.6, December 30, 2026

### Added

- “Stop Asking for the Password”: optional system service, limited to this version of Reso, to a single account and to network commands. Requires macOS 14 and an Apple chip.

### Changed

- Reso only asks for the password when macOS requires it.

### Security

- The `sudo` rule of earlier versions is no longer used. It gave every app of the account access to network settings. A notice offers to remove it.

## Beta 1.5, December 30, 2026

### Added

- Empty profile groups.
- Drag and drop of profiles and groups, with multiple selection.
- “+” button on each group.

## Beta 1.4, December 29, 2026

### Changed

- Profiles: create, import and export with icons placed above the search field.
- “A/B” replaces “Comparison”, “Wi-Fi switching” replaces “Automatic application”.
- Settings: texts rewritten, with the effect of each choice.

## Beta 1.3, December 29, 2026

### Added

- Profile groups.
- IP address, subnet mask and gateway can be edited in the Interfaces screen.

### Changed

- Redesigned interface, in light, dark and increased contrast.
- On failure, the previous network settings are restored.

### Removed

- Default profile and primary interface.

### Fixed

- An unreadable profile file is no longer overwritten. A copy is kept.
- Switching to DHCP clears the DNS servers and proxies of the previous profile.
- Wi-Fi switching, the widget and the update check work.

### Security

- An imported profile could run a command as administrator, through the address of its PAC file. This vulnerability affects Beta 1.2.
- The import shows addresses, DNS servers and proxies before confirmation.

## Beta 1.2, March 28, 2026

First version.
