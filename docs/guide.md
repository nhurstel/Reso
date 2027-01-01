# Reso Guide

Using the app: common tasks, settings and troubleshooting. Installation is described in the [README](../README.md#installation).

Version Beta 1.6.1, documentation of January 1, 2027

## Tasks

### Save an interface as a profile

Result: a new profile contains the settings of the interface.

1. In the Interfaces screen, select an interface.
2. Select “Save as Profile”.

### Change the address of an interface

Result: the interface uses the new address, without going through a profile.

1. In the Interfaces screen, select an interface.
2. Select the IP address, the subnet mask or the gateway.
3. Enter the values, then select “Apply Address”.

The interface switches to manual mode. The current DNS servers are kept. On failure, Reso restores the previous settings.

### Organize profiles in groups

Result: the profiles of the group are together in the list and in the menu bar.

1. In the Profiles screen, select the “New Group” icon.
2. Enter a name and, if needed, check profiles. A group can stay empty.
3. Select “Create Group”.

| Action | Method |
|---|---|
| Add a profile to the group | “+” next to the name of the group, or drag the profile onto the group |
| Change the order of profiles | Drag a profile between two others |
| Change the order of groups | Drag the name of the group |
| Move several profiles | Select them with ⌘, then drag one of them |
| Remove a profile from the group | Drag it to “No group” |

Dropping a profile on “Favorites” adds it to the favorites. Dropping it on “No group” removes it.

The “…” menu of the group edits or deletes it. Deleting a group keeps its profiles.

### Apply a profile

Result: the profile is marked “Active”. The change is recorded in the history.

Applying a profile replaces the IP, DNS and proxy settings of the interface. The connection may drop for a few seconds.

1. In the Profiles screen, select a profile.
2. Select “Apply Profile”.
3. If macOS asks for it, enter the administrator password.

On failure, Reso restores the previous settings and shows the cause.

### Apply a profile based on the Wi-Fi network

Result: the profile is applied each time the Mac joins the given Wi-Fi network.

Since macOS 14, reading the network name (SSID) requires location access. Reso does not use the location.

1. In the Profiles screen, select a profile, then “Edit Profile…”.
2. In the “Wi-Fi switching” section, check “Apply this profile when the Mac joins a Wi-Fi network”.
3. Enter the names of the Wi-Fi networks, separated by commas.
4. Select “Save Profile”.

### Import profiles

Result: the profiles of the `.resoprofile` file are added to the list. Their Wi-Fi switching is turned off.

A profile determines the path of network traffic. Only import addresses you know.

1. In the Profiles screen, select the “Import” icon, then the file.
2. Check the addresses shown.
3. Select “Import Profiles”.

### Stop entering the password

Result: Reso changes network settings and flushes the DNS cache without a password.

Depending on the Mac, this authorization is not needed:

| Situation | Without authorization | With authorization |
|---|---|---|
| Administrator account | Requested for the DNS cache | Not requested |
| Administrator account, settings protected by macOS | Requested at each change | Not requested |
| Standard account | Requested at each change | Not requested |

1. Open the settings of Reso, then “Password”.
2. Select “Stop Asking for the Password”.
3. Enter an administrator password.

The authorization installs a small system service. It only obeys this exact version of Reso, on this account, and only accepts the network commands of Reso. After an update, a notice offers to renew it.

Malware already running on the account could change the profiles of Reso, and therefore the settings applied.

Requirements: macOS 14 and an Apple chip. On other Macs, macOS asks for the password.

### Remove the authorization

Result: macOS asks for the password again.

In the settings of Reso, “Password”, select “Remove Authorization”. Do this before deleting Reso. Without Reso, these commands have the same effect:

```bash
sudo launchctl bootout system/com.reso.service
sudo rm /Library/LaunchDaemons/com.reso.service.plist /Library/PrivilegedHelperTools/com.reso.service
```

Until Beta 1.5, Reso installed another authorization, valid for every app of the account. It is no longer used. A notice offers to remove it. Without Reso:

```bash
sudo rm /etc/sudoers.d/reso
```

### Protect the network settings of the Mac

Result: no app changes network settings without a password.

By default, macOS lets any app opened with an administrator account change addresses, DNS servers and proxies.

1. Open System Settings, then “Privacy & Security”.
2. Select “Advanced…”.
3. Turn on “Require an administrator password to access system-wide settings”.

The authorization of Reso remains valid.

### Change the language

Result: Reso is in English or in French.

1. Open the settings of Reso, then “General”.
2. Select a language, then “Restart Reso”.

The widget follows the language of macOS.

### Send a bug report

Result: a `.log` file contains the system information and the latest log messages.

1. In the Help menu, select “Bug Report”.
2. Check the content of the file. It may contain IP addresses and network names.
3. [Open an issue on GitHub](https://github.com/nhurstel/Reso/issues/new/choose), then attach the file.

## Reference

### Settings

| Setting | Default | Effect |
|---|---|---|
| Open Reso at login | Off | Reso starts after logging in to the macOS account |
| Show Reso in the menu bar | On | IP addresses and profiles available without opening the window |
| Language | Automatic | English, French or the language of macOS. French on a Mac in French, otherwise English |
| Appearance | Automatic | Light, dark or the system setting |
| Maximum number of entries | 20 | Size of the history, from 5 to 200. The oldest entries are deleted |
| Show console | Off | Log of the commands that were run, at the bottom of the window |
| Switch profile based on Wi-Fi | On | Reso applies the associated profile as soon as the Mac joins this Wi-Fi network |
| Show a notification at each switch | On | macOS notification with the name of the profile |

### Keyboard shortcuts

| Action | Shortcut |
|---|---|
| Show a screen | ⌘1 to ⌘7 |
| New profile | ⌘N |
| New group | ⇧⌘N |
| Save as profile | ⇧⌘S |
| Import profiles | ⇧⌘I |
| Export profiles | ⇧⌘E |
| Refresh interfaces | ⌘R |
| Bug report | ⇧⌘B |

### States

| Symbol | State | Meaning |
|---|---|---|
| ■ | Critical | Action required |
| × | Connection lost | Three measurements in a row without reception. The values shown are no longer updated |
| ▲ | Warning | Check required |
| ◇ | Outdated | Last known value, too old |
| ○ | No data | No value received |
| ● | OK | Normal state |

### Data and external services

| Data | Handling |
|---|---|
| Profiles, groups, history, Wake-on-LAN devices | Encrypted files (AES-256-GCM) in `~/Library/Application Support/Reso/`. Key stored in the Keychain |
| `.resoprofile` export file | Unencrypted JSON, including addresses and servers |

| External service | Use |
|---|---|
| `nhurstel.github.io` | Automatic update check |
| `github.com` | Download of an update, after approval |
| `api.ipify.org` | Public IP address, on demand |
| `speed.cloudflare.com` | Speed measurement, on demand |

Each external service receives the public IP address of the Mac. Reso sends no usage statistics. While monitoring, Reso queries the DNS servers for the name `apple.com` to measure their response time.

### Limits

- Local network: IPv4 addresses only, /22 subnet at most, or 1,022 addresses.
- Port scan: 19 common TCP ports.
- Monitoring: last five minutes, not saved.
- Wi-Fi switching and widget: only work while Reso is open.
- DHCP profiles of the same interface: the active profile is inferred from the history. Without a history entry, it cannot be identified.

## Troubleshooting

| Symptom | Cause | Solution |
|---|---|---|
| macOS refuses to open Reso | App without a Developer ID | Follow the [installation steps](../README.md#installation), or enter `xattr -dr com.apple.quarantine /Applications/Reso.app` in Terminal |
| macOS asks for the password at each change | Standard account, or macOS option turned on | See “Stop entering the password” |
| The profile does not change with the Wi-Fi network | No location access | System Settings, Privacy & Security, Location Services |
| A device is not detected | Device outside the subnet, or not responding to ping and ARP | Check the address and the subnet mask, then scan again |
| The widget shows “Outdated” | Reso has been closed for more than 45 min | Open Reso |
