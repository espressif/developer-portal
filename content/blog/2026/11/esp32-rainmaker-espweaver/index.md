---
title: "Espressif Introduces ESP-Weaver: Bringing ESP RainMaker Devices to Home Assistant"
date: 2026-11-23
authors:
  - "esp-rainmaker-team"
tags:
  - ESP RainMaker
  - Home Assistant
  - ESP-Weaver
  - IoT
summary: "ESP-Weaver is Espressif's official Home Assistant integration for ESP RainMaker devices. YAML-based product Profiles map RainMaker parameters to Home Assistant entities, enabling local control, automations, and MCP-based AI interactions without changing the existing firmware."
---
ESP RainMaker is Espressif's end-to-end platform for smart devices. It covers device model definition, application development, and device management. With the ESP RainMaker SDK, developers can define device models and use built-in cloud connectivity, state synchronization, and OTA updates while focusing on their application logic.

Smart homes often include devices from different brands that operate independently. Supporting voice assistants and platforms such as Amazon Alexa and Google Assistant can require separate integrations and certifications. Some manufacturers need a way to connect their products with broader smart home ecosystems while keeping control responsive and local.

Home Assistant provides one such option. The open-source platform brings devices from different brands and protocols into one local interface, where users can manage devices and create automations such as turning on lights at sunset.

RainMaker and Home Assistant use different device models. RainMaker follows a `Node` → `Device` → `Parameter` structure, while Home Assistant represents capabilities through entities on platforms such as `light`, `sensor`, and `switch`. Each platform has its own states and attributes. Implementing and maintaining these mappings separately for every product adds development and maintenance work.

ESP-Weaver is Espressif's solution for connecting products built with ESP RainMaker to Home Assistant locally, without changing their existing firmware architecture.

## What Is ESP-Weaver?
ESP-Weaver is Espressif's official local integration for Home Assistant. It translates between RainMaker and Home Assistant without modifying firmware application logic or requiring custom Home Assistant integration code. Each product's Home Assistant entities are defined in a YAML-based product Profile.

ESP-Weaver discovers RainMaker devices on the local network if local control is enabled in the device firmware. It establishes a secure connection, reads the device configuration and parameters, and creates Home Assistant entities according to the selected Profile.

Home Assistant communicates directly with devices on the local network. It does not need the RainMaker cloud or a RainMaker account. Existing RainMaker cloud features remain available, including firmware updates and remote device management through the ESP RainMaker App and cloud services.

{{< figure
    src="img/esp-weaver-architecture-en.webp"
    alt="Architecture diagram showing how ESP-Weaver enables local communication between ESP RainMaker devices and Home Assistant. ESP-Weaver discovers devices via mDNS, establishes a secure connection using Sec0, Sec1, or Sec2, and reads or writes device configuration and parameters through the esp_local_ctrl endpoint. YAML-based Product Profiles map device parameters to Home Assistant entities, which can be used for dashboards, automations, and MCP Server access. ESP RainMaker App and cloud services continue to handle provisioning, OTA updates, and remote device management."
    caption="ESP-Weaver Architecture"
    >}}

For example, selecting the built-in `Light Bulb` product maps the device light to a Home Assistant light entity. Selecting `Temperature Sensor` maps its `temperature` parameter to a sensor entity. Profiles match parameters by name and define value conversions and entity attributes.

## ESP-Weaver and ESPHome
ESP-Weaver and ESPHome differ mainly in how firmware is developed and managed.

ESPHome uses its own configuration files to define device functionality and generate firmware. It is suited to projects where firmware is managed in the ESPHome ecosystem.

ESP-Weaver does not generate firmware. It works with firmware developed by manufacturers using the ESP RainMaker SDK. A product Profile determines how the device appears in Home Assistant.

For RainMaker products already in production or under development, ESP-Weaver adds Home Assistant integration while preserving the existing firmware architecture.

## Key Capabilities and Ecosystem Expansion

### Add existing and new products

For shipped RainMaker products, whether a firmware update is needed depends on whether local control is already enabled.

- Local control enabled: Devices can be added directly through ESP-Weaver.
- Local control not enabled: Update the firmware to enable local control. For products that support OTA updates, this can be done through an OTA firmware update.

For products under development, enable local control before finalizing the firmware and prepare a matching Profile. The product can then integrate with Home Assistant when it ships.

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

For details on mapping Profiles to firmware parameters, see [ESP-Weaver: Product Profile and Firmware Mapping](/to-be-added).

### Local Communication Without Cloud Dependency

ESP-Weaver communicates directly with devices over the local network and polls device status every 60 seconds.

Local control continues to work when the internet connection is unavailable, as long as the local network is running.

If a device goes offline, the integration tries to reconnect. When the device comes back online, its entity states are restored automatically.

### Secure Connections

ESP-Weaver supports encrypted local connections between Home Assistant and devices where available, based on the security level selected for local control in ESP RainMaker.

During setup, ESP-Weaver uses the Proof of Possession (PoP) generated by the device to establish the local connection.

### Enable AI Client Access Through MCP

Home Assistant's built-in Model Context Protocol Server (MCP Server) integration can expose the standard entities created by ESP-Weaver to MCP clients.

AI clients that support MCP can use natural-language requests to control devices and query their status. For example: "Dim the bedroom lights" or "What's the current temperature in the living room?"

## Getting started

Getting started requires device configuration and Home Assistant setup.

- On the device side: RainMaker products need local control enabled and must be provisioned with Wi-Fi credentials through the ESP RainMaker Home App. To try ESP-Weaver without development tools, visit Espressif's ESP RainMaker [Evaluation Hub](https://evaluation.rainmaker.espressif.com) and use a web browser to flash the [led_light example](https://evaluation.rainmaker.espressif.com/en/specs?id=RainMaker_led_light) firmware to a supported ESP32-series development board.

- On the Home Assistant side: After installing ESP-Weaver, open the setup wizard and select the manufacturer, product, and device. The device entities then appear in Home Assistant and can be added to dashboards and automations.

For detailed instructions, see [ESP-Weaver User Guide: Integrating RainMaker Devices with Home Assistant](/to-be-added).

Manufacturers who want their products to appear in the ESP-Weaver product list need to create and submit a Profile. See [ESP-Weaver: Product Profile and Firmware Mapping](/to-be-added).

## Related Resources

- [ESP-Weaver GitHub Repository](https://github.com/espressif/esp_weaver)
- [ESP-Weaver README](https://github.com/espressif/esp_weaver/blob/master/README.md)
- [Product Profile Repository](https://github.com/espressif/esp-weaver-profiles)
- [ESP RainMaker Evaluation Hub](https://evaluation.rainmaker.espressif.com)
- [Report Issues](https://github.com/espressif/esp_weaver/issues)