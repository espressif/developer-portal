---
title: "MiniHub turns a single chip into a local smart home hub"
date: 2026-12-07
showAuthor: false
showTableOfContents: true
authors:
  - "he-xin-lin"
tags:
  - Smart Home
  - MiniHub
summary: "MiniHub is a lightweight local smart home hub solution. By bringing together multi-protocol connectivity, device control, automation rules, networking, user interaction, and updates and maintenance, it lowers hardware requirements and development complexity."
---

The hard part of building a smart home hub has never been connecting a single device—it is keeping everything running reliably and openly at home without relying on the cloud or a dedicated computer. [MiniHub](https://minihub.espressif.com/) answers that with a local hub that is compact and self-contained like firmware, so product teams can ship diverse hardware fast and homes stay responsive offline, yet open and extensible like a platform, so developers and users can keep adding new devices and capabilities.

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
