# Changelog

Changes visible to users, most recent version first. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Beta 1.8.1, January 1, 2027

### Fixed

- “Stop Asking for the Password” works on a Mac with System Integrity Protection (SIP) enabled, the normal setting of macOS. The service stopped at each launch.
- If the service does not respond, the message no longer mentions a macOS setting that does not exist.

## Beta 1.8, January 1, 2027

### Added

- IPv6 gateway in profiles in manual IPv6 mode.

### Removed

- Diagnostics and Monitoring screens. Ping, traceroute, DNS lookup, public IP address, speed and live throughput are no longer in Reso.
- Throughput in the menu bar and in the widget. The medium widget shows the favorite profiles instead.

### Changed

- A profile linked to a Wi-Fi network is also applied when Reso opens on this network. The result no longer depends on which comes first, Reso or the connection.
- A profile already active is not applied again when the Mac joins its Wi-Fi network.
- “Active” compares all the settings of the profile: subnet mask, gateway, DNS, search domains, IPv6 and proxies, not only the address.
- Proxy bypass list: the start of an address is accepted, such as `192.168.*`.
- Reso looks for a new version at each launch, instead of once a day. If there is one, a window lets you install it, postpone it or skip it.

### Fixed

- The icon of the app is rounded on macOS 13 to 15. It was square since Beta 1.3.
- “Save as Profile” and “Copy to Profile” keep the search domains, IPv6 and proxies. Applying the saved profile used to erase them.
- When a change fails and the previous settings cannot all be restored, the message says so.
- The IPv6 address shown is the one used on the internet, if there is one, instead of the local link address (`fe80::`).
- Stopping a scan then starting another one no longer makes the progress jump.

### Security

- Reso refuses an update feed without a valid signature, and checks the downloaded file before opening it.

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
