<h1>
  <img src=".github/images/banner.svg" alt="Reso. One Mac, many networks" width="100%">
</h1>

[![Version](https://img.shields.io/github/v/release/nhurstel/Reso?include_prereleases&label=version&color=111316)](https://github.com/nhurstel/Reso/releases)
[![Tests](https://github.com/nhurstel/Reso/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/nhurstel/Reso/actions/workflows/ci.yml)

Free and open source Mac app. It saves network settings in profiles, then applies them.

**[Download](https://github.com/nhurstel/Reso/releases)** · [Guide](docs/guide.md) · [How it works](docs/how-it-works.md) · [Changelog](CHANGELOG.md) · [Report a bug](https://github.com/nhurstel/Reso/issues/new/choose)

<p>
<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/images/reso-dark.png">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/reso-light.png">
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-dark.gif">
  <img src="docs/images/demo-light.gif" alt="Demo: a profile is selected, then applied. It becomes active." width="100%">
</picture>
</p>

## Features

- **Profiles**: IP address, DNS and proxy, applied on demand or based on Wi-Fi
- **Monitoring**: live throughput, latency and packet loss
- **Diagnostics**: ping, traceroute, DNS, public address and speed
- **Local network**: devices, open ports and Wake-on-LAN
- **Menu bar and widget**: addresses, profiles and throughput

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/monitoring-dark.png">
  <img src="docs/images/monitoring-light.png" alt="Monitoring screen: measurements and throughput chart" width="49%">
</picture>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/diagnostics-dark.png">
  <img src="docs/images/diagnostics-light.png" alt="Diagnostics screen: traceroute, with the latency of each hop" width="49%">
</picture>
</p>

## Installation

macOS 13 or later, Intel or Apple silicon. Beta version, in English and French.

1. [Download the `.dmg` file](https://github.com/nhurstel/Reso/releases), then drag `Reso.app` to Applications.
2. Open Reso. macOS blocks the first launch, because the app has no Apple certificate.
3. In System Settings, Privacy & Security, select “Open Anyway”.

On macOS 13 and 14, step 3 becomes: right-click `Reso.app`, then “Open”.

**Before installing**: [How Reso works](docs/how-it-works.md) lists its rights, its connections, its data and its limits.

## Contributing

[Contributing](CONTRIBUTING.md) · [Development](docs/development.md) · [Security](SECURITY.md)

[MIT License](LICENSE), except the author’s signature. Reso includes Sparkle, also under the [MIT License](Reso/Resources/License-Sparkle.txt).

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/signature-small-on-black.svg">
  <img src="docs/images/signature-small.svg" alt="Nathan HURSTEL" height="48">
</picture>
</p>
