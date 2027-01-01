# How Reso Works

What Reso does on a Mac, what it needs, and how to check it. For anyone who has to approve the app before installing it.

## In short

| Question | Answer |
|---|---|
| What does it change? | Network settings only, with `networksetup`, the macOS command |
| Does it need administrator rights? | Not to open. To change a setting, macOS decides: see [Administrator rights](#administrator-rights) |
| Does it install anything in the system? | No. A system service exists, but it is optional and off by default |
| Does it contact the internet by itself? | Only to look for a new version |
| Does it collect data? | No. No account, no statistics, no advertising |
| Does it accept incoming connections? | No. It opens no listening port |
| Is the code available? | Yes, all of it, under the MIT License |
| Is it signed by Apple? | No. See [Known limits](#known-limits) |

## Requirements

- macOS 13 or later, Intel or Apple silicon. The widget requires macOS 14.
- No kernel extension, system extension, VPN profile or configuration profile.
- No other software. The only library included is [Sparkle](https://sparkle-project.org), for updates.

macOS may ask for these permissions. Reso works if they are refused, without the feature concerned.

| Permission | Used for | Requested |
|---|---|---|
| Notifications | Report a profile applied based on Wi-Fi | At the first launch |
| Location | Read the name of the Wi-Fi network. macOS requires it since macOS 14. The position is not read | On demand |
| Local network | Find the devices of the local network | By macOS, at the first scan |

## Changing network settings

When a profile is applied, Reso:

1. checks the addresses;
2. reads the current settings of the interface;
3. runs `networksetup` for the address, DNS servers, search domains, IPv6 and proxies;
4. if a command fails, restores the previous settings and shows the cause.

A profile changes nothing until it is applied. Reso only applies one by itself if the profile is linked to a Wi-Fi network.

The settings stay in macOS: they remain after Reso is closed or deleted.

The “Show console” setting displays each command, at the bottom of the window.

## Administrator rights

Reso always runs with the rights of the account, never as root.

| Situation | Result |
|---|---|
| Administrator account | macOS accepts the change without a password. This is the default of macOS, for every app |
| Administrator account, with “Require an administrator password to access system-wide settings” on | macOS asks for the password |
| Standard account | macOS asks for an administrator password |
| Flushing the DNS cache | macOS asks for the password |

macOS displays the password prompt and keeps the password. Reso never receives it.

### Optional system service

“Stop Asking for the Password” installs a small service that runs as root. It requires macOS 14, an Apple chip and an administrator password.

| Item | Detail |
|---|---|
| Files | `/Library/PrivilegedHelperTools/com.reso.service`, `/Library/LaunchDaemons/com.reso.service.plist` |
| Who can use it | One account, with the exact copy of Reso that installed it. Checked by its signature hash |
| What it accepts | 16 `networksetup` subcommands that change addresses, DNS and proxies, and the DNS cache flush. [Full list](../Reso/Services/PrivilegedCommand.swift) |
| What it refuses | Everything else |
| Network access | None of its own |

After an update, the service refuses the new version until the authorization is renewed.

## Network connections

### Without any action

| Destination | When | Purpose |
|---|---|---|
| `nhurstel.github.io`, HTTPS | While Reso is open, once a day at most | Look for a new version |

To turn this check off:

```bash
defaults write com.reso.app SUEnableAutomaticChecks -bool false
```

### On demand

| Destination | Action | Traffic |
|---|---|---|
| `github.com`, `release-assets.githubusercontent.com`, HTTPS | Install an update | Download of the `.dmg` file |
| `api.ipify.org`, HTTPS | Show the public IP address | One request |
| `speed.cloudflare.com`, HTTPS | Measure the speed | 25 MB received, 10 MB sent |
| Gateway, or `8.8.8.8` without a gateway | Start monitoring | One ping per second |
| DNS servers of the Mac | Start monitoring | One query per second for `apple.com` |
| Local network | Scan the network | Ping of each address (1,022 at most), name lookups, Bonjour |
| Selected device | Scan its ports | TCP connection to 19 common ports |
| Local network, UDP port 9 | Wake a device | One Wake-on-LAN packet |
| Address entered | Ping, traceroute, DNS lookup | Standard macOS commands |

The external services receive the public IP address of the Mac, like any website. They receive no profile, network name or identifier.

A network scan or a port scan can trigger an alert in a monitored network.

## Data on the Mac

| Data | Location | Protection |
|---|---|---|
| Profiles, groups, history, Wake-on-LAN devices | `~/Library/Application Support/Reso/` | Encrypted, AES-256-GCM |
| Encryption key | Keychain, `com.reso.app` | Keychain of the account |
| Settings of the app | `~/Library/Preferences/com.reso.app.plist` | None |
| Widget: address, Wi-Fi name, throughput, favorite profiles | `~/Library/Preferences/com.reso.shared.plist` | **None, readable by the apps of the account** |
| Log | macOS log, `com.reso.app` | Addresses and network names hidden by macOS |
| Monitoring | Memory only | Erased when Reso is closed |

Two files are only created on request, and are not encrypted:

- the `.resoprofile` export, with addresses and servers;
- the bug report, which may contain addresses and network names. Reso does not send it.

## Programs started

Useful to recognize Reso in a security tool. All are part of macOS.

| Program | Purpose |
|---|---|
| `networksetup` | Change the settings |
| `ping`, `ping6`, `traceroute`, `traceroute6`, `dig`, `arp` | Diagnostics, monitoring, network scan |
| `dscacheutil`, `killall -HUP mDNSResponder` | Flush the DNS cache |
| `osascript` | Show the password prompt of macOS |
| `sh` | Reopen Reso after a change of language |

At launch, Reso runs this command. The service named does not exist, so nothing changes: the answer shows whether macOS requires a password.

```bash
networksetup -setdnsservers Reso-Service-Inexistant 192.0.2.1
```

## Updates

1. Reso reads the [update feed](https://nhurstel.github.io/Reso/appcast.xml).
2. If there is a new version, a window offers to install it. Nothing is installed without approval, unless automatic installation is checked in this window.
3. Sparkle checks the EdDSA signature of the file with the key included in Reso. A file with a wrong signature is refused.

## Known limits

- **No Apple certificate.** Reso is not notarized: Apple has not checked it, and macOS blocks its first launch. The signature does not prove who made the app.
- **No sandbox.** macOS does not allow a sandboxed app to change network settings this way. Reso has the same access to files as the account.
- **Library validation is off.** Without a certificate, macOS would otherwise refuse Sparkle. On Apple silicon with macOS 14, Reso can only load its exact copy of Sparkle. Elsewhere, this protection does not exist.
- **Malware on the account.** It could change the profiles, and use the optional service through Reso. The service would only give it access to network settings.
- **No independent audit.** Reso is a beta version, maintained by one person.

The technical reasons are in the [development documentation](development.md#signature).

## Checking by yourself

- **Read the code**: [commands run](../Reso/Services/NetworkCommandPlanner.swift), [rights](../Reso/Services/NetworkSetupExecutor.swift), [system service](../ResoService/main.swift), [encryption](../Reso/Services/EncryptionService.swift).
- **Build the app** from the code, without the `.dmg` file: [instructions](development.md#building).
- **Compare the download** with the SHA-256 shown on the [release page](https://github.com/nhurstel/Reso/releases):

  ```bash
  shasum -a 256 ~/Downloads/Reso-Beta-*.dmg
  ```

- **Show the special rights** of the app. Two are expected, `disable-library-validation` and `location`:

  ```bash
  codesign -d --entitlements - /Applications/Reso.app
  ```

- **Watch its connections** while it is open:

  ```bash
  nettop -p "$(pgrep -x Reso)"
  ```

## Removing Reso

1. If the service is installed: settings of Reso, “Password”, “Remove Authorization”. Without Reso, use [these commands](guide.md#remove-the-authorization).
2. If “Open Reso at login” is on, turn it off.
3. Quit Reso, then move `Reso.app` to the Trash.

Network settings stay as they are. To also erase the data, **profiles included, without a way back**:

```bash
rm -rf ~/Library/Application\ Support/Reso ~/Library/Caches/com.reso.app ~/Library/HTTPStorages/com.reso.app
defaults delete com.reso.app
defaults delete com.reso.shared
security delete-generic-password -s com.reso.app -a profile-encryption-key
```

A question without an answer here? [Open an issue](https://github.com/nhurstel/Reso/issues/new/choose).
