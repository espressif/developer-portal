---
title: "Shipping an ESP32 product on Zephyr: the production checklist"
date: 2026-12-22
summary: "This article walks through the steps that turn an ESP32 prototype running Zephyr into a product that can be shipped, updated and maintained for years. Each step is mapped to Zephyr and MCUboot options, and the article ends with configuration recipes for common product types and a checklist for your project plan."
authors:
  - "sylvio-alves"
tags:
  - Zephyr
  - practitioner
  - how-to
  - Secure Boot
  - Flash Encryption
  - OTA
---

Getting an ESP32 running Zephyr onto Wi-Fi takes an afternoon. Turning that board into a product that can be sold, updated and trusted for years takes months, and most of that time goes into the steps in this article.

The work also has a deadline. The EU [Cyber Resilience Act](#cyber-resilience-act) (CRA), which sets security requirements for products with digital elements sold in the EU, applies in full from December 11, 2027, and its reporting obligations have applied since September 11, 2026.

Each section below covers one production step and the Zephyr and MCUboot options that implement it. The article ends with configuration recipes for common product types and a checklist to copy into your project plan. If you are short on time, start with the [production checklist](#production-checklist) and come back to each section as you work through it.

The article assumes that you can already build and flash a Zephyr application for your SoC with sysbuild. If you are new to MCUboot on Espressif SoCs, read [MCUboot - Getting Started Guide for ESP32](/blog/2026/01/mcuboot-getting-started/) first.

> [!NOTE]
> At the time of writing, the options in this article match the Zephyr main branch as of December 2026. Links to the Zephyr documentation point to release 4.5.0, the latest release when this article was written, so options added after that release appear only in the documentation of the main branch. Feature availability differs between SoCs, so check the [Zephyr support status](/software/zephyr-support-status/) page for your SoC and confirm option names against the Zephyr release you ship.


## Flash layout

The partition layout is the one decision you can't change after shipping. The bootloader and the partition map usually stay fixed for the life of the product, because an OTA update can't safely rewrite them.

Define every partition in devicetree from the first prototype:

- **MCUboot** for the bootloader
- **Two image slots** for the application and its update
- **Storage** for settings and credentials
- **Coredump** for crash data
- **System partition** for virtual eFuses during development, see [Flash encryption](#flash-encryption)

The default Espressif partition tables already provide all of them, so most products start from those and only resize the slots.

Two image slots halve the space left for the application. Choose the flash size with that in mind, and leave margin for features added after launch. A first release that uses 70 to 80 percent of a slot still has room to grow.

Track the footprint on every build with `west build -t rom_report` and `west build -t ram_report`. On the ESP32-S3 and ESP32-P4, move large buffers to PSRAM as described in [Enabling External PSRAM for Zephyr Applications on ESP32 SoCs](/blog/2024/12/zephyr-how-to-use-psram/), and keep internal RAM for stacks, DMA and radio work.


## Secure boot

The device must refuse firmware that you didn't sign. With [sysbuild](https://docs.zephyrproject.org/4.5.0/build/sysbuild/index.html), Zephyr builds MCUboot next to your application, and MCUboot checks the signature of the application image on every boot. For an introduction to MCUboot on Espressif SoCs, see [MCUboot - Getting Started Guide for ESP32](/blog/2026/01/mcuboot-getting-started/).

- Choose the signature algorithm with `SB_CONFIG_BOOT_SIGNATURE_TYPE_RSA`, `SB_CONFIG_BOOT_SIGNATURE_TYPE_ECDSA_P256` or `SB_CONFIG_BOOT_SIGNATURE_TYPE_ED25519`.
- Point `SB_CONFIG_BOOT_SIGNATURE_KEY_FILE` to your own keys. The keys in the MCUboot tree are public demo keys, and a product signed with them has no protection.
- MCUboot embeds the public half of every key listed in `SB_CONFIG_BOOT_SIGNATURE_KEY_FILE` and accepts only images signed with one of them. The first entry must be a private key, because the build also signs the application with it, and every later entry is a public key used only for verification.
- Generate the production key once, on a machine with restricted access or in a hardware security module (HSM). Keep it out of the source repository and out of CI logs. List its public key after a development key, so that MCUboot accepts release images that you sign outside the build as shown in [Signing release images](#signing-release-images). Devices in the field then also accept images signed with the development key, so protect that key as carefully as the production key.
- Turn on downgrade prevention. Otherwise an attacker can install an older signed image with a known flaw. With `CONFIG_MCUBOOT_DOWNGRADE_PREVENTION_SECURITY_COUNTER`, MCUboot compares a security counter stored in each signed image.

```cfg {title="sysbuild.conf"}
SB_CONFIG_BOOTLOADER_MCUBOOT=y
SB_CONFIG_MCUBOOT_MODE_SWAP_USING_OFFSET=y
SB_CONFIG_BOOT_SIGNATURE_TYPE_RSA=y
SB_CONFIG_BOOT_SIGNATURE_KEY_FILE="/path/to/keys/dev-rsa-2048.pem,/path/to/keys/product-rsa-2048.pub.pem"
```

Use absolute paths in the key list. MCUboot and the application are built in different folders, so a relative path doesn't point to the same file for both.

Downgrade prevention is an MCUboot option, so it goes in `sysbuild/mcuboot.conf` in the application folder:

```cfg {title="sysbuild/mcuboot.conf"}
CONFIG_MCUBOOT_DOWNGRADE_PREVENTION=y
CONFIG_MCUBOOT_DOWNGRADE_PREVENTION_SECURITY_COUNTER=y
```

The application then declares the policy and sets the counter when the image is signed:

```cfg {title="prj.conf"}
CONFIG_MCUBOOT_BOOTLOADER_NO_DOWNGRADE=y
CONFIG_MCUBOOT_EXTRA_IMGTOOL_ARGS="--security-counter 1"
```

Raise the counter only for releases that fix a security issue. Devices refuse images with a lower counter, so a raised counter can't be lowered again. Sign the very first factory image with a counter as well, because MCUboot skips the check when the running image has none.

### Signing release images

Create the key pair once with `imgtool`, which ships with MCUboot:

```sh
imgtool keygen -k product-rsa-2048.pem -t rsa-2048
imgtool getpub -k product-rsa-2048.pem -e pem -o product-rsa-2048.pub.pem
```

When the private key lives in an HSM, it can't be passed to the build. `imgtool sign` supports signing in three steps:

1. Run `imgtool sign --vector-to-sign digest` without `-k` on the release binary to write out the 32-byte digest that must be signed.
2. Sign the digest in the HSM. For RSA keys, MCUboot expects RSA-PSS with SHA-256 and a salt length of 32 bytes. For ECDSA P-256 keys, it expects ECDSA with SHA-256. Save the signature base64 encoded, which is the format `--fix-sig` reads.
3. Run `imgtool sign` again with `--fix-sig` pointing to the signature and `--fix-sig-pubkey` pointing to the public key.

Pass the same header size, slot size, alignment, version and security counter that the build passes to `imgtool`. For the full option list, see the [imgtool documentation](https://docs.mcuboot.com/imgtool.html).

Espressif SoCs also support hardware secure boot, where the ROM verifies the bootloader against a key digest stored in eFuse. This step isn't part of the Zephyr sysbuild flow yet. In the meantime, release-mode flash encryption makes it much harder to replace MCUboot, because a bootloader written without the flash encryption key doesn't decrypt to working code.


## Flash encryption

Without flash encryption, anyone with a serial adapter can read the whole flash, including firmware, Wi-Fi passwords and device keys. Espressif SoCs encrypt flash in hardware with a key stored in eFuse. Software can't read the key, and the cache decrypts code and data on the fly.

Zephyr pull request [#114959](https://github.com/zephyrproject-rtos/zephyr/pull/114959) ("soc: espressif: enable Espressif hw flash encryption via sysbuild") brings flash encryption into the sysbuild flow. On the first boot, MCUboot validates the image, encrypts the flash in place and burns the eFuses.

> [!IMPORTANT]
> At the time of writing, this pull request is still under review. Check the option names below against the merged version. The pull request also adds a `flash_encryption` sample under `samples/boards/espressif/` and a flash encryption chapter to the Espressif board documentation.

- `SB_CONFIG_SOC_FAMILY_ESPRESSIF_FLASH_ENCRYPTION` enables flash encryption in both MCUboot and the application.
- Development mode (`SB_CONFIG_SOC_FAMILY_ESPRESSIF_FLASH_ENCRYPTION_DEVELOPMENT`) still accepts re-flashing over UART. Release mode (`SB_CONFIG_SOC_FAMILY_ESPRESSIF_FLASH_ENCRYPTION_RELEASE`) closes that path permanently. Ship only release mode.
- The default key is AES-128. On the ESP32-S2, ESP32-S3, ESP32-P4 and ESP32-S31, `CONFIG_SOC_FAMILY_ESPRESSIF_FLASH_ENCRYPTION_AES256=y` in `sysbuild/mcuboot.conf` selects a 512-bit XTS-AES-256 key instead.
- Set the flash `write-block-size` to `32` in devicetree, for both the application and MCUboot. The MCUboot swap modes are supported, and overwrite-only mode is not.
- The first encrypted boot also disables JTAG permanently. For debugging, `CONFIG_SOC_FAMILY_ESPRESSIF_SECURE_BOOT_ALLOW_JTAG=y` in `sysbuild/mcuboot.conf` keeps it open, in development mode only.

Keep two sysbuild files and select one per build with `-DSB_CONF_FILE`. Each file holds the settings from [Secure boot](#secure-boot) plus the flash encryption lines. The production file adds:

```cfg {title="sysbuild-release.conf"}
SB_CONFIG_SOC_FAMILY_ESPRESSIF_FLASH_ENCRYPTION=y
SB_CONFIG_SOC_FAMILY_ESPRESSIF_FLASH_ENCRYPTION_RELEASE=y
```

The development file uses virtual eFuses:

```cfg {title="sysbuild-dev.conf"}
SB_CONFIG_SOC_FAMILY_ESPRESSIF_FLASH_ENCRYPTION=y
SB_CONFIG_SOC_FAMILY_ESPRESSIF_FLASH_ENCRYPTION_DEVELOPMENT=y
SB_CONFIG_SOC_FAMILY_ESPRESSIF_EFUSE_VIRTUAL=y
```

The write block size goes in `app.overlay`:

```dts {title="app.overlay"}
&flash0 {
	write-block-size = <32>;
};
```

MCUboot needs the same setting in `sysbuild/mcuboot.overlay`. That file replaces the overlay that MCUboot ships with, so it must also keep MCUboot in the boot partition. Without the `chosen` node, MCUboot is linked for the application slot and doesn't boot.

```dts {title="sysbuild/mcuboot.overlay"}
/ {
	chosen {
		zephyr,code-partition = &boot_partition;
	};
};

&flash0 {
	write-block-size = <32>;
};
```

With `SB_CONFIG_SOC_FAMILY_ESPRESSIF_EFUSE_VIRTUAL`, every eFuse write goes to RAM, and the state is kept in the system partition in flash. You can run the full first-boot sequence, reboot and update as often as you need without burning anything.

> [!WARNING]
> Flash encryption and the related eFuse settings can't be undone.

Virtual eFuses give no real protection, so confirm that `SB_CONFIG_SOC_FAMILY_ESPRESSIF_EFUSE_VIRTUAL` is off in the built configuration before every factory build. Try the release flow on a few spare units before running it on the production line.

The first boot encrypts the whole flash in place. Keep the power stable during that boot in the factory, and record the eFuse state of each production batch.


## OTA updates

An update must never leave a device that doesn't boot. MCUboot provides this with two slots and a test-then-confirm cycle, where the new image runs once on trial and becomes permanent only when the application confirms it. The diagram shows who does what in each step.

```mermaid
flowchart TD
    subgraph running ["Running firmware"]
        A[Download the image over TLS] --> B[Write it to the second slot]
        B --> C[Check the SHA-256 of the written image]
        C --> D[Request a test boot and reboot]
    end
    subgraph boot ["MCUboot"]
        E{Signature and security counter valid?}
        E -- No --> F[Reject the update and boot the current image]
        E -- Yes --> G[Swap the slots and boot the new image]
        K[Swap the previous image back]
    end
    subgraph trial ["New firmware on trial"]
        H{Health check passes?}
        H -- Yes --> I[Confirm the image and report the new version]
        H -- "No, crash or watchdog reset" --> J[Reboot without confirming]
    end
    D --> E
    G --> H
    J --> K
```

The trial lasts until the next reset. Any reset before the confirmation, whether the application calls `sys_reboot()`, crashes or is stopped by a watchdog, makes MCUboot restore the previous image. This only protects you if a stuck image always ends in a reset, which is why the [watchdogs](#watchdogs-and-recovery) belong in the same design. A swap mode such as `SB_CONFIG_MCUBOOT_MODE_SWAP_USING_OFFSET` or `SB_CONFIG_MCUBOOT_MODE_SWAP_USING_MOVE` keeps the old image in flash for that rollback.

### Confirm the new image

Decide what a healthy image means before you confirm it. A good rule is to confirm only after the device has run its self-test and reached your cloud service once, since an image that can't reach the server can't receive the next fix either. If the check fails, reboot right away instead of waiting for the watchdog, where `self_test_passed()` is your own check:

```c
#include <zephyr/dfu/mcuboot.h>
#include <zephyr/sys/reboot.h>

void confirm_image_if_healthy(void)
{
	if (boot_is_img_confirmed()) {
		return;
	}

	if (self_test_passed()) {
		boot_write_img_confirmed();
	} else {
		sys_reboot(SYS_REBOOT_WARM);
	}
}
```

The application needs these options for that API. They are also part of the [common base recipe](#common-base).

```cfg {title="prj.conf"}
CONFIG_FLASH=y
CONFIG_FLASH_MAP=y
CONFIG_STREAM_FLASH=y
CONFIG_IMG_MANAGER=y
CONFIG_MCUBOOT_IMG_MANAGER=y
CONFIG_REBOOT=y
```

Give every release a version. Zephyr passes the version from the `VERSION` file in the application folder to `imgtool` through `CONFIG_MCUBOOT_IMGTOOL_SIGN_VERSION`, and the application reads the same version through `<zephyr/app_version.h>`. Report it after every confirmation so your backend knows which devices finished the update.

### Pull updates over HTTPS

In a pull model, the device asks your server for a manifest with the version, the size and the SHA-256 of the signed image, and then downloads the image over TLS. Your own client writes it with the `flash_img` API, checks it and requests the test boot:

```c
#include <zephyr/dfu/flash_img.h>
#include <zephyr/dfu/mcuboot.h>
#include <zephyr/sys/reboot.h>

static struct flash_img_context ota_ctx;

int ota_begin(void)
{
	return flash_img_init(&ota_ctx);
}

int ota_write(const uint8_t *data, size_t len, bool last)
{
	return flash_img_buffered_write(&ota_ctx, data, len, last);
}

int ota_finish(const uint8_t *sha256, size_t image_size)
{
	const struct flash_img_check fic = {
		.match = sha256,
		.clen = image_size,
	};
	int err;

	err = flash_img_check(&ota_ctx, &fic, flash_img_get_upload_slot());
	if (err != 0) {
		return err;
	}

	err = boot_request_upgrade(BOOT_UPGRADE_TEST);
	if (err != 0) {
		return err;
	}

	sys_reboot(SYS_REBOOT_WARM);
}
```

The client needs two more options on top of the common base:

```cfg {title="prj.conf"}
CONFIG_IMG_ERASE_PROGRESSIVELY=y
CONFIG_IMG_ENABLE_IMAGE_CHECK=y
```

- `flash_img` doesn't erase the slot by itself. `CONFIG_IMG_ERASE_PROGRESSIVELY` makes it erase each sector just before writing it, so the download starts at once instead of after a full slot erase.
- `CONFIG_IMG_ENABLE_IMAGE_CHECK` provides `flash_img_check()`, which compares the written image with the SHA-256 from the manifest. This catches a truncated or corrupted download before the reboot, while MCUboot still checks the signature on its own.
- Without the `boot_request_upgrade()` call, MCUboot never swaps the slots and the new image never runs.
- `flash_img_bytes_written()` returns how much of the image is already in flash. Store it from time to time, and resume an interrupted download with an HTTP range request instead of starting over.

### Push updates with MCUmgr

In a push model, a phone app, a gateway or a factory tool sends the image. [MCUmgr](https://docs.zephyrproject.org/4.5.0/services/device_mgmt/mcumgr.html) with `CONFIG_MCUMGR_GRP_IMG` receives the image over Bluetooth LE, UDP or serial, erases and writes the slot, and marks the image for a test boot when the host asks for it. The host then resets the device with the OS management group, and the application confirms the image as described above. Protect the transport in both models, with authenticated pairing for Bluetooth LE and DTLS for UDP, and let MCUboot reject anything that isn't signed.

### Roll out to a fleet

Even a tested release can fail on hardware revisions or networks you didn't test. Roll it out in waves, for example to a small share of the fleet first, then to everyone once that group has confirmed the image. Watch the confirmation rate, the reset causes and the coredumps from [field diagnostics](#field-diagnostics) after each wave, and stop the rollout when they change.

### Test the failure cases

Test the hard cases on real hardware before every release that touches the update path:

1. Cut the power at random points during the download, and check that the device resumes or restarts the download.
2. Cut the power during the swap, and check that MCUboot finishes or reverts it on the next boot.
3. Install an image that fails its health check, and check that the device rolls back to the previous image.
4. Install an image signed with the wrong key and one with a lower security counter, and check that MCUboot rejects both.

## Identity, credentials and settings

Every device needs its own identity and its own secrets. A password shared across the whole fleet is the first thing a security review rejects. The CRA requires protection against unauthorized access, and the EN 18031 standards under the Radio Equipment Directive already rule out shared default passwords for Wi-Fi and Bluetooth products sold in the EU.

- `hwinfo_get_device_id()` returns a **unique ID** read from eFuse. Use it as the key for provisioning and in your cloud records.
- Provision **per-device credentials** such as certificates or keys in the factory or on first use. Never compile them into the shared firmware image.
- `CONFIG_WIFI_CREDENTIALS` stores **Wi-Fi credentials** through the settings subsystem. Pair it with a provisioning flow over Bluetooth LE or a local access point.
- Keep **settings** in the settings subsystem on [ZMS](https://docs.zephyrproject.org/4.5.0/services/storage/zms/zms.html) (`CONFIG_SETTINGS_ZMS`) or NVS, in the storage partition. With flash encryption on, the flash driver encrypts every write, so settings and credentials in this partition are encrypted too. The driver then erases and rewrites the whole 4 KB sector on every write, so keep settings writes rare, size the storage partition for that wear, and include power cuts during settings writes in your tests.
- Use the hardware entropy driver as the source of **randomness** for keys and nonces, never a seed based on time. On Espressif SoCs the RNG output is truly random only while Wi-Fi or Bluetooth is running, so generate device keys after the radio has started.
- Give users a **factory reset** that wipes all personal data and credentials. The CRA also requires this.


## Watchdogs and recovery

A device in the field has no one to press reset. It must notice when it hangs and recover by itself.

- Zephyr has **hardware watchdog** drivers for the timer group watchdog (`wdt_esp32`), the RTC watchdog (`rtc_wdt_esp32`) and the 32 kHz crystal watchdog (`xt_wdt_esp32`). The last one detects a failing external crystal.
- The [**task watchdog**](https://docs.zephyrproject.org/4.5.0/services/task_wdt/index.html) (`CONFIG_TASK_WDT`) gives each important thread its own channel. With `CONFIG_TASK_WDT_HW_FALLBACK`, a hardware watchdog still fires if the task watchdog itself stops.
- Define a **boot loop policy** that counts failed boots in a retained area. After a few failures in a row, start a safe mode that keeps the radio and OTA working, so you can send a fix.

The example below shows a worker thread with its own task watchdog channel and the hardware watchdog as fallback. Espressif development boards define the `watchdog0` alias for the timer group watchdog.

```c
#include <zephyr/kernel.h>
#include <zephyr/task_wdt/task_wdt.h>

void worker_thread(void *p1, void *p2, void *p3)
{
	const struct device *hw_wdt = DEVICE_DT_GET_OR_NULL(DT_ALIAS(watchdog0));
	int channel;

	if (task_wdt_init(hw_wdt) != 0) {
		return;
	}

	channel = task_wdt_add(5000U, NULL, NULL);
	if (channel < 0) {
		return;
	}

	while (true) {
		do_work();
		task_wdt_feed(channel);
	}
}
```

With a `NULL` callback, a channel that misses its 5-second deadline resets the system. In a product with several threads, call `task_wdt_init()` once at startup and give each thread its own channel.


## Field diagnostics

When a device fails in a customer's home, the data you collected beforehand is all you get. Build the reporting in before launch.

- Call `hwinfo_get_reset_cause()` at boot and report the **reset cause** with the next upload. A rise in watchdog or brownout resets is often the first sign of a field problem.
- Enable **coredumps** with `CONFIG_DEBUG_COREDUMP` and `CONFIG_DEBUG_COREDUMP_BACKEND_FLASH_PARTITION`. Zephyr supports [coredumps](https://docs.zephyrproject.org/4.5.0/services/debugging/coredump.html) on both Xtensa and RISC-V. The device stores the dump in the coredump partition and uploads it on the next boot. You then open it in GDB with `scripts/coredump/coredump_gdbserver.py` and the matching ELF file. For a walkthrough, see [Core Dump: A Powerful Tool for Debugging Programs in Zephyr with ESP32 Boards](/blog/2023/07/core-dump-a-powerful-tool-for-debugging-programs-in-zephyr-with-esp32-boards/).
- **Dictionary logging** keeps format strings out of the image. For the UART backend, enable it with `CONFIG_LOG_BACKEND_UART_OUTPUT_DICTIONARY=y`, and decode the output on the host with the dictionary database that the build generates. This saves flash and keeps internal messages private. Keep a small log buffer that you attach to crash reports.
- Give every upload a **build identity** by reporting the firmware version from `<zephyr/app_version.h>` and the build ID. Archive the ELF file of every release so you can decode its coredumps years later.

The default partition tables reserve a coredump partition of only 4 KB, which is too small for the default dump of all RAM. Select the minimal dump, which stores the faulting thread and its stack, then enlarge the partition in your devicetree and check the dump size with a test crash:

```cfg {title="prj.conf"}
CONFIG_DEBUG_COREDUMP=y
CONFIG_DEBUG_COREDUMP_BACKEND_FLASH_PARTITION=y
CONFIG_DEBUG_COREDUMP_MEMORY_DUMP_MIN=y
```

On RISC-V SoCs, `CONFIG_DEBUG_COREDUMP_MEMORY_DUMP_THREADS=y` stores all threads instead, which needs a larger partition.

On the next boot, check for a stored dump, copy it out in chunks and erase it once it is uploaded. Without the erase, the same dump is reported on every boot. Here, `upload_chunk()` stands for your own upload function.

```c
#include <zephyr/debug/coredump.h>

void upload_stored_coredump(void)
{
	uint8_t buf[256];
	struct coredump_cmd_copy_arg copy = {
		.offset = 0,
		.buffer = buf,
		.length = sizeof(buf),
	};
	int size;
	int ret;

	if (coredump_query(COREDUMP_QUERY_HAS_STORED_DUMP, NULL) != 1) {
		return;
	}

	size = coredump_query(COREDUMP_QUERY_GET_STORED_DUMP_SIZE, NULL);
	while (copy.offset < size) {
		ret = coredump_cmd(COREDUMP_CMD_COPY_STORED_DUMP, &copy);
		if (ret <= 0) {
			return;
		}
		upload_chunk(buf, (size_t)ret);
		copy.offset += ret;
	}

	coredump_cmd(COREDUMP_CMD_ERASE_STORED_DUMP, NULL);
}
```

To read the reset cause at boot, use the code below. Here, `report_reset()` stands for your own function that queues the value for the next upload.

```c
#include <zephyr/drivers/hwinfo.h>

void check_reset_cause(void)
{
	uint32_t cause;

	if (hwinfo_get_reset_cause(&cause) != 0) {
		return;
	}

	if ((cause & (RESET_WATCHDOG | RESET_BROWNOUT)) != 0U) {
		report_reset(cause);
	}
}
```

The Espressif hwinfo driver reports the cause of the last reset only, so there is no history to clear.


## Power

Battery life is a product feature, and you can only claim what you have measured.

- `CONFIG_PM` enables **light sleep**, which lets the SoC sleep automatically between events while the application keeps running.
- **Wi-Fi power save** in station mode trades some latency for a much lower average current. Measure it with your real access point and traffic pattern.
- For **deep sleep**, `sys_poweroff()` powers the SoC off until a configured GPIO or timer wakes it.
- Define pinctrl sleep states so that **pins in sleep** don't float and leak current.

To switch the station to maximum modem sleep and wake for every third beacon, use the code below. Call it once the station is connected, for example from the `NET_EVENT_WIFI_CONNECT_RESULT` handler, because the Espressif driver returns `-ENOTSUP` before the first connection. Without this call, the station already uses minimum modem sleep, which wakes for every DTIM beacon.

```c
#include <zephyr/net/net_if.h>
#include <zephyr/net/wifi_mgmt.h>

int wifi_power_save_on(void)
{
	struct net_if *iface = net_if_get_first_wifi();
	struct wifi_ps_params params = {
		.type = WIFI_PS_PARAM_STATE,
		.enabled = WIFI_PS_ENABLED,
		.listen_interval = 3U,
	};

	if (iface == NULL) {
		return -ENODEV;
	}

	return net_mgmt(NET_REQUEST_WIFI_PS, iface, &params, sizeof(params));
}
```

To sleep until the next report with a timer wakeup, as in the [deep sleep sample](https://github.com/zephyrproject-rtos/zephyr/tree/v4.5.0/samples/boards/espressif/deep_sleep), use the code below:

```c
#include <zephyr/sys/poweroff.h>
#include <esp_sleep.h>

void sleep_until_next_report(uint32_t seconds)
{
	esp_sleep_enable_timer_wakeup((uint64_t)seconds * 1000000U);
	sys_poweroff();
}
```

The device restarts from the bootloader on wakeup, so it has to reconnect to the access point every time. For short report intervals, light sleep with power save often costs less than a full reconnect. Measure both on your network.

Measure the final board with production firmware. On a development board, the USB-to-UART bridge and the LEDs hide what your design really draws.


## Debug and download interfaces

A development board is built to be opened. A product must be closed, and on Espressif SoCs most of the locks are eFuses that can never be undone.

- Flash encryption disables **JTAG** permanently on the first encrypted boot, unless a development option keeps it open.
- The ROM serial loader in **UART download mode** can read and write flash. In release mode, the bootloader switches it to Secure Download Mode by default on SoCs that support it, which accepts only a limited command set. To disable download mode for good, set `CONFIG_SOC_FAMILY_ESPRESSIF_SECURE_DISABLE_ROM_DL_MODE=y` in `sysbuild/mcuboot.conf`. The ESP32 has no Secure Download Mode, so release mode on the ESP32 leaves the full download mode enabled unless you set this option.
- Build a release configuration that turns off **debug features** such as the shell, verbose logs and test commands. Make sure no secret ever reaches a log line.

Treat every eFuse step as a one-way decision. Rehearse it with virtual eFuses first, then on a few spare units, and only then on the production line.


## Manufacturing

The production line turns one generic image into many unique, locked devices. A typical order is:

1. With your flashing station, write MCUboot and the signed application to their partitions as **plaintext images**, built with the release configuration.
2. Let the **first boot** finish. MCUboot validates the image, encrypts the flash in place and burns the flash encryption eFuses. Keep the power stable until the application starts.
3. **Provision** the device. The application receives or generates its identity and credentials over a factory channel and stores them in the storage partition. Since this happens after the first boot, the flash driver already encrypts them. Close the factory channel once provisioning is done.
4. **Record** the device. The application reports its firmware version, device ID and flash encryption state, and the station stores them with the serial number. This step reads only and writes nothing to the device.
5. Run an **end-of-line test** with a short functional check on every unit, and an OTA update with rollback on a sample of each batch.

Keep the release images, ELF files, SBOM and station records of each batch. Coredump analysis and the CRA technical documentation both rely on them.


## Cyber Resilience Act

The [CRA](https://eur-lex.europa.eu/legal-content/EN/TXT/HTML/?uri=OJ:L_202402847) turns most of this checklist into law for products sold in the EU. It entered into force on December 10, 2024. Reporting of actively exploited vulnerabilities has applied since September 11, 2026. Every product placed on the market from December 11, 2027 must comply in full.

Most connected products built on Espressif SoCs fall in the default category, which allows self-assessment. A product whose core function is security, such as a smart lock or an alarm, is in a higher class with stricter requirements. The essential requirements map onto the sections of this article as follows:

| CRA requirement (Annex I) | Where this article covers it |
| --- | --- |
| Secure default configuration | [Debug and download interfaces](#debug-and-download-interfaces) |
| Protection against unauthorized access, no shared default passwords | [Identity, credentials and settings](#identity-credentials-and-settings) |
| Confidentiality of stored data | [Flash encryption](#flash-encryption) |
| Integrity of software | [Secure boot](#secure-boot), [OTA updates](#ota-updates) |
| Security updates during the support period, at least five years in most cases | [OTA updates](#ota-updates), [What Zephyr provides](#what-zephyr-provides) |
| Secure removal of user data | [Identity, credentials and settings](#identity-credentials-and-settings) |
| Monitoring of security-relevant events | [Field diagnostics](#field-diagnostics) |
| Vulnerability handling and an SBOM | [What Zephyr provides](#what-zephyr-provides) |

An actively exploited vulnerability in your product starts a fixed clock, with reports going through the single reporting platform to ENISA and to the CSIRT designated as coordinator in your Member State:

| Step | Deadline |
| --- | --- |
| Early warning | 24 hours after you become aware |
| Vulnerability notification | 72 hours after you become aware |
| Final report | 14 days after a fix is available |

A severe incident that affects the security of your product follows the same 24-hour and 72-hour steps, with a final report within one month.

### What Zephyr provides

- `west spdx` generates an SPDX software bill of materials (**SBOM**) for each image. Enable `CONFIG_BUILD_OUTPUT_META=y`, build, and run `west spdx -d build/my_product` and `west spdx -d build/mcuboot`, as described in the [west commands documentation](https://docs.zephyrproject.org/4.5.0/develop/west/zephyr-cmds.html). Check that it also lists the modules you use, such as `hal_espressif`, MCUboot and Mbed TLS, and the Wi-Fi and Bluetooth libraries that ship as binaries.
- For **vulnerability alerts**, Zephyr has been a CVE Numbering Authority since 2017 and runs its own security incident response team. Sign up to the [Zephyr Vulnerability Alert Registry](https://www.zephyrproject.org/vulnerability-registry/) to hear about issues before they are public.
- Zephyr [**LTS releases**](https://docs.zephyrproject.org/4.5.0/project/release_process.html) are maintained for at least five years. The current LTS, Zephyr 3.7, predates most of the options in this article, so build on the latest stable release, plan your own update cadence, and move to the next LTS when it is released.
- The Zephyr documentation has a [**CRA guide**](https://docs.zephyrproject.org/4.5.0/security/standards/cyber-resilience-act.html) for manufacturers.

You remain the manufacturer. You assess each advisory against your SBOM and configuration, ship the fix within your support period, and file the reports. If you find a vulnerability in Zephyr itself, the CRA requires you to report it to the project.

> [!NOTE]
> This section is an engineering summary, not legal advice. Check your product category and obligations with counsel.


## Project layout and build commands

The files from the previous sections live together in one application folder:

```text
my_product/
    CMakeLists.txt
    VERSION                  release version, see OTA updates
    prj.conf                 common base plus one product recipe
    release.conf             production-only overrides
    app.overlay              write-block-size for flash encryption
    sysbuild-dev.conf        signing and flash encryption, development
    sysbuild-release.conf    signing and flash encryption, release
    keys/                    development key and production public key
    sysbuild/
        mcuboot.conf         downgrade prevention, download mode
        mcuboot.overlay      boot partition and write-block-size for MCUboot
    src/
        main.c
```

Each `sysbuild-*.conf` file holds the lines from [Secure boot](#secure-boot) and the matching lines from [Flash encryption](#flash-encryption). With `-DSB_CONF_FILE`, sysbuild reads that file instead of `sysbuild.conf`.

A development build uses the development key and virtual eFuses:

```sh
west build -b esp32c6_devkitc/esp32c6/hpcore my_product --sysbuild -- \
    -DSB_CONF_FILE=sysbuild-dev.conf
```

A production build adds release flash encryption and `release.conf`:

```sh
west build -p -b esp32c6_devkitc/esp32c6/hpcore my_product --sysbuild -- \
    -DSB_CONF_FILE=sysbuild-release.conf \
    -Dmy_product_EXTRA_CONF_FILE=release.conf
```

Replace the board with your own. The `-p` option starts from a clean build folder, so no development setting carries over into a release image.


## Recipes by product type

Start every product from the common base, add the sysbuild settings from [Secure boot](#secure-boot) and [Flash encryption](#flash-encryption), then add one product recipe.

### Common base

The base enables OTA image management, watchdogs, diagnostics and settings storage:

```cfg {title="prj.conf"}
CONFIG_FLASH=y
CONFIG_FLASH_MAP=y
CONFIG_STREAM_FLASH=y
CONFIG_IMG_MANAGER=y
CONFIG_MCUBOOT_IMG_MANAGER=y
CONFIG_MCUBOOT_BOOTLOADER_NO_DOWNGRADE=y
CONFIG_REBOOT=y
CONFIG_BUILD_OUTPUT_META=y

CONFIG_WATCHDOG=y
CONFIG_TASK_WDT=y
CONFIG_TASK_WDT_HW_FALLBACK=y

CONFIG_HWINFO=y
CONFIG_DEBUG_COREDUMP=y
CONFIG_DEBUG_COREDUMP_BACKEND_FLASH_PARTITION=y
CONFIG_DEBUG_COREDUMP_MEMORY_DUMP_MIN=y

CONFIG_SETTINGS=y
CONFIG_ZMS=y
CONFIG_SETTINGS_ZMS=y
CONFIG_ENTROPY_GENERATOR=y
```

- The first group provides the image confirmation API and the reboot call from [OTA updates](#ota-updates), and records the build metadata that `west spdx` needs.
- The second group enables the watchdog drivers and the task watchdog with hardware fallback.
- The third group enables reset cause reporting and coredumps to flash.
- The last group stores settings in ZMS and enables the hardware entropy driver.

A separate `release.conf` removes debug features from production builds:

```cfg {title="release.conf"}
CONFIG_SHELL=n
CONFIG_BOOT_BANNER=n
```

Add it with `-Dmy_product_EXTRA_CONF_FILE=release.conf`, where `my_product` is the folder name of your application. If your product enables `CONFIG_LOG`, also add `CONFIG_LOG_DEFAULT_LEVEL=2` here, which keeps errors and warnings. Without `CONFIG_LOG` the option has no effect.

### Wi-Fi only, mains-powered

Typical products are smart plugs, gateways and appliances.

```cfg {title="prj.conf"}
CONFIG_NETWORKING=y
CONFIG_WIFI=y
CONFIG_NET_L2_WIFI_MGMT=y
CONFIG_NET_IPV4=y
CONFIG_NET_DHCPV4=y
CONFIG_NET_TCP=y
CONFIG_NET_SOCKETS=y
CONFIG_NET_CONNECTION_MANAGER=y

CONFIG_WIFI_CREDENTIALS=y
CONFIG_WIFI_CREDENTIALS_CONNECT_STORED=y

CONFIG_MBEDTLS=y
CONFIG_MBEDTLS_SSL_PROTO_TLS1_2=y
CONFIG_MBEDTLS_ENABLE_HEAP=y
CONFIG_MBEDTLS_HEAP_SIZE=48000
CONFIG_MBEDTLS_CIPHERSUITE_TLS_ECDHE_RSA_WITH_AES_128_CBC_SHA256=y
CONFIG_MBEDTLS_PEM_PARSE_C=y
CONFIG_TLS_CREDENTIALS=y
CONFIG_NET_SOCKETS_SOCKOPT_TLS=y
CONFIG_HTTP_CLIENT=y
CONFIG_IMG_ERASE_PROGRESSIVELY=y
CONFIG_IMG_ENABLE_IMAGE_CHECK=y
```

- The first group brings up the IPv4 stack with DHCP and the Wi-Fi management interface.
- `CONFIG_WIFI_CREDENTIALS_CONNECT_STORED` adds the `NET_REQUEST_WIFI_CONNECT_STORED` request. Call `net_mgmt(NET_REQUEST_WIFI_CONNECT_STORED, iface, NULL, 0)` at boot to join the stored networks. Credentials use the settings backend by default, so they land in the storage partition from the common base.
- The last group provides TLS 1.2 sockets and an HTTP client for HTTPS downloads. `CONFIG_MBEDTLS=y` alone does not link, because TLS sockets need a protocol version and at least one key exchange. The heap size and the cipher suite depend on your server and its certificate chain, so match them to what the server offers.
- For OTA, the last two options support the HTTPS client from [Pull updates over HTTPS](#pull-updates-over-https). To push updates with MCUmgr over the network, start from `udp-dtls.conf` in the [smp_svr sample](https://github.com/zephyrproject-rtos/zephyr/tree/v4.5.0/samples/subsys/mgmt/mcumgr/smp_svr). Plain UDP has no authentication.
- Leave Bluetooth disabled. This keeps its RAM and its attack surface out of the product.

### Bluetooth LE only

Typical products are sensor tags, wearables and remote controls. The ESP32-H2 has no Wi-Fi and fits this recipe well.

```cfg {title="prj.conf"}
CONFIG_BT=y
CONFIG_BT_PERIPHERAL=y
CONFIG_BT_DEVICE_NAME="my-sensor"
CONFIG_BT_SMP=y
CONFIG_BT_SMP_SC_ONLY=y
CONFIG_BT_PRIVACY=y
CONFIG_BT_SETTINGS=y

CONFIG_NET_BUF=y
CONFIG_ZCBOR=y
CONFIG_MCUMGR=y
CONFIG_MCUMGR_TRANSPORT_BT=y
CONFIG_MCUMGR_GRP_IMG=y
CONFIG_MCUMGR_GRP_OS=y
```

- `CONFIG_BT_SMP_SC_ONLY` refuses legacy pairing. `CONFIG_BT_PRIVACY` rotates the device address so the device can't be tracked. `CONFIG_BT_SETTINGS` keeps bonds across reboots.
- The second group enables MCUmgr over Bluetooth LE with the image and OS management groups.
- With `CONFIG_BT_SMP` enabled, the MCUmgr service requires an authenticated link by default. Authenticated pairing needs a display to show a passkey or confirm a number, a keypad, or out-of-band data such as NFC. A device without any of these can use `CONFIG_MCUMGR_TRANSPORT_BT_PERM_RW_ENCRYPT=y` instead, which still requires an encrypted link.
- For faster uploads, copy the MTU and buffer sizes from `bt.conf` in the [smp_svr sample](https://github.com/zephyrproject-rtos/zephyr/tree/v4.5.0/samples/subsys/mgmt/mcumgr/smp_svr).

### Wi-Fi with Bluetooth LE provisioning

This is the most common consumer pattern. A phone app sends the Wi-Fi credentials over Bluetooth LE, and the device then works over Wi-Fi.

Combine the Wi-Fi recipe with the Bluetooth group of the Bluetooth LE recipe. Software coexistence (`CONFIG_ESP32_SW_COEXIST_ENABLE`) turns on automatically when both radios are enabled.

- Both stacks share one radio and the same RAM. Check `ram_report` early, especially on SoCs with less internal RAM such as the ESP32-C2 and ESP32-C3.
- Require an encrypted link for the provisioning characteristic. Credentials must never cross the air in the clear.
- Stop advertising with `bt_le_adv_stop()` once provisioning is complete. This saves power and closes an entry point.

### Battery-powered

Typical products are door sensors, meters and trackers.

```cfg {title="prj.conf"}
CONFIG_PM=y
CONFIG_PM_DEVICE=y
CONFIG_POWEROFF=y
CONFIG_ESP32_MAC_BB_PD=y
```

- `CONFIG_PM` and `CONFIG_PM_DEVICE` enable automatic light sleep and device power management. `CONFIG_POWEROFF` provides `sys_poweroff()` for deep sleep.
- `CONFIG_ESP32_MAC_BB_PD` powers down the radio MAC and baseband in light sleep. It saves current at the cost of about 2 KB of RAM with Bluetooth only, 4 KB with Wi-Fi only or 5.3 KB with both. It needs `CONFIG_PM` and the tickless kernel, and it is available on the ESP32-C2, ESP32-C3, ESP32-C5, ESP32-C6, ESP32-C61 and ESP32-S3.
- Add the Wi-Fi power save call from [Power](#power), or the timer wakeup with `sys_poweroff()` for long report intervals.
- Turn off the console UART and most logging in the release build. An active UART alone can dominate the sleep current.

Audio products have requirements of their own and are not covered here.


## Production checklist

Copy this table into your project plan. Items marked as one-way burn eFuses, so rehearse them with virtual eFuses first.

| Item | Zephyr and MCUboot pieces | One-way | Section |
| --- | --- | --- | --- |
| Final partition layout with two slots | Devicetree partitions, `rom_report`, `ram_report` | No | [Flash layout](#flash-layout) |
| Signed images with your own key | `SB_CONFIG_BOOT_SIGNATURE_KEY_FILE` for development | No | [Secure boot](#secure-boot) |
| Release signing outside the build | `imgtool sign` with `--vector-to-sign` and `--fix-sig` | No | [Signing release images](#signing-release-images) |
| Downgrade prevention | `CONFIG_MCUBOOT_DOWNGRADE_PREVENTION_SECURITY_COUNTER` in `sysbuild/mcuboot.conf` | No | [Secure boot](#secure-boot) |
| Flash encryption in release mode | `SB_CONFIG_SOC_FAMILY_ESPRESSIF_FLASH_ENCRYPTION_RELEASE` | Yes | [Flash encryption](#flash-encryption) |
| OTA with self-test and rollback | MCUboot swap mode, `boot_write_img_confirmed()`, MCUmgr or `flash_img` | No | [OTA updates](#ota-updates) |
| Power-loss test during update | Test plan | No | [OTA updates](#ota-updates) |
| Version for every release | `VERSION` file, `CONFIG_MCUBOOT_IMGTOOL_SIGN_VERSION` | No | [OTA updates](#ota-updates) |
| Unique ID and per-device credentials | `hwinfo_get_device_id()`, factory provisioning | No | [Identity, credentials and settings](#identity-credentials-and-settings) |
| Encrypted settings storage | Settings on ZMS or NVS | No | [Identity, credentials and settings](#identity-credentials-and-settings) |
| Factory reset | Application code | No | [Identity, credentials and settings](#identity-credentials-and-settings) |
| Hardware and task watchdogs | `wdt_esp32`, `CONFIG_TASK_WDT_HW_FALLBACK` | No | [Watchdogs and recovery](#watchdogs-and-recovery) |
| Reset cause and coredumps | `hwinfo_get_reset_cause()`, `CONFIG_DEBUG_COREDUMP` | No | [Field diagnostics](#field-diagnostics) |
| Archived ELF for every release | Release process | No | [Field diagnostics](#field-diagnostics) |
| Current measured on the final board | `CONFIG_PM`, Wi-Fi power save, `sys_poweroff()` | No | [Power](#power) |
| JTAG and download mode locked | Release mode, `CONFIG_SOC_FAMILY_ESPRESSIF_SECURE_DISABLE_ROM_DL_MODE` | Yes | [Debug and download interfaces](#debug-and-download-interfaces) |
| Factory flow and records per batch | Flashing station, provisioning channel, end-of-line test | Yes | [Manufacturing](#manufacturing) |
| Release build without shell or debug logs | `release.conf` | No | [Debug and download interfaces](#debug-and-download-interfaces) |
| SBOM for every release | `west spdx` | No | [What Zephyr provides](#what-zephyr-provides) |
| Vulnerability alerts and an update plan | Zephyr Vulnerability Alert Registry, LTS release | No | [What Zephyr provides](#what-zephyr-provides) |


## Conclusion

Secure boot, flash encryption and OTA updates shape the partition layout and the factory process, so they belong in the first prototype, even with virtual eFuses and test keys. The remaining items in the checklist fit around them, and starting early leaves time to complete each one before the CRA applies in full.
