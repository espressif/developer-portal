---
title: "Espressif Introduces ESP-Weaver: Bringing ESP RainMaker Devices to Home Assistant"
date: 2026-12-21
authors:
  - "esp-rainmaker-team"
tags:
  - ESP RainMaker
  - Home Assistant
  - ESP-Weaver
  - IoT
summary: "ESP-Weaver is Espressif's official Home Assistant integration for ESP RainMaker devices. YAML-based product Profiles map RainMaker parameters to Home Assistant entities, enabling local control and automations without changing the existing firmware. This article provides an overview of how ESP-Weaver works, its key capabilities, and how to get started."
---
Both [ESP RainMaker](https://rainmaker.espressif.com) and [Home Assistant](https://www.home-assistant.io/) are widely used in the smart home space: one as an end-to-end smart device platform, the other as a leading open-source hub for local control and automation. Yet until now, connecting the two has required significant manual effort. Developers typically had to build custom cloud-to-cloud integrations, maintain separate bridges, or write bespoke scripts just to expose RainMaker devices to Home Assistant.

The core challenge is that RainMaker and Home Assistant use different device models. RainMaker follows a `Node` → `Device` → `Parameter` structure, while Home Assistant represents capabilities through entities on platforms such as `light`, `sensor`, and `switch`. Each platform has its own states and attributes. Implementing and maintaining these mappings separately for every product adds development and maintenance work.

ESP-Weaver is Espressif's solution for connecting products built with ESP RainMaker to Home Assistant locally, without changing their existing firmware.

## What Is ESP-Weaver?
ESP-Weaver is Espressif's official local integration for Home Assistant. It translates between RainMaker and Home Assistant without modifying firmware application logic or requiring custom Home Assistant integration code. Each product's Home Assistant entities are defined in a YAML-based product Profile.

ESP-Weaver discovers RainMaker devices on the local network if local control is enabled in the device firmware. It establishes a secure connection, reads the device configuration and parameters, and creates Home Assistant entities according to the selected Profile.

Home Assistant communicates directly with devices on the local network. It does not need the RainMaker cloud or a RainMaker account. Existing RainMaker cloud features remain available, including firmware updates and remote device management through the ESP RainMaker App and cloud services.

{{< figure
    src="img/esp-weaver-architecture-en.webp"
    alt="Architecture diagram showing how ESP-Weaver enables local communication between ESP RainMaker devices and Home Assistant. ESP-Weaver discovers devices via mDNS, establishes a secure connection using Sec0, Sec1, or Sec2, and reads or writes device configuration and parameters through the esp_local_ctrl endpoint. YAML-based Product Profiles map device parameters to Home Assistant entities, which can be used for dashboards, automations, and MCP Server access. ESP RainMaker App and cloud services continue to handle provisioning, OTA updates, and remote device management."
    caption="ESP-Weaver Architecture"
    >}}

For example, selecting the built-in `Lightbulb` product maps the device light to a Home Assistant light entity. Selecting `Temperature sensor` maps its `Temperature` parameter to a sensor entity. Profiles match parameters by name and define value conversions and entity attributes.

## ESP-Weaver and ESPHome
Developers looking to connect Espressif devices to Home Assistant often consider [ESPHome](https://esphome.io/), a popular open-source framework for building Home Assistant-compatible firmware. While both tools bring ESP-based devices into Home Assistant, they differ mainly in how firmware is developed and managed.

ESPHome uses its own configuration files to define device functionality and generate firmware. It is suited to projects where firmware is managed in the ESPHome ecosystem.

ESP-Weaver does not generate firmware. It works with firmware developed by manufacturers using the ESP RainMaker SDK. A product Profile determines how the device appears in Home Assistant.

For RainMaker products already in production or under development, ESP-Weaver adds Home Assistant integration while preserving the existing firmware architecture.

## Key Capabilities and Ecosystem Expansion of ESP-Weaver

ESP-Weaver bridges ESP RainMaker products and Home Assistant with minimal development overhead while making it easy to scale support across product lines. Below is an overview of its core capabilities, including onboarding existing or new devices, mapping parameters via product Profiles, and maintaining reliable, encrypted local communication.

### Add existing and new products

For existing RainMaker products, whether a firmware update is needed depends on whether local control is already enabled.

- **Local control enabled**: Devices can be added directly through ESP-Weaver.
- **Local control not enabled**: Update the firmware to enable local control. For products that support OTA updates, this can be done through an OTA firmware update.

For products under development, manufacturers should enable local control before finalizing the firmware and prepare a matching Profile, either by using a built-in reference Profile or creating a custom YAML one (as described below). The product can then integrate with Home Assistant out of the box.

Manufacturers do not need to move to another firmware ecosystem or rewrite the device application logic.

### Map entities with product Profiles

A YAML-based product Profile describes the mapping between a product and its Home Assistant entities. The Profile matches firmware parameters by name and specifies the relevant entity platforms, attributes, value conversions, and enum mappings.

{{< figure
    src="img/esp-weaver-profile-mapping-en.webp"
    alt="Diagram showing how an ESP-Weaver Product Profile maps ESP RainMaker firmware parameters to Home Assistant entities. The YAML-based Profile matches RainMaker devices and parameters by name, defines entity platforms, attributes, value conversions, and enum mappings, then creates corresponding Home Assistant entities such as lights, switches, sensors, and climate controls."
    caption="ESP-Weaver Profile Mapping"
    >}}

ESP-Weaver supports 25 Home Assistant entity platforms, including `light`, `switch`, `fan`, `climate`, `cover`, `lock`, `sensor`, `binary_sensor`, `media_player`, and `alarm_control_panel`. These platforms cover lighting, switches, fans, climate control, window coverings, door locks, environmental sensing, security alarms, and media playback.

Each Profile represents one product. Espressif provides built-in reference Profiles for common standard device types and selected extended device types.

Manufacturers can submit Profiles for their products to the [esp-weaver-profiles repository](https://github.com/espressif/esp-weaver-profiles) on GitHub. After a Profile is added, users can select the product from the ESP-Weaver product list.

When ESP-Weaver already supports an entity type, adding a new product only requires its Profile. The integration itself does not need to change.

For details on mapping Profiles to firmware parameters, see [ESP-Weaver: Product Profile and Firmware Mapping](https://github.com/espressif/esp_weaver/blob/master/docs/esp_weaver_product_profile_and_firmware_mapping.md).

### Local Communication Without Cloud Dependency

ESP-Weaver communicates directly with devices over the local network and polls device status every 60 seconds.

Local control continues to work when the internet connection is unavailable, as long as the local network is running.

If a device goes offline, the integration tries to reconnect. When the device comes back online, its entity states are restored automatically.

### Secure Connections

ESP-Weaver supports encrypted local connections between Home Assistant and devices where available, based on the security level selected for local control in ESP RainMaker.

During setup, ESP-Weaver uses the Local Proof of Possession (Local PoP) generated by the device to establish the local connection.

## Getting started

Adding an ESP RainMaker device to Home Assistant with ESP-Weaver involves two main steps: device configuration and Home Assistant setup.

- **On the device side**: RainMaker products need local control enabled and must be provisioned with Wi-Fi credentials through the ESP RainMaker Home App. Starting with ESP RainMaker Home App 6.7.0, you can view the device's **Local PoP** under **Node details** after adding the device. To try ESP-Weaver without development tools, visit Espressif's ESP RainMaker [Evaluation Hub](https://evaluation.rainmaker.espressif.com) and use a web browser to flash the [led_light example](https://evaluation.rainmaker.espressif.com/en/specs?id=RainMaker_led_light) firmware to a supported ESP32-series development board.

- **On the Home Assistant side**: After installing ESP-Weaver, open the setup wizard and select the manufacturer, product, and device. The device entities then appear in Home Assistant and can be added to dashboards and automations.

For detailed instructions, see [ESP-Weaver User Guide: Integrating RainMaker Devices with Home Assistant](https://github.com/espressif/esp_weaver/blob/master/docs/esp_weaver_user_guide.md).

Manufacturers who want their products to appear in the ESP-Weaver product list need to create and submit a Profile. See [ESP-Weaver: Product Profile and Firmware Mapping](https://github.com/espressif/esp_weaver/blob/master/docs/esp_weaver_product_profile_and_firmware_mapping.md).

## Related Resources

- [ESP-Weaver GitHub Repository](https://github.com/espressif/esp_weaver)
- [ESP-Weaver Product Profiles Repository](https://github.com/espressif/esp-weaver-profiles)
- [ESP RainMaker Evaluation Hub](https://evaluation.rainmaker.espressif.com)
- [Report Issues](https://github.com/espressif/esp_weaver/issues)