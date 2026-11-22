---
title: "Linux on a Microcontroller: The ESP32-S31"
date: 2026-12-10
showAuthor: false
authors:
  - mahavir-jain
  - shreyash-bubane
tags:
  - Linux
  - ESP32-S31
  - RISC-V
  - Python
  - Buildroot
  - Emulator
summary: The ESP32-S31 is a 32-bit RISC-V microcontroller with a memory management unit, enabling it to boot a Linux 6.18-based kernel and run standard POSIX software and CPython. This post explores what Linux unlocks on a microcontroller, shows how to build and run the image on a board or in the Espressif Emulator, and explains the 32-bit execute-in-place port, boot chain, and memory budget.
showTableOfContents: true
---

```text
~ # uname -a
Linux esp32s31 6.18.0 #1 SMP Wed Dec  9 14:47:16 IST 2026 riscv32 GNU/Linux
~ # python3
Python 3.12.15 (main, Dec  9 2026, 14:01:20) [GCC 14.1.1 20240710] on linux
>>> import os
>>> os.uname().sysname, os.uname().release, os.uname().machine
('Linux', '6.18.0', 'riscv32')
```

That prompt is running on an ESP32-S31, not on a Linux board next to it. The chip has two 32-bit RISC-V cores at 320 MHz, and the board used here has 16 MB of PSRAM and 16 MB of NOR flash. Variants with 32 MB of PSRAM exist as well. The Linux 6.18-based kernel reaches user space within two seconds of starting, then runs CPython from a read-only root filesystem in flash.

This post first shows how to build and run that image, with or without hardware, and then explains how it works. The software is early: the Linux, U-Boot, and OpenSBI ports live on development branches, and the images described here are previews rather than products. We think they are already interesting enough to show.

## Why Linux on a microcontroller?

For a long time "Linux" and "microcontroller" have been two different worlds. A microcontroller runs one firmware image, written against a real-time kernel or no kernel at all, in a few hundred kilobytes of SRAM. Linux wants a memory management unit, tens of megabytes of RAM, and a storage device to load programs from.

That distinction is beginning to change. Espressif microcontrollers now ship with two cores at a few hundred megahertz, tens of megabytes of external PSRAM, Ethernet, high-speed USB, and an SD card interface. That is already more than the first Linux machines had. What was missing was the one hardware feature Linux really needs: a memory management unit (MMU). **The ESP32-S31 has one.**

Why would you want Linux on such a chip, when ESP-IDF already runs on it? For most products ESP-IDF stays the right choice. It starts in milliseconds, it runs in hundreds of kilobytes, and it gives you direct control of every peripheral. Linux brings a different set of advantages and opens up new ways to build on a microcontroller:

- **POSIX compatibility and portability.** Processes, `fork()`, `mmap()`, files, pipes, sockets, signals, `/proc`, `/sys`, and shared libraries (`.so`) work the way they do on a desktop or server. Existing Linux applications, protocol daemons, and libraries in C, C++, Python, or shell scripts generally cross-compile and run without an RTOS port or `#ifdef` rewrites.
- **A decoupled application lifecycle.** On a traditional microcontroller, changing application logic means rebuilding and flashing a monolithic firmware image. On Linux, applications are ordinary files: you can fetch a new binary or script over the network, run it, update it, or restart a single service while the rest of the system stays up.
- **Existing software and ecosystems.** BusyBox, a shell, web servers, SSH, MQTT clients, CPython, and the thousands of user-space packages that Buildroot already knows how to build are available out of the box.
- **Process isolation and resilience.** The MMU gives every process its own virtual address space, separated from other processes and from the kernel. A stray pointer, memory leak, or crash in one program or third-party library does not corrupt the system or take down the device; the kernel reclaims its memory and `init` can restart the service.
- **A full network stack** with all of its standard interfaces and tooling, from `ip`, `wget`, and packet filtering to SSH, TLS libraries, and the drivers and protocols that come with the kernel.

Until now, running full MMU-backed Linux meant stepping up to an application processor. The ESP32-S31 brings it to the familiar microcontroller shape: a low-cost part with Wi-Fi, Bluetooth, and the usual MCU peripherals that can also boot a Linux 6.18-based kernel port. We see it as a new direction for the more powerful Espressif MCUs. That opens interesting possibilities across a product's life: teams can prototype and validate ideas rapidly in Python or POSIX user space on the target silicon, use Linux for factory bring-up and automated test rigs, or ship Linux in gateways, bridges, and diagnostic hubs while using ESP-IDF for real-time, low-power firmware on the same hardware platform.

## Meet the ESP32-S31

| Feature | ESP32-S31 |
|---|---|
| CPU | 2 × RISC-V `rv32imafc`, 320 MHz, plus a low-power core |
| MMU | Sv32: 32-bit virtual addresses, up to two-level page tables |
| Interrupts | CLIC (Core Local Interrupt Controller) with an interrupt matrix in front of it |
| On-chip SRAM | 512 KB high-performance SRAM |
| External memory | PSRAM on a dedicated bus, 16 MB on the boards used here, up to 32 MB |
| Storage | NOR flash, 16 MB on the boards used here, up to 32 MB |
| Networking | Gigabit Ethernet MAC (RGMII), Wi-Fi 6, Bluetooth LE 5.4, IEEE 802.15.4 |
| Other | USB OTG high-speed, USB Serial/JTAG, SDIO, CAN FD, I2C, SPI, UART, LCD and camera controller |

Two things on this list matter more than the clock speed. The first is the MMU. The second is that both the PSRAM and the flash are mapped into the CPU address space through a cache, so the CPU can execute code straight out of either one. **That is what lets a 3.6 MB kernel live in flash instead of RAM.**

## Hello, Python

The `hello-python` example is deliberately tiny. Its script lives in [esp-linux-examples](https://github.com/espressif/esp-linux-examples/tree/main/examples/get-started/hello-python), next to `hello-world` and `blink`. The image that runs it lives in [esp-buildroot-external](https://github.com/espressif/esp-buildroot-external/tree/buildroot/v2025.02-esp32s31/board/espressif/examples/hello-python). Its defconfig adds CPython to the standard ESP32-S31 board image, installs the script as `/usr/bin/hello-python`, and runs it at boot:

```python
import os
import sys

print(f"Hello, ESP Linux! This is Python {sys.version.split()[0]} on {os.uname().machine}")
```

### Build the image

The system image is built with Buildroot. One defconfig selects the kernel, OpenSBI, U-Boot, the board support package, and CPython. You need a Linux host with the [Buildroot prerequisites](https://buildroot.org/downloads/manual/manual.html#requirement) and an `esptool` release that supports the ESP32-S31, on `PATH` or named in `ESP_ESPTOOL`, because the build packs the final flash image with it. The cross toolchain and the source trees are downloaded by the build.

```bash
git clone https://github.com/espressif/esp-buildroot-external.git -b buildroot/v2025.02-esp32s31
git clone https://gitlab.com/buildroot.org/buildroot.git -b 2025.02.19
cd buildroot
make BR2_EXTERNAL=../esp-buildroot-external \
     espressif_esp32s31_function_core_board_nor_hello_python_defconfig
make
```

The result is one file, `output/images/s31_full_flash.bin`, that contains every boot stage, the kernel and the root filesystem. Flash it with esptool at offset 0:

```bash
esptool --chip esp32s31 -p /dev/ttyUSB0 -b 921600 write-flash 0x0 output/images/s31_full_flash.bin
```

### Run it

Open the serial console at 115200 baud and reset the board. The example runs at boot, right before the shell prompt:

```text
Starting ESP Linux example: hello-python
Hello, ESP Linux! This is Python 3.12.15 on riscv32
~ #
```

And yes, you get the interactive prompt:

```text
~ # python3
Python 3.12.15 (main, Dec  9 2026, 14:01:20) [GCC 14.1.1 20240710] on linux
>>> import json, os
>>> json.dumps({"chip": "ESP32-S31", "cores": os.cpu_count()})
'{"chip": "ESP32-S31", "cores": 2}'
```

A few measurements from the board, so you know what to expect:

| What | Result |
|---|---|
| The greeting script at boot, from `python3` start to the printed line | 3.2 s |
| `python3 -c "import json, re; print(json.dumps({'ok': True}))"` | 3.3 s |
| `sum(i*i for i in range(200000))` | 3.9 s |
| The same sum split across two processes with `os.fork()` | 1.44 × faster |

Python startup is dominated by imports, and imports are dominated by reading bytecode from flash. Pure computation is roughly what you would expect from a 320 MHz in-order core. The second core helps, though less than two times, partly because both cores share the PSRAM bus and its cache.

### Beyond the REPL: HTTP, MQTT, and CPU hotplug

The example stops at the greeting on purpose, but the same image runs ordinary Python programs. Things we ran on the board while writing this post, all with the standard library or a single package added through Buildroot:

- The standard `http.server` module, serving a status page to a laptop on the same network.
- An MQTT client built on `paho-mqtt`, publishing the board's load and free memory every five seconds to a broker on a laptop, and echoing commands sent back to it.
- CPU hotplug from Python: write `0` and `1` to `/sys/devices/system/cpu/cpu1/online` while timing a workload, and watch the second core go away and come back.

**None of that needed a line of C.** A Python process with a large import set, such as `http.server` or the MQTT client, takes 5 to 6 MB of RAM on this board (see [how CPython is trimmed to fit](#fitting-cpython-into-flash-and-ram) below). That is fine for one heavy Python process and tight for two, so if you write in Python, plan around one main process or smaller scripts. Native C and POSIX programs, by contrast, start in milliseconds and typically use only tens or hundreds of kilobytes of RAM, so the board can run many of them side by side.

## Try it without hardware: the Espressif Emulator

Everything above also runs in the [Espressif Emulator](https://github.com/espressif/esp-emulator). It emulates the ESP32-S31 including its mask ROM, the flash cache, the PSRAM and the Ethernet MAC, so **the same `s31_full_flash.bin` boots unchanged**:

```bash
esp-emu --chip esp32s31 --firmware output/images/s31_full_flash.bin \
        --psram-size 16M --net user
```

The emulated board gets an IP address from the emulator's built-in DHCP server and can reach the host at `192.168.4.1`. For scripted checks, `--inject-on` with `--inject`, and `--exit-on`, let you type commands at the shell prompt and stop the emulator when a marker appears. That is how the images in this post are tested before they go near hardware.

## CoreMark, fetched over Ethernet

Linux on this chip is not only about Python. Because the board has an Ethernet port, a filesystem in RAM (`/tmp`), and standard POSIX user space, you can compile a native binary on your host, serve it over HTTP, fetch it on the board, and run it as a new process—without rebuilding or reflashing the firmware.

Build CoreMark as a Buildroot package by adding `BR2_PACKAGE_COREMARK=y` to the configuration. Then serve the compiled binary from the host:

```bash
cd output/target/usr/bin
python3 -m http.server 8000
```

On the board, get a DHCP lease on `eth0` and fetch the binary:

```text
~ # udhcpc -i eth0
~ # wget http://192.168.1.10:8000/coremark -O /tmp/coremark
~ # chmod +x /tmp/coremark
~ # /tmp/coremark
2K performance run parameters for coremark.
CoreMark Size    : 666
Total ticks      : 13946
Total time (secs): 13.946000
Iterations/Sec   : 788.756633
Iterations       : 11000
Correct operation validated. See readme.txt for run and reporting rules.
CoreMark 1.0 : 788.756633 / GCC14.1.1 20240710 -O2 / Heap
```

That is 2.46 CoreMark/MHz on one core, with the benchmark running from the page cache in PSRAM and the kernel executing in place from flash. The second core remains free for other processes.

## What makes Linux possible: the Sv32 MMU

Every ESP32 so far has had some kind of memory protection, and the flash and PSRAM have always been reachable through a cache. What is new on the ESP32-S31 is a RISC-V MMU in the Sv32 format:

- **Per-process virtual memory.** The kernel keeps one two-level page table per process. Two processes can use the same virtual address and reach different physical memory, and a pointer bug in one process cannot touch another process or the kernel because their pages are not mapped.
- **4 MB megapages and 4 KB pages.** Sv32 supports 4 MB "megapages" at the root level and 4 KB pages at the second level. The kernel maps itself and the flash and PSRAM windows with a handful of 4 MB megapages, and hands out memory to user processes in 4 KB pages so it can be allocated and protected in small pieces.
- **CPU MMU vs. cache windows.** The chip also has flash and PSRAM mapping tables (often called the flash MMU and PSRAM MMU) that expose external flash at `0x40000000` and PSRAM at `0x50000000`. U-Boot SPL programs those windows once at boot, and the RISC-V Sv32 MMU sits in front of them to do the per-process virtual translation.

## What the 32-bit port needed

For user-space applications, standard Linux APIs behave the same here as on any other Linux board. Under the hood, though, most of the RISC-V Linux ecosystem targets 64-bit application processors, whereas the ESP32-S31 is a 32-bit execute-in-place microcontroller:

| A typical RISC-V Linux SoC | ESP32-S31 |
|---|---|
| 64-bit cores (`rv64gc`), Sv39 MMU | 32-bit cores (`rv32imafc`), Sv32 MMU |
| Hundreds of MB to GB of DDR | 16 MB PSRAM plus 512 KB SRAM |
| PLIC for external interrupts, CLINT for timers | CLIC for all interrupts, with an interrupt matrix in front of it (the CLINT is present but not used by Linux) |
| Kernel copied into RAM and decompressed | Kernel executes in place (XIP) from flash |
| Cache-coherent DMA, or `Zicbom` cache instructions | Non-coherent DMA, cache maintenance through SBI calls |
| Root filesystem on eMMC or SD | Compressed `cramfs` (read-only compressed filesystem) mapped from flash |

Bringing up the kernel, OpenSBI, and U-Boot required five main pieces of work. The commit history on the branches listed at the end has the full details:

- **32-bit execute-in-place (XIP) kernel.** The kernel's code and read-only data stay in the flash window at `0x40400000`; only writable data is copied to PSRAM at boot. Upstream RISC-V XIP had mainly been exercised on 64-bit, so the port fixed 32-bit address translation macros, `.bss` initialization boundaries for SMP, and `/proc/iomem` resource splits between flash and RAM.
- **CLIC interrupts and the system timer.** Instead of a traditional RISC-V PLIC/CLINT pair, the chip uses a Core Local Interrupt Controller (CLIC) behind a peripheral interrupt matrix, plus CPU-to-CPU doorbells for inter-processor interrupts. We added Linux irqchip drivers for the CLIC and the interrupt matrix, CLIC trap handling and supervisor interrupt handling in OpenSBI, and wired the always-on 16 MHz system timer as the kernel's clocksource and scheduler clock. CLIC mode also requires 64-byte-aligned trap entry points and carries extra state in the cause register, so the kernel's and OpenSBI's trap entry code account for both.
- **Cache maintenance and SMP via OpenSBI.** The external flash/PSRAM cache is not coherent with DMA masters like the Ethernet MAC, and the CPU lacks `Zicbom` cache instructions. Linux and U-Boot invoke small vendor SBI (Supervisor Binary Interface) calls that OpenSBI answers using the chip ROM's cache routines, while the Ethernet DMA descriptors live in uncached on-chip SRAM. OpenSBI also implements the hart state management (HSM) extension that powers the `/sys/devices/system/cpu/cpu1/online` CPU hotplug toggle shown earlier.
- **U-Boot SPL and multilib toolchain.** The Secondary Program Loader (SPL) is the only stage that touches the chip's PLLs, PSRAM controller, and flash cache window before loading OpenSBI and U-Boot from a FIT container. Everything builds with a single multilib `riscv64-esp-linux-musl` toolchain targeting 32-bit (`rv32imac`). The cores' floating-point unit is not used yet, so floating-point code runs in software for now.
- **SoC drivers and size-tuned config.** The kernel branch includes drivers for UART, clocks, reset, GPIO/pinctrl, I2C, SD/MMC, USB OTG, pulse counter, and Synopsys Ethernet (reading its MAC address from eFuse), built with `CONFIG_CC_OPTIMIZE_FOR_SIZE` and `CONFIG_SLUB_TINY`.

## The Linux boot chain

```mermaid
%%{init: {
  "theme": "base",
  "themeVariables": {
    "fontSize": "18px",
    "lineColor": "#94A3B8",
    "primaryTextColor": "#0F172A"
  },
  "flowchart": { "curve": "linear", "nodeSpacing": 14, "rankSpacing": 16, "padding": 8 }
}}%%
flowchart LR
    ROM["<b>1. Mask ROM</b><br/>On-chip ROM<br/>Loads SPL"] --> SPL["<b>2. U-Boot SPL</b><br/>On-chip SRAM<br/>Inits memory"] --> SBI["<b>3. OpenSBI</b><br/>SRAM · M-mode<br/>SBI services"] --> UB["<b>4. U-Boot</b><br/>PSRAM · S-mode<br/>Boots kernel"] --> K["<b>5. Linux 6.18</b><br/>Flash (XIP)<br/>Mounts rootfs"] --> FS["<b>6. Rootfs</b><br/>Flash (cramfs)<br/>BusyBox/Python"]

    classDef rom fill:#F1F5F9,stroke:#475569,stroke-width:2px,color:#0F172A
    classDef sram fill:#FEF3C7,stroke:#B45309,stroke-width:2px,color:#0F172A
    classDef psram fill:#DBEAFE,stroke:#1D4ED8,stroke-width:2px,color:#0F172A
    classDef flash fill:#DCFCE7,stroke:#15803D,stroke-width:2px,color:#0F172A

    class ROM rom
    class SPL,SBI sram
    class UB psram
    class K,FS flash
```

The mask ROM loads U-Boot SPL into on-chip SRAM. The SPL initializes PSRAM, maps the flash cache window, and loads OpenSBI into SRAM and U-Boot into PSRAM. U-Boot copies the device tree to the top of PSRAM and jumps directly into the XIP kernel in flash. Once Linux is up, U-Boot is gone, SRAM holds OpenSBI and the DMA descriptor pool, and PSRAM belongs entirely to the kernel.

This is what the console shows, trimmed to the key lines:

```text
ESP-ROM:esp32s31-20251218
load:0x2f040000,len:0x9444
entry 0x2f040000
U-Boot SPL 2024.07
flash-qio: QIO @ 80 MHz enabled
Trying to boot from NOR
OpenSBI: ESP32-S31 firmware active
U-Boot 2024.07
DRAM:  320 KiB (effective 16.3 MiB)
## Flattened Device Tree blob at 40200000
   Loading Device Tree to 50ffa000, end 50fff4cb ... OK
Starting kernel ...
[    0.000000] Linux version 6.18.0 (riscv64-esp-linux-musl-gcc 14.1.1 ...)
[    0.000000] Machine model: Espressif ESP32-S31-Function-CoreBoard-1
[    0.000000] SBI specification v2.0 detected
[    0.007903] esp32s31-systimer: 16000000 Hz clocksource+clockevent, irq 11
[    0.118771] smp: Brought up 1 node, 2 CPUs
[    0.122088] Memory: 13964K/16384K available (2784K kernel code, 144K rwdata,
               441K rodata, 144K init, 107K bss, 2012K reserved)
[    1.791986] Freeing unused kernel image (initmem) memory: 24K
Starting ESP Linux example: hello-python
Hello, ESP Linux! This is Python 3.12.15 on riscv32
~ #
```

The "DRAM" line is U-Boot's view: 320 KB of on-chip SRAM it can use, plus the 16 MB of PSRAM. Measured on the board with a stopwatch on the serial port, the timeline from reset is:

| From reset | Time |
|---|---|
| ROM, SPL, OpenSBI and U-Boot up to the kernel jump | 2.1 s, of which 2.0 s is U-Boot's "hit any key" countdown |
| Kernel start to `init` | 1.8 s |
| `init` and the Python greeting | 3.9 s, of which 3.2 s is Python starting and printing |
| Shell prompt | 8.5 s after reset |

The boot stages before the kernel are quick. The countdown is a development convenience and goes away with `CONFIG_BOOTDELAY=0`. The greeting measures application startup, not Linux startup. Without the countdown and greeting, the shell prompt is about three seconds after reset.

## Where the memory goes

A Linux system normally does not think about megabytes. Here every one of them is accounted for, in three different memories.

### Flash

The SPL maps flash offset 1 MB to the start of the `0x40000000` cache window:

| Flash offset | Slot | Content | Used |
|---|---|---|---|
| `0x002000` | up to 1 MB | SPL, read directly by the ROM | 37 KB |
| `0x100000` | 2 MB | FIT image: OpenSBI, U-Boot and its device tree | 253 KB |
| `0x300000` | 2 MB | Linux device tree | 9 KB |
| `0x500000` | 4 MB | Kernel, executes in place at `0x40400000` | 3.58 MB |
| `0x900000` | 7 MB | Root filesystem, compressed `cramfs`, mapped at `0x40800000` | 6.9 MB with Python |

This is the hello-python image's own layout. The standard board image keeps the default layout, with a 4 MB root filesystem slot at `0xC00000`. The Python image moves the slot up to `0x900000`, right behind the kernel, to get 7 MB.

The ROM loads from offset `0x2000`, and the XIP kernel must start on a 4 MB boundary of the cache window so it can map itself with 4 MB megapages. In this layout, that means a window offset of 4 MB and a flash offset of 5 MB, right after the FIT and device tree slots. That leaves 7 MB for the root filesystem on a 16 MB flash part. Packing the early boot slots tighter would create more room, and a 32 MB flash part doubles the space once one image supports both sizes (see [What is next](#what-is-next)).

### PSRAM

PSRAM is the only RAM Linux manages. It appears at `0x50000000` through its own cache window, and the kernel's `Memory:` line above tells the story:

| | Size | Where it comes from |
|---|---|---|
| PSRAM | 16384 KB | The device tree `memory` node |
| Kernel writable data, `init` code and `.bss` | 395 KB | Copied from flash to PSRAM at boot |
| Reserved at boot | 2012 KB | Per-CPU areas, the initial page tables, the device tree copy, and the kernel's own bookkeeping for 4096 pages |
| Available to Linux | 13964 KB | What the page allocator starts with |
| Free after boot | about 10 MB | After `init`, the shell and the page cache for the files touched so far |

Two numbers in that kernel line are not in PSRAM at all. The 2784 KB of kernel code and 441 KB of read-only data execute from flash. If the kernel were copied to RAM, as on a normal board, those 3.2 MB would come out of the 16 MB, a fifth of everything.

PSRAM is slower than on-chip SRAM and sits behind a cache, so the chip feels like a 320 MHz machine for code and data that fit the cache, and somewhat slower for code that streams through large buffers. The CoreMark result shown earlier gives a feel for it.

### On-chip SRAM

The 512 KB of SRAM at `0x2F000000` is where the SPL runs and where OpenSBI stays resident. Linux does not use it as general memory for a good reason: it is the only memory on the chip that is not behind the external-memory cache, which makes it well suited to DMA. The device tree reserves 256 KB of it as the default DMA pool for descriptors. The Ethernet and other DMA-capable drivers keep their descriptor rings there, out of reach of cache-coherency problems, while the data buffers themselves stay in PSRAM.

### Fitting CPython into flash and RAM

The chip can execute code from flash or from PSRAM, and we tested both for the kernel and the root filesystem. For the **kernel**, executing in place from flash is a clear win: it saves 3.2 MB of RAM. For the **root filesystem**, compressed `cramfs` beat XIP: Python imports hundreds of small files, and decompressing each file once into the PSRAM page cache proved several times faster—and much smaller in flash—than reading uncompressed files through flash cache misses.

Alongside compressed `cramfs`, two Buildroot choices made CPython fit into the 7 MB flash slot and 14 MB of available RAM:

1. **Byte-compiled modules only (`BR2_PACKAGE_PYTHON3_PYC_ONLY`).** Importing `.py` source files makes the interpreter compile them in RAM, and that transient heap was enough to trigger the out-of-memory killer. Shipping `.pyc` bytecode avoids on-device compilation.
2. **A trimmed standard library.** A post-build script strips modules a headless board does not need (`unittest`, `pydoc`, `pdb`, `ensurepip`, `asyncio`, `multiprocessing`, `ctypes`, and unused text codecs), shrinking the root filesystem from 11.1 MB to 6.9 MB—including BusyBox, the C library, and common modules like `json`, `re`, `socket`, `http`, and `threading`.

## What works today

Beyond the Python prompt and the CoreMark run shown above, the current platform has:

- **Boot chain and kernel.** SPL, OpenSBI, U-Boot, and a Linux 6.18 kernel executing in place from flash, with both cores online and CPU hotplug.
- **Networking.** Ethernet with the full kernel network stack, DHCP, and the usual tools.
- **Peripherals.** Working I2C, GPIO, and pin control drivers, with SD/MMC and USB OTG drivers in the tree, and device trees for two ESP32-S31 boards.
- **Userspace.** BusyBox, CPython 3.12, and the `esp-system-dashboard` example in [esp-linux-examples](https://github.com/espressif/esp-linux-examples), which serves a live system status page over HTTP.

## What is next

- **Wi-Fi and Bluetooth.** Bringing the radio to Linux through the standard wireless and Bluetooth interfaces, with wireless and gateway demos to go with it.
- **Security.** Pairing Linux user-space security with the chip's secure boot, flash and PSRAM encryption, and crypto acceleration. The chip can also isolate memory and peripherals by privilege level, which opens the door to a Trusted Execution Environment next to Linux for keys, attestation, and secure services.
- **More peripheral and application demos.** Expanding [esp-linux-examples](https://github.com/espressif/esp-linux-examples) to cover USB, SD/MMC, sensors, and display panels.
- **Writable storage.** A root filesystem that can be written, on NOR flash with JFFS2, on an SD card, on NAND flash, or over the network with NFS, in addition to the read-only `cramfs` used today. NOR flash cannot be read while it is being written, so these images run the kernel from PSRAM instead of from flash.
- **32 MB flash and PSRAM variants.** One image that runs on both the 16 MB and the 32 MB configurations.

## Where to find the code

| Component | Repository | Branch |
|---|---|---|
| Linux kernel | [espressif/linux](https://github.com/espressif/linux) | `integration/v6.18-esp32s31` |
| U-Boot | [espressif/u-boot](https://github.com/espressif/u-boot) | `integration/v2024.07-esp32s31` |
| OpenSBI | [espressif/opensbi](https://github.com/espressif/opensbi) | `integration/v1.6-esp32s31` |
| Buildroot | [espressif/buildroot](https://github.com/espressif/buildroot) | `integration/v2025.02` |
| Buildroot external tree and image defconfigs | [espressif/esp-buildroot-external](https://github.com/espressif/esp-buildroot-external) | `buildroot/v2025.02-esp32s31` |
| Board support and image tools | [espressif/esp-linux-bsp](https://github.com/espressif/esp-linux-bsp) | `integration/v1.0-esp32s31` |
| Examples | [espressif/esp-linux-examples](https://github.com/espressif/esp-linux-examples) | `main` |

<div style="font-size: 0.8em; color: #888;">
Note: the images in this post were built with upstream Buildroot 2025.02.19. The Espressif fork tracks the same series.
</div>

## Over to you

The ESP32-S31 is a powerful microcontroller with wired and wireless connectivity and many of the peripherals commonly found in other ESP32 chip families. The MMU and the ability to execute from flash and PSRAM are what let it also be a small Linux machine. The software is a preview, and it is already enough to build with.

Independent ports of Linux to this chip have been developed as well, such as [GrieferPig/esp32-s31-linux](https://github.com/GrieferPig/esp32-s31-linux) and [annoyedmilk/esp32-s31-linux](https://github.com/annoyedmilk/esp32-s31-linux). They are not affiliated with or reviewed by Espressif, and we are glad to see the interest. Thanks to everyone who has been experimenting.

If you build the image and get the Python prompt, we would like to hear what you run on it. Open an issue in [esp-linux-examples](https://github.com/espressif/esp-linux-examples/issues) to report what works, what does not, and what you would like to see next. The most interesting uses will come from the people who have one on their desk.

<div style="font-size: 0.8em; color: #888; margin-top: 2em;">
All trademarks and copyrights are property of their respective owners.
</div>
