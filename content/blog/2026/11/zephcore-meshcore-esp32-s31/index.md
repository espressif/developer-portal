---
title: "One chip, many networks: MeshCore on the ESP32-S31 with ZephCore"
date: 2026-11-30
tags: ["Zephyr", "ESP32-S31", "LoRa", "mesh"]
showAuthor: false
showTableOfContents: true
authors:
  - "marek-matej"
summary: "The ESP32-S31 can run a LoRa mesh node next to Wi-Fi, Ethernet, Bluetooth LE and IEEE 802.15.4 on a single SoC. This article shows how ZephCore, a Zephyr port of MeshCore, fits on the chip, sketches two off-grid applications, and explains how to build a repeater for the ESP32-S31-Function-CoreBoard-1."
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

Zephyr support for the ESP32-S31 has been merged into the upstream `main` branch, including the ESP32-S31-Function-CoreBoard-1 board. Bluetooth LE, Wi-Fi and IEEE 802.15.4 support followed shortly after. For the current support status of individual features, see the [ESP32-S31 status page](/hardware/esp32s31/).


## One SoC, several networks

ZephCore runs on the HP core as an ordinary Zephyr application. The SX1262 is on a general-purpose SPI controller, and the LoRa driver handles radio interrupts on its own work queue. That keeps packet timing independent of whatever else the application is doing. The other networks and workloads run next to it in the same image:

```mermaid
flowchart LR
    subgraph SoC["ESP32-S31 (one Zephyr image)"]
        direction TB
        ZC["ZephCore<br/>MeshCore stack"]
        APP["Application<br/>camera, web UI, gateway logic"]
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
- **Heavy workloads**: image capture and compression, an HTTP server, TLS and an Ethernet gateway run in their own threads. The second HP core and PSRAM give them room without stealing time from the mesh.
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

Alerts are short, rate-limited and addressed to a known contact, so MeshCore routes them along a learned path instead of flooding the whole mesh. A busy trap adds little load to the network it shares with other users.

Full images are too large for LoRa. When someone comes by, the device brings up a Wi-Fi access point on demand, and the images can be downloaded from a phone or laptop. LoRa carries the alert and Wi-Fi carries the data, both from the same chip.

### Industrial gateway where Wi-Fi cannot reach

In mines, tunnels, caves and large concrete structures, Wi-Fi does not travel far, and running cable to every sensor is expensive. LoRa at sub-GHz frequencies goes much further along a drift or a shaft. A chain of MeshCore repeaters, running as a private mesh on its own radio preset, can carry alarms, worker check-ins and periodic sensor readings from deep inside to the portal. Nodes collect readings from nearby sensors over Bluetooth LE or IEEE 802.15.4 and send a short summary, not every sample, to keep the airtime low.

At the portal, an ESP32-S31 gateway connects the mesh to the plant network over Ethernet. It also serves a small management web page that shows neighbor tables, airtime use and radio settings, with no serial cable or companion app needed. One chip per node keeps hardware cost, certification work and maintenance down.


## Try it: a ZephCore repeater on the ESP32-S31-Function-CoreBoard-1

{{< alert >}}
ESP32-S31 support was merged into the ZephCore `dev` branch in [PR #118](https://github.com/liquidraver/ZephCore/pull/118) and is not yet part of a release. The repeater described below has been tested on the ESP32-S31-Function-CoreBoard-1 with a Wio-SX1262 module: it boots, receives and transmits, and a companion node can log in to it over the mesh. Wi-Fi OTA is included in the build but has not been tested on this board yet, and other hardware combinations have not been tested.
{{< /alert >}}

### Wire the SX1262

This example uses the Seeed Studio Wio-SX1262 module, the same LoRa module that ZephCore already supports on the XIAO ESP32-S3. Connect it to free pins on the J2 header of the ESP32-S31-Function-CoreBoard-1. These pins have no other load on the board:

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
| 3V3   | –      | 35 |
| GND   | –      | 37 |

Attach the antenna before powering the board.

{{< figure
    src="img/esp32s31-coreboard-wio-sx1262.webp"
    alt="ESP32-S31-Function-CoreBoard-1 with a Seeed Studio Wio-SX1262 LoRa module wired to the J2 header"
    caption="ESP32-S31-Function-CoreBoard-1 with the Wio-SX1262 on the J2 header"
    >}}

The board overlay matches the Wio-SX1262 radio:

- The TCXO is powered from DIO3 at 1.8 V.
- The RF switch is split: the MCU drives RXEN for receive, and DIO2 enables the transmit path.
- RX boosted gain is on.

If you use a different SX1262 module, change the `lora` node in `zephcore/boards/esp32/esp32s31_function_coreboard/board.overlay`.

### Build and flash

Follow the [Zephyr Getting Started Guide](https://docs.zephyrproject.org/latest/develop/getting_started/index.html) to install the Zephyr SDK and west. Then get the sources:

```sh
git clone -b dev https://github.com/liquidraver/ZephCore.git
cd ZephCore
west init -l zephcore
west update
west blobs fetch hal_espressif
```

Build the repeater:

```sh
west build -p -b esp32s31_function_coreboard/esp32s31/hpcore --sysbuild -d build-s31 zephcore \
  -- -DEXTRA_CONF_FILE=boards/common/repeater.conf
```

- `--sysbuild` builds MCUboot (at 0x2000) together with the application.
- The repeater image takes about 884 KB of the 16 MB flash.

Connect the board through its USB-UART Type-C port and flash both MCUboot and the application:

```sh
west flash -d build-s31 --esp-device /dev/ttyUSB0
```

If the board doesn't enter download mode by itself, hold **BOOT**, tap **RESET**, release **BOOT**, and flash again.

### First boot

Open a serial terminal on the same port at 115200 baud. The boot log ends with the ZephCore banner:

```
I (soc_init): MCUboot 2nd stage bootloader
I: Jumping to the first image slot
I (esp_psram): Found 16MB PSRAM device
*** Booting Zephyr OS build v4.5.0-7787-g1b0463223f6d ***

=== ZephCore Repeater ===
```

The release build prints only this banner and no prompt, but the CLI answers on the same port. Use CR or CRLF line endings:

```
ver
  -> 1.19.0-zephcore (Build: 2026 Dec 13)
get radio
  -> > 869.618,62.5,7,5
```

For a first setup, run these commands:

- `password <new-password>`: change the default admin password first. Passwords can be at most 15 characters.
- `set name <name>`: give the repeater a name that other nodes will see.
- `stats-radio`: check the radio counters. A noise floor around -100 to -120 dBm means the SX1262 is listening.
- `advert`: announce the repeater so that other nodes and the MeshCore app can find it.

From there, the repeater behaves like any other MeshCore repeater. A companion node can find it and log in to it over the mesh.


## Conclusion

The ESP32-S31 can do the job of two chips in a LoRa product. It runs ZephCore as a MeshCore node and has enough performance, memory and radios left over for a camera, a web interface, an Ethernet uplink and local sensor networks. Camera traps without cellular coverage and gateways for underground sites can all be built on one SoC and one firmware image.

To learn more:

- [ZephCore](https://github.com/liquidraver/ZephCore): MeshCore on Zephyr RTOS
- [MeshCore](https://meshcore.co.uk/): protocol and client applications
- [ESP32-S31 status](/hardware/esp32s31/): feature support across Espressif and third-party projects
