---
title: "ESP32-S31: Build a Local Smart Home Hub on a Single Chip"
date: 2026-11-23
showAuthor: false
showTableOfContents: true
authors:
  - "he-xin-lin"
tags:
  - ESP32-S31
  - Smart Home
summary: "MiniHub is a lightweight smart home hub solution running on ESP32-S31. By handling multi-protocol connectivity, device control, automation rules, networking, user interaction, and updates and maintenance on a single MCU, it eliminates extra host processors and radio co-processors while reducing hardware cost and development complexity."
---

MiniHub is a lightweight smart home hub solution running on **ESP32-S31**. It brings multi-protocol connectivity, device control, automation rules, networking, user interaction, and updates and maintenance onto a single MCU, reducing the need for extra host processors and radio chips while lowering both hardware cost and development complexity.

## Multi-protocol connectivity

ESP32-S31 integrates 2.4 GHz Wi-Fi 6, Bluetooth 5.4, IEEE 802.15.4, and a Gigabit Ethernet MAC, giving MiniHub a foundation that spans both wireless and wired connectivity.

Building on these capabilities, MiniHub can connect and support a wide range of smart home devices.

{{< figure
    src="img/minihub-s31-connectivity-map.webp"
    alt="ESP32-S31 MiniHub multi-protocol connectivity and device topology"
    caption="Wireless and wired protocols converge into a single local hub"
    >}}

## Unified device model

MiniHub uses the **Point** model to translate device capabilities across different protocols into consistent control objects. Each physical device corresponds to a single Point, with its state, events, and commands converted into a unified format.

For vendors or device families not yet supported out of the box, developers can map proprietary protocols into Points through `.mhub` plugins (supporting JSON configurations, QuickJS scripts, or C shared libraries), while users can install community-shared plugins online on demand from the **MiniHub Store**.

{{< figure
    src="img/minihub-s31-unified-point.webp"
    alt="Built-in mappings and .mhub plugins convert different device protocols into a unified Point format"
    caption="Devices across different protocols map into consistent Point control objects"
    >}}

## Control and automation

Powered by ESP32-S31's 320 MHz dual-core RISC-V processor and external PSRAM expansion, MiniHub runs its web console, rule engine, and external interfaces concurrently on-chip around the unified Point model, enabling unified control and automation across devices of different protocols and brands:

- **Local web console**: View device status, send control commands, and configure scenes and rules from a browser on the local network.
- **Local automation engine**: Supports device-event and scheduled triggers, multi-condition checks, and step-by-step actions, executing in a closed loop on the local network even during internet outages.
- **Open interfaces**: Provides a REST API, WebSocket event streams, and an optional MCP service so third-party systems can read states, send commands, and subscribe to events.
- **On-demand cloud bridging**: Optionally add **ESP RainMaker Bridge**, or integrate vendor clouds and private clouds via `.mhub` plugins to extend remote management.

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

In its standard configuration, MiniHub uses 16 MB of flash partitioned into dual 5 MiB OTA application slots alongside dedicated storage space for configurations, rules, the web console, and Store modules. The Hub firmware, web UI, and `.mhub` plugins can each be updated independently, with automatic rollback to the previous version if an OTA update fails.

For production security, ESP32-S31 provides hardware features including Secure Boot, Flash and PSRAM Encryption, Digital Signature, and TEE/APM access management, delivering underlying security protection for firmware updates, plugin loading, and long-term device maintenance.

## Flexible form-factor expansion

Leveraging ESP32-S31's rich peripheral interfaces and compute headroom, MiniHub supports expansion across several dimensions:

- **External capability expansion**: Connect an ESP32-C2 wireless dongle or USB storage via interfaces such as USB 2.0 OTG to expand wireless connectivity combinations and storage capacity on demand.
- **Product form-factor expansion**: Use GPIO, LCD, touch, audio, and camera interfaces to evolve from a headless gateway into a touchscreen hub, in-wall panel, smart speaker, voice assistant, or edge vision gateway.
- **AI-powered evolution**: Integrate an AI agent built on existing Points, rules, plugins, and open interfaces to query states, trigger controls, or invoke plugins to orchestrate tasks in natural language.

{{< figure
    src="img/minihub-s31-product-forms.webp"
    alt="Six product form factors built on MiniHub: Headless Gateway, Touchscreen Hub, In-Wall Panel, Smart Speaker, Voice Assistant, and Vision Gateway"
    caption="Expand into diverse product form factors from a single hub foundation"
    >}}

## MiniHub × Mosaico

**ESP-Mosaico** will soon support connecting to MiniHub simply by entering a device code. Once the app opens for public access, you will be able to quickly try out core features including adding devices, creating scenes, and configuring automations.

{{< figure
    src="img/minihub-pages.webp"
    alt="MiniHub × Mosaico interactive interface for device control, scenes, automation, and settings"
    caption="MiniHub × Mosaico interactive interface"
    >}}

Combining ESP32-S31's multi-protocol connectivity, dual-core compute, hardware security, and rich peripherals, MiniHub consolidates hub capabilities that traditionally required multiple chips or an external host onto a single MCU. As a result, solution providers can rapidly build and evolve products on a more streamlined hardware architecture, developers can integrate devices from different vendors and flexibly build control networks through plugins, and users can install community-shared plugins online to expand devices and features on demand.

- **MiniHub Official Website**: [https://minihub.espressif.com/](https://minihub.espressif.com/)
- **GitHub Repository**: [https://github.com/espressif/esp-minihub](https://github.com/espressif/esp-minihub)
