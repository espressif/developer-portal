---
title: "One chip, many networks: MeshCore on the ESP32-S31 with ZephCore"
date: 2026-11-30
tags: ["Zephyr", "ESP32-S31", "LoRa", "mesh"]
showAuthor: false
showTableOfContents: true
authors:
  - "marek-matej"
summary: "The ESP32-S31 can run a LoRa mesh node next to Wi-Fi, Ethernet, Bluetooth LE and IEEE 802.15.4 on a single SoC. This article shows how ZephCore, a Zephyr port of MeshCore, fits on the chip, sketches three off-grid applications, and explains how to build a repeater for the ESP32-S31-Function-CoreBoard-1."
---

## Two chips, two firmwares

Many off-grid devices end up with two MCUs on the board. One handles the LoRa radio and the mesh protocol. The other does everything else: the camera, the Wi-Fi access point, the web page, the Ethernet uplink. The two talk over UART or SPI, each has its own firmware and its own update path, and every new feature has to be split across an inter-chip protocol.

The ESP32-S31 makes it possible to drop the second MCU. It is fast enough and has enough memory and radios to run a LoRa mesh node and several IP and local networks in one Zephyr image. All it needs on the outside is a LoRa transceiver such as the Semtech SX1262 on an SPI bus.

This article shows how this works with [ZephCore](https://github.com/liquidraver/ZephCore), a Zephyr-based firmware for the [MeshCore](https://meshcore.co.uk/) LoRa mesh protocol, and what kinds of products it opens up.


## The building blocks

**MeshCore** is a lightweight LoRa mesh protocol. Nodes take one of a few roles: *repeaters* forward packets and extend the mesh, *companions* pair with a phone and send messages, and *room servers* store messages for a group. Packets are signed and encrypted end to end, and repeaters learn paths so that direct messages do not have to flood the whole network.

**ZephCore** implements MeshCore on top of Zephyr RTOS. Because it uses the Zephyr device model, devicetree and MCUboot, the same code base already runs on nRF52, nRF54L, STM32WL, EFR32 and several ESP32 boards. Adding a board is mostly a matter of writing a devicetree overlay that describes how the LoRa radio is wired.

**ESP32-S31** is a dual-core RISC-V SoC. For this use case, the relevant parts are:

- Two high-performance (HP) cores
- Wi-Fi 6, Bluetooth LE and IEEE 802.15.4 radios
- An Ethernet MAC
- An LCD/camera interface and USB OTG
- Octal PSRAM, which can also be used for code execution
- A low-power (LP) RISC-V core with its own LP peripherals

Zephyr support for the ESP32-S31 has been merged into the upstream `main` branch, including the ESP32-S31-Function-CoreBoard-1 board. For the current support status of individual features, see the [ESP32-S31 status page](/hardware/esp32s31/).


## One SoC, several networks

ZephCore runs on the HP core as an ordinary Zephyr application. The SX1262 is on a general-purpose SPI controller, and the LoRa driver handles radio interrupts on its own work queue. That keeps packet timing independent of whatever else the application is doing. The other networks and workloads run next to it in the same image:

```mermaid
flowchart LR
    subgraph SoC["ESP32-S31 (one Zephyr image)"]
        direction TB
        ZC["ZephCore<br/>MeshCore stack"]
        APP["Application<br/>camera, web UI, bridge logic"]
        NET["Zephyr networking<br/>IP stack"]
        WIFI["Wi-Fi 6"]
        ETH["Ethernet MAC"]
        BLE["Bluetooth LE"]
        TH["IEEE 802.15.4"]
        CAM["LCD/CAM"]
        APP <--> ZC
        APP <--> NET
        NET <--> WIFI
        NET <--> ETH
        APP <--> BLE
        APP <--> TH
        CAM --> APP
    end
    SX["SX1262<br/>LoRa transceiver"] <-->|SPI| ZC
    ZC <-.->|LoRa mesh| MESH(("MeshCore<br/>network"))
    WIFI <-.-> LAN(("LAN / internet"))
    ETH <-.-> LAN
    BLE <-.-> SENS(("Local sensors"))
    TH <-.-> SENS
```

How the work is divided:

- **LoRa mesh**: ZephCore runs the radio, forwards packets, and handles adverts and encryption. The work per packet is small, but its timing matters, so it runs at a fixed priority.
- **Heavy workloads**: image capture and compression, an HTTP server, TLS and a network bridge run in their own threads. The second HP core and PSRAM give them room without stealing time from the mesh.
- **Local networks**: Bluetooth LE and IEEE 802.15.4 connect nearby sensors or let a phone configure the device, without going through the LoRa mesh.

Because it is one image, the mesh and the rest of the application can share data directly. One OTA update (through MCUboot) covers the whole device.

{{< alert icon="circle-info" >}}
**What about the LP core?**
The ESP32-S31 also has an always-on LP RISC-V core, running at about 17.5 MHz, with LP SPI, LP UART, LP GPIO and a mailbox to the HP cores. It seems like the natural place for a radio that has to listen all the time while the HP cores sleep. For a real MeshCore node, though, it is not realistic:

- ZephCore needs several hundred kilobytes of code. The LP core has about 30 KB of LP SRAM for code and data combined.
- Zephyr on the LP core runs single-threaded, without a system timer, while ZephCore relies on threads, work queues and timers.
- Only GPIO0–GPIO7 can be used as LP pins. An SX1262 needs most of them, and on the CoreBoard they are already used by the 32 kHz crystal and the Ethernet PHY.
- Signing, encryption and path management are too heavy for a 17.5 MHz core with no hardware acceleration.

The LP core can still handle small jobs such as sensor polling or wake-up logic. The mesh node itself belongs on the HP core, and power is saved with the HP sleep modes.
{{< /alert >}}


## Applications

### Camera trap with mesh notifications

A wildlife or security camera in the field usually has no cellular coverage, or a SIM card is too expensive to maintain. With the ESP32-S31, a motion trigger wakes the camera on the LCD/CAM interface. The image goes to PSRAM or an SD card, and ZephCore sends a short MeshCore message such as "motion at trap 4, 3 images stored" to a companion or room server several kilometers away.

Full images are too large for LoRa. When someone comes by, the device brings up a Wi-Fi access point on demand, and the images can be downloaded from a phone or laptop. LoRa carries the alert and Wi-Fi carries the data, both from the same chip.

### MeshCore repeater with network backhaul

MeshCore networks often form islands: valleys, separate towns, or a campus and a remote site. If there is a network connection at both ends, a repeater can bridge the islands over Wi-Fi or Ethernet. The S31 repeater forwards LoRa packets as usual and also tunnels selected traffic over IP to a repeater in another island.

The same device can serve a small management web page over Wi-Fi or Ethernet. It shows neighbor tables, airtime use and radio settings, and accepts configuration changes, with no serial cable or companion app needed.

### Industrial gateway where Wi-Fi cannot reach

In mines, tunnels, caves and large concrete structures, Wi-Fi does not travel far, and running cable to every sensor is expensive. LoRa at sub-GHz frequencies goes much further along a drift or a shaft. A chain of MeshCore repeaters can carry sensor readings, alarms or worker check-ins from deep inside to the portal.

At the portal, an ESP32-S31 gateway connects the mesh to the plant network over Ethernet. Underground, each node can collect data from nearby sensors over Bluetooth LE or IEEE 802.15.4 before sending it into the mesh. One chip per node keeps hardware cost, certification work and maintenance down.


## Try it: a ZephCore repeater on the ESP32-S31-Function-CoreBoard-1

{{< alert >}}
The ESP32-S31 target in ZephCore is at an early stage. Only the repeater role is available, and Wi-Fi and Bluetooth LE support for the ESP32-S31 in Zephyr is still in progress. The board files are on the `feature/esp32s31_support` branch of a ZephCore fork.
{{< /alert >}}

### Wire the SX1262

Connect an SX1262 module to free pins on the J2 header of the ESP32-S31-Function-CoreBoard-1. These pins have no other load on the board:

| SX1262 signal | ESP32-S31 GPIO | J2 header pin |
|---|---|---|
| SCLK  | GPIO20 | 26 |
| MOSI  | GPIO21 | 27 |
| MISO  | GPIO22 | 28 |
| NSS   | GPIO23 | 29 |
| BUSY  | GPIO24 | 30 |
| DIO1  | GPIO25 | 31 |
| RESET | GPIO38 | 22 |
| RXEN  | GPIO39 | 21 |

Also connect 3V3 and GND. The board overlay assumes a module with a TCXO powered from DIO3 at 1.8 V and DIO2 driving the TX switch, which is common for SX1262 modules. If your module is different, change the `lora` node in `zephcore/boards/esp32/esp32s31_function_coreboard/board.overlay`.

### Build and flash

Follow the [Zephyr Getting Started Guide](https://docs.zephyrproject.org/latest/develop/getting_started/index.html) to install the Zephyr SDK and west. Then get the sources:

```sh
git clone -b feature/esp32s31_support https://github.com/marekmatej/ZephCore.git
cd ZephCore
west init -l zephcore
west update
west blobs fetch hal_espressif
```

Build the repeater. The ESP32-S31 image boots through MCUboot, so the build needs `--sysbuild`:

```sh
west build -b esp32s31_function_coreboard/esp32s31/hpcore zephcore --pristine --sysbuild \
  -- -DEXTRA_CONF_FILE="boards/common/repeater.conf"
```

Connect the board over USB and flash both MCUboot and the application:

```sh
west flash
```

The repeater CLI is on UART0. From there you can set the node name, frequency and other radio settings, as on any other MeshCore repeater.


## Conclusion

The ESP32-S31 can do the job of two chips in a LoRa product. It runs ZephCore as a MeshCore node and has enough performance, memory and radios left over for a camera, a web interface, an IP backhaul and local sensor networks. Camera traps without cellular coverage, repeaters that bridge mesh islands and gateways for underground sites can all be built on one SoC and one firmware image.

To learn more:

- [ZephCore](https://github.com/liquidraver/ZephCore): MeshCore on Zephyr RTOS
- [MeshCore](https://meshcore.co.uk/): protocol and client applications
- [ESP32-S31 status](/hardware/esp32s31/): feature support across Espressif and third-party projects
