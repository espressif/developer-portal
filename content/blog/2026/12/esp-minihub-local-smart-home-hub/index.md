---
title: "MiniHub turns a single chip into a local smart home hub"
date: 2026-12-08
showAuthor: false
showTableOfContents: true
authors:
  - "he-xin-lin"
tags:
  - Smart Home
  - MiniHub
summary: "MiniHub is a lightweight local smart home hub solution. By bringing together multi-protocol connectivity, device control, automation rules, networking, user interaction, and updates and maintenance, it lowers hardware requirements and development complexity."
---

Connecting a single device is the easy part of building a smart home hub. The harder part is keeping devices from different vendors working together when their automations depend on a cloud service or a dedicated computer. If the internet connection drops or that computer shuts down, even something as simple as a motion sensor turning on a light can stop working.

[MiniHub](https://minihub.espressif.com/) runs those automations locally on a single MCU, so the home stays responsive offline without a dedicated computer. By combining multi-protocol connectivity and on-chip processing, MiniHub gives product teams a simpler hardware design to build on. Its open plugin system lets developers integrate devices from different vendors and gives users a way to add support for new devices and features through community-shared plugins.

## Layered architecture

MiniHub adopts a **Host-and-plugin layered architecture**. Standard wireless and network protocol stacks—spanning Wi-Fi, Bluetooth LE Mesh, Zigbee, Thread, and Matter alongside Ethernet, MQTT, and Modbus—are centrally maintained in the Host together with core scheduling, allowing smart devices across protocols to connect locally out of the box. Above the Host, plugins extend third-party ecosystems on demand, while the web console and local screen UI remain decoupled for independent customization—with firmware, plugins, and UI all supporting independent OTA updates.

{{< figure
    src="img/minihub-layered-architecture.webp"
    alt="ESP-MiniHub layered software architecture decoupling Host protocol stacks and scheduling from plugins, replaceable UI, and independent OTA updates"
    caption="Host-and-plugin layered architecture with replaceable UI and independent OTA updates"
    >}}

## Unified device model

MiniHub uses the **Point** model to represent devices across different protocols as consistent control objects. Each physical device corresponds to a single Point, with its state, events, and commands in one format. Rules and scenes bind directly to Points, so replacing an underlying device or switching protocols requires no rule rewrites.

{{< figure
    src="img/minihub-unified-point.webp"
    alt="Devices across Zigbee, BLE Mesh, Matter, and Wi-Fi map into unified Point objects with standardized state, events, and commands, decoupling automation rules and scenes from underlying hardware"
    caption="Devices across different protocols map into consistent Point control objects, keeping rules and scenes decoupled from underlying hardware"
    >}}

## Control and automation

MiniHub runs its web console, rule engine, and external interfaces concurrently on-chip around the unified Point model, enabling unified control and automation across devices of different protocols and brands:

- **Local web console**: Lets you view device status, send control commands, and configure scenes and rules from a browser on the local network.
- **Local automation engine**: Supports device-event and scheduled triggers, multi-condition checks, and step-by-step actions, executing in a closed loop on the local network even during internet outages.
- **Open interfaces**: Provides a REST API and WebSocket event streams so third-party systems can read states, send commands, and subscribe to events, while an on-board Model Context Protocol (MCP) service lets AI agents invoke the same capabilities directly.
- **On-demand remote management**: Optionally enables [ESP RainMaker](https://rainmaker.espressif.com/) cloud bridging or a Tailscale tunnel when remote access is needed.

{{< figure
    src="img/minihub-web-overview.webp"
    alt="MiniHub web console showing device status and controls"
    caption="Device status and control in the local web console"
    >}}

{{< figure
    src="img/minihub-web-rules.webp"
    alt="MiniHub web console showing local automation rules"
    caption="Local automation rules in the web console"
    >}}

{{< figure
    src="img/minihub-web-api.webp"
    alt="MiniHub REST API returning unified Point JSON data"
    caption="REST API returning unified Point data"
    >}}

{{< figure
    src="img/minihub-rainmaker-bridge.webp"
    alt="MiniHub local web console synchronized with the ESP RainMaker mobile app via cloud bridge"
    caption="Local web control and optional ESP RainMaker cloud bridging"
    >}}

## On-demand plugin expansion

For additional brands, proprietary protocols, vendor or private clouds, and custom ecosystems, `.mhub` plugins map external devices into the same unified Point format and can be installed on demand from the [MiniHub plugin store](https://minihub.espressif.com/plugins/). Plugins support multiple development approaches—including declarative JSON configurations, JavaScript scripts, and native ELF modules—so developers can choose the workflow that best fits their needs and keep extending device support without modifying the core firmware.

{{< figure
    src="img/minihub-plugin-store.webp"
    alt="MiniHub plugin store showcasing .mhub plugins and support for L1 JSON, L2 JavaScript, and L3 native ELF development"
    caption="Install .mhub plugins on demand or build new integrations with JSON, JavaScript, or native ELF"
    >}}

## Flexible form-factor expansion

Leveraging the MCU's peripheral interfaces and compute headroom, MiniHub supports expansion across several dimensions:

- **External capability expansion**: Connect an ESP32-C2 wireless dongle or USB storage via interfaces such as USB 2.0 OTG to expand wireless connectivity combinations and storage capacity on demand.
- **Product form-factor expansion**: Beyond background control, MiniHub can integrate display, voice, and vision capabilities to evolve from a headless gateway into diverse form factors for everyday interaction.
- **AI-powered evolution**: Integrate an AI agent built on existing Points, rules, plugins, and open interfaces to query states, trigger controls, or invoke plugins to orchestrate tasks in natural language.

The figure below illustrates these product form factors. Each illustration shows a simplified enclosure for the device type labeled above it.

{{< figure
    src="img/minihub-product-forms.webp"
    alt="Six example MiniHub enclosures corresponding to the labeled device types"
    caption="Product form factors expanded from a headless MiniHub gateway"
    >}}

## MiniHub × Mosaico

[ESP-Mosaico](https://mosaico.ai/en) will soon let you install and run the MiniHub application directly through the [IDEA Center](https://mosaico.ai/en/software). Once the app opens for public access, you will be able to quickly try out core features right on ESP-Mosaico, including adding devices, creating scenes, and configuring automations.

{{< figure
    src="img/minihub-pages.webp"
    alt="MiniHub × Mosaico interactive interface for device control, scenes, automation, and settings"
    caption="MiniHub × Mosaico interactive interface"
    >}}

## Conclusion

With the Host handling protocols and the unified Point model while plugins and replaceable UIs carry product differentiation, MiniHub separates underlying hub infrastructure from product-specific features. Teams building custom gateways or interactive smart home devices can focus directly on their own business logic and user experience rather than assembling multi-protocol stacks and scheduling from scratch. To explore further or get started, visit the official website or the GitHub repository:

- **MiniHub Official Website**: [https://minihub.espressif.com/](https://minihub.espressif.com/)
- **GitHub Repository**: [https://github.com/espressif/esp-minihub](https://github.com/espressif/esp-minihub)
