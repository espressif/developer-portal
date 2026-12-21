---
title: "Running Native Linux on the ESP32-S3 Without an MMU"
date: "2027-01-05"
summary: "Waiti Linux runs Linux 7.2 natively on the Xtensa cores of the ESP32-S3, a chip without an MMU, next to ESP-IDF on the other core. This article explains how the chip is shared, how the kernel and every program run in place from flash, how fork() works without virtual memory, and two bugs in the boundary between Linux and ESP-IDF that are worth knowing about if you build anything similar."
authors:
  - "paulneja"
tags:
  - Linux
  - ESP32-S3
  - ESP-IDF
  - community contribution
showTableOfContents: true
---

```text
~ $ uname -a
Linux waiti 7.2.4-forkbank #1 Sat Sep 5 00:00:00 UTC 2026 xtensa GNU/Linux
~ $ free
              total        used        free      shared  buff/cache   available
Mem:           7848        3900        3144           0         804        2680
~ $ head -5 /proc/cpuinfo
CPU count	: 1
CPU list	: 0
vendor_id	: Tensilica
model		: Xtensa LX7.0.12
core ID		: LX7_ESP32_S3_MP
```

That shell is running on an ESP32-S3. Not in an emulator, and not on a Linux board wired to it. The kernel is Linux 7.2.4 built for the chip's own Xtensa LX7 cores, and the same board answers SSH, installs packages and keeps its clock from NTP.

Espressif recently showed [Linux on the ESP32-S31](/blog/2026/12/linux-on-esp32-s31/), a new RISC-V part with a memory management unit. This article is about the other end of the range: the ESP32-S3, which has no MMU and is already on millions of boards, including the DevKitC-1 and the Seeed XIAO ESP32S3. Everything here is open source as [Waiti Linux](https://waitilinux.org), and version 1.0 is out today.

{{< github repo="paulneja/Linux-on-esp32-S3" >}}

## What the chip gives you

| | ESP32-S3 (N16R8 module) |
|---|---|
| CPU | 2 × Xtensa LX7 at 240 MHz |
| MMU | none for processes. The cache MMU maps flash and PSRAM in 64 KiB pages |
| Internal SRAM | 512 KB |
| PSRAM | 8 MB, octal |
| Flash | 16 MB, quad |
| Radio | Wi-Fi 4 and Bluetooth LE 5, through Espressif's binary firmware |

Two things on that list decide everything else. There is no MMU, so there are no per-process address spaces, no `mmap()` of anonymous memory at an arbitrary address and no copy on write. And the radio is only supported through Espressif's own firmware, which runs under ESP-IDF and FreeRTOS. Linux cannot drive it by itself.

## One chip, two operating systems

The answer to the radio problem is to split the chip. Core 0 boots ESP-IDF as usual and runs a small application that owns Wi-Fi and Bluetooth. Once it is up, it starts Linux on core 1. The two talk over shared memory: Ethernet frames for the Wi-Fi interface, a byte pipe for Bluetooth LE, and commands for the flash.

This split is not my idea. It comes from [Max Filippov](https://github.com/jcmvbkbc)'s Linux port for the ESP32-S3 and his esp-hosted variant for a shared chip, and Waiti Linux is built on top of that work. On the Linux side the Wi-Fi shows up as a normal netdev, `espsta0`, so `wpa_supplicant`, `udhcpc`, `ip` and everything above them work unchanged.

The flash is the delicate part. Only core 0 can program it, because ESP-IDF owns the SPI flash driver and the cache configuration. So when Linux writes a file, the MTD driver sends the write or erase to core 0 through the same shared memory and waits. Reads are different: Linux reads the flash straight through the cache mapping at `0x42000000`, which is fast and which is where one of the bugs below came from.

## Running in place from flash

With 8 MB of PSRAM and no MMU, the main goal is to keep code out of RAM. Waiti Linux runs almost everything in place from flash, mapped through the cache:

* **The kernel** is an `xipImage`. Its text never gets copied to RAM.
* **The root filesystem** is cramfs with execute-in-place, so BusyBox, the C library and the programs in it run from flash.
* **Packages** are cramfs images of their own in a flash pool, mounted at boot. Installing Bash or git costs flash, not RAM, for its code.

The flash of the 16 MB boards looks like this:

| Partition | Offset | Size | What it holds |
|---|---|---|---|
| factory | `0x010000` | 768 KiB | the ESP-IDF firmware of core 0 |
| etc | `0x0d0000` | 448 KiB | `/etc`, jffs2 |
| linux | `0x140000` | 3328 KiB | the kernel, run in place |
| recovery | `0x480000` | 1 MiB | a small system that writes updates |
| rootfs | `0x580000` | 3328 KiB | the root filesystem, cramfs run in place |
| pkg | `0x8c0000` | 4 MiB | the package pool, shared with `/home` |
| home | `0xcc0000` | 3328 KiB | `/home`, jffs2 |

Data, heap and stacks still live in PSRAM. Right after boot, the N16R8 has 4060 kB of `MemAvailable` left for programs. The session at the top of this article, logged in over SSH with Bash and several packages running, still has 2680 kB available.

Programs are FDPIC ELF binaries linked against uClibc-ng. FDPIC lets code run from wherever it sits in flash while each process gets its own copy of the data segment, and it lets several processes share one copy of a library's code, which matters a lot when there is no MMU to share pages for you.

## fork() without virtual memory

The classic answer for Linux without an MMU is "use `vfork()`", and BusyBox does. But Bash, Make and most real scripts call `fork()`, and they expect the child to see the parent's memory at the same addresses, as a copy.

Without an MMU there is only one set of addresses. So parent and child take turns. Each process that has forked keeps a private set of pages for the regions it shares an address with, and on every context switch between them the kernel swaps those contents in and out. In the first version this was a copy. It worked, and on 0.8 the slowest switch took 21.9 ms with interrupts off.

The ESP32-S3 does have one piece of address translation: the cache MMU that maps flash and PSRAM into the address space in 64 KiB pages. For a region that is aligned to 64 KiB, swapping two processes means rewriting two cache MMU entries instead of copying 128 KiB, roughly 47 times faster. Small mappings are still copied. With that change the slowest switch went down to 5 to 10 ms. Under load, three busy Bash children went from 29.3 ms per switch copying every page to 5.6 ms through the cache MMU.

What this cannot give you is copy on write. The ESP32-S3 Technical Reference Manual describes what happens on a write the cache MMU does not permit: the write is dropped and an asynchronous interrupt is raised. There is no precise fault to resume after copying the page, so the child gets its copy up front. It also cannot give you isolation between processes. Unix permissions are what protects the system, so treat the board like a single user device and run programs you trust.

## Two bugs at the boundary

Most of the time on this project went into finding out why things failed only sometimes. Two of those are about the line between Linux and ESP-IDF, and they apply to anyone who runs a second system on core 1.

### The flash cache nobody invalidated

On 0.8, about one cold boot in ten ended in a kernel fault, anywhere: in the slab allocator, in the device tree, in `kmalloc`. One trace showed the kernel loading a literal from its own text and getting a value that had never been at that address. Under XIP the kernel text is read through the flash cache, so the cache was returning stale data.

The ESP32-S3 has one flash cache shared by both cores. Linux writes jffs2 through core 0 and then reads the same pages back through the cache. After a write, ESP-IDF invalidates the cache only for pages it knows it mapped, and it did not know the partitions Linux maps by itself. So nothing invalidated the cache after a Linux write. jffs2 read the old contents back, and a stale line in the same cache set as a kernel literal made the kernel read its own code wrong. In the ESP-IDF version the firmware uses there was a second issue on top: the helper that looks up the mapped address computed it into a local variable and never returned it, so the invalidation was skipped even for pages it did know.

The fix was four lines in the firmware. After every write or erase that Linux asks for, core 0 calls the ROM function `Cache_Invalidate_Addr()` on the written range, at `0x42000000` plus the flash offset, since Linux maps the whole flash there. The ROM call takes a virtual address and does not check who mapped it. With that change the same image went from faults in 10 of 17 boots to none, and every release since has passed 20 cold boots in a row with `dmesg` and the kernel taint flags read back clean.

If you run anything on core 1 that reads flash through the cache while core 0 writes it, invalidate the range yourself after the write.

### Losing serial input during a flash erase

While core 0 erases or writes the flash, the cache is off, and with it both the flash and the PSRAM. Linux runs from that same flash, so core 1 spins in internal RAM with interrupts disabled until core 0 is done. The UART receive FIFO holds 127 bytes, about 11 ms at 115200 baud. A 64 KiB erase takes up to about 210 ms. A command pasted into the serial console during an erase lost its middle.

The wait loop now drains the UART into a 1 KB buffer that lives in internal SRAM, in the page the firmware lends Linux for its exception vectors, which stays accessible while the cache is off. When the flash operation ends, the bytes go to the console in order. A normal paste now arrives whole. Input with no pause for more than about 100 ms of an erase can still overflow it, so long pastes are best sent in pieces.

## What runs on it

With the system above in place, the rest is ordinary Linux user space:

* Bash, dash, BusyBox, nano, Make, git, sqlite and htop.
* SSH through dropbear, with `scp`, and a user of your own with `sudo`.
* MicroPython with a `machine` module for the board's pins, I2C and SPI.
* A package manager with 90 signed packages, installed to flash and run in place.
* Displays, sensors and buttons added on any pin at run time with `hw add`, through device tree overlays, with no rebuild.
* Wi-Fi setup from a phone over Bluetooth LE, and system updates over Wi-Fi with a recovery partition behind them.
* `emu`, a user mode emulator that runs Linux programs built for RISC-V, ARM, x86, MIPS and WebAssembly.

{{< figure
    src="img/st7789-display.webp"
    alt="A 1.3 inch ST7789 display showing the text Linux 7.2 on the ESP32-S3"
    caption="An ST7789 display added at run time with hw add, drawn on through /dev/fb0."
    >}}

On the N16R8 a cold boot reaches the login in 12.6 seconds. Each release is flashed to real boards and checked before it ships: 36 tests on the board, 20 cold boots, and the full image built twice on two machines and compared byte for byte.

## Limits

It is worth being clear about what this is not.

* **RAM is tight.** fork() copies private memory up front, so several Bash sessions or long pipelines can run out of the 8 MB.
* **One core for Linux.** The other core belongs to the radio, and the fork backend refuses multithreaded processes.
* **No memory protection between processes.** A buggy program can corrupt another one, or the kernel.
* **The root filesystem is read only.** That is what lets it run in place. Changes go through the build or a package.
* **It is not a replacement for ESP-IDF.** A product that needs real-time response or deep sleep should run ESP-IDF. Linux here is for the cases where processes, a shell, SSH and existing software matter more.

## Try it

You need an ESP32-S3 board with 8 MB of PSRAM. The images cover the DevKitC-1 style N16R8, the same board with a microSD module, 8 MB boards such as the N8R8, and the XIAO ESP32S3 and XIAO ESP32S3 Sense. Download the image for your board from the [releases page](https://github.com/paulneja/Linux-on-esp32-S3/releases) and write it whole at offset 0:

```sh
esptool.py --chip esp32s3 -p PORT write_flash 0x0 IMAGE.bin
```

Then open the serial console at 115200 baud and log in as `root` with the password `changeme123`. The first login asks for a new password, offers to create a user of your own with `sudo`, and offers packages and SSH. To join a Wi-Fi network:

```sh
sudo wifi
```

The [install guide](https://waitilinux.org/en/docs/install) has the details for each board, and the source of the kernel is at [paulneja/linux-esp32s3](https://github.com/paulneja/linux-esp32s3).

## Credits

None of this would exist without Max Filippov's work on Linux for Xtensa and on the ESP32-S3 port, and without ESP-IDF, which still runs core 0 and the radio. Thanks also to everyone who tested the images on their own boards and opened issues. Many of the fixes in 1.0 started there.
