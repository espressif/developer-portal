---
title: "MiniHub turns a single chip into a local smart home hub"
date: 2026-12-07
showAuthor: false
showTableOfContents: true
authors:
  - "he-xin-lin"
tags:
  - ESP32-S31
  - Smart Home
  - MiniHub
summary: "MiniHub is a lightweight smart home hub solution. By handling multi-protocol connectivity, device control, automation rules, networking, user interaction, and updates and maintenance on a single MCU, it eliminates extra host processors and radio co-processors while reducing hardware cost and development complexity."
---

Local smart home hubs often add a host processor and extra radio chips to cover protocols, automation, and on-device UI. [MiniHub](https://minihub.espressif.com/) moves these functions onto a single MCU, starting with ESP32-S31.

## Multi-protocol connectivity

ESP32-S31 integrates 2.4 GHz Wi-Fi 6, Bluetooth 5.4, IEEE 802.15.4, and a Gigabit Ethernet MAC, giving MiniHub a foundation that spans both wireless and wired connectivity.

Building on these capabilities, MiniHub can connect and support a wide range of smart home devices.

{{< figure
    src="img/minihub-s31-connectivity-map.webp"
    alt="MiniHub multi-protocol connectivity and device topology"
    caption="Wireless and wired protocols converge into a single local hub"
    >}}

## Unified device model

MiniHub uses the **Point** model to represent devices across different protocols as consistent control objects. Each physical device corresponds to a single Point, with its state, events, and commands in one format.

A `.mhub` plugin maps a proprietary device protocol into that same Point format. Published plugins can be installed from the [MiniHub plugin store](https://minihub.espressif.com/plugins/).

{{< figure
    src="img/minihub-s31-unified-point.webp"
    alt="Built-in mappings and .mhub plugins convert different device protocols into a unified Point format"
    caption="Devices across different protocols map into consistent Point control objects"
    >}}

## Control and automation

MiniHub runs its web console, rule engine, and external interfaces concurrently on-chip around the unified Point model, enabling unified control and automation across devices of different protocols and brands:

- **Local web console**: Lets you view device status, send control commands, and configure scenes and rules from a browser on the local network.
- **Local automation engine**: Supports device-event and scheduled triggers, multi-condition checks, and step-by-step actions, executing in a closed loop on the local network even during internet outages.
- **Open interfaces**: Provides a REST API, WebSocket event streams, and an optional Model Context Protocol (MCP) service so third-party systems can read states, send commands, and subscribe to events.
- **On-demand cloud bridging**: Optionally adds [ESP RainMaker](https://rainmaker.espressif.com/) Bridge, or integrates vendor clouds and private clouds via `.mhub` plugins to extend remote management.

{{< figure
    src="img/minihub-s31-web-overview.webp"
    alt="MiniHub web console showing device status and controls"
    caption="Device status and control in the local web console"
    >}}

{{< figure
    src="img/minihub-s31-web-rules.webp"
    alt="MiniHub web console showing local automation rules"
    caption="Local automation rules in the web console"
    >}}

{{< figure
    src="img/minihub-s31-web-api.webp"
    alt="MiniHub REST API returning unified Point JSON data"
    caption="REST API returning unified Point data"
    >}}

{{< figure
    src="img/minihub-s31-rainmaker-bridge.webp"
    alt="MiniHub local web console synchronized with the ESP RainMaker mobile app via cloud bridge"
    caption="Local web control and optional ESP RainMaker cloud bridging"
    >}}

## Security and maintenance

MiniHub allocates dedicated storage space for configurations, rules, the web console, and installed plugins. The MiniHub firmware, web UI, and `.mhub` plugins can each be updated independently, with automatic rollback to the previous version if an OTA update fails.

For production security, MiniHub can use hardware features such as Secure Boot, Flash and PSRAM Encryption, Digital Signature, and TEE/APM access management to protect firmware updates, plugin loading, and long-term device maintenance.

## Flexible form-factor expansion

Leveraging the MCU's peripheral interfaces and compute headroom, MiniHub supports expansion across several dimensions:

- **External capability expansion**: Connect an ESP32-C2 wireless dongle or USB storage via interfaces such as USB 2.0 OTG to expand wireless connectivity combinations and storage capacity on demand.
- **Product form-factor expansion**: Beyond background control, MiniHub can integrate display, voice, and vision capabilities to evolve from a headless gateway into diverse form factors for everyday interaction.
- **AI-powered evolution**: Integrate an AI agent built on existing Points, rules, plugins, and open interfaces to query states, trigger controls, or invoke plugins to orchestrate tasks in natural language.

The figure below illustrates these product form factors. Each illustration shows a simplified enclosure for the device type labeled above it.

{{< figure
    src="img/minihub-s31-product-forms.webp"
    alt="Six example MiniHub enclosures corresponding to the labeled device types"
    caption="Product form factors expanded from a headless MiniHub gateway"
    >}}

## MiniHub × Mosaico

[ESP-Mosaico](https://mosaico.ai/en) will soon support connecting to MiniHub simply by entering a device code. Once the MiniHub app on ESP-Mosaico opens for public access, you will be able to quickly try out core features including adding devices, creating scenes, and configuring automations.

{{< figure
    src="img/minihub-pages.webp"
    alt="MiniHub × Mosaico interactive interface for device control, scenes, automation, and settings"
    caption="MiniHub × Mosaico interactive interface"
    >}}

## Conclusion

Combining multi-protocol connectivity, on-chip compute, hardware security, and rich peripherals, MiniHub consolidates hub capabilities that traditionally required multiple chips or an external host onto a single MCU. As a result, solution providers can rapidly build and evolve products on a more streamlined hardware architecture, developers can integrate devices from different vendors and flexibly build control networks through plugins, and users can install community-shared plugins online to expand devices and features on demand.

- **MiniHub Official Website**: [https://minihub.espressif.com/](https://minihub.espressif.com/)
- **GitHub Repository**: [https://github.com/espressif/esp-minihub](https://github.com/espressif/esp-minihub)
