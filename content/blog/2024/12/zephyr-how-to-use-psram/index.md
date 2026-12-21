---
title: "Enabling External PSRAM for Zephyr Applications on ESP32 SoCs"
date: 2024-12-30
lastmod: 2026-12-11
showAuthor: false
authors:
  - "marcio-ribeiro"
tags: ["Zephyr", "PSRAM"]
summary: "This article shows how to enable the external PSRAM available on many Espressif modules in Zephyr, and how to use it for dynamic allocation, static buffers, thread stacks, code execution and Wi-Fi buffers. It refers to Zephyr release v4.5."
---

> [!NOTE]
> The Kconfig options, devicetree properties, board names, build outputs and console logs shown here were all taken from Zephyr v4.5.0, and other Zephyr versions may differ.

Although ESP32 SoCs typically feature a few hundred kilobytes of internal SRAM, some embedded IoT applications need much more RAM than that. Applications with sophisticated graphical user interfaces, large data volumes or complex data processing are common examples. To meet these demands, Espressif provides modules and SoCs with external PSRAM.

In this article, you will learn how to configure Zephyr so that your application can take full advantage of the PSRAM available on ESP32 modules. We will explore several strategies for using this memory. PSRAM can back dynamic memory allocation, hold static buffers and thread stacks placed in the memory map, run code instead of flash, and hold the buffers of the Wi-Fi and network stacks.

## Getting Started

Before we start, let's first understand what PSRAM stands for and what it really is. The acronym PSRAM stands for pseudo-static random-access memory. It is a type of dynamic random-access memory (DRAM) that includes additional circuitry to refresh its memory cells automatically, whereas a plain DRAM relies on an external memory controller for that refresh. This additional circuitry keeps the cost of PSRAM close to that of DRAM while giving it the ease of use of static random-access memory (SRAM).

PSRAM is typically accessible through high-speed serial buses, and some ESP32 SoCs can communicate with PSRAM and map its contents into the CPU's virtual memory space through a memory management unit (MMU).

In a simplified way, the relationship among PSRAM, the MMU and the CPU works as follows.

- Data is automatically copied from PSRAM to the data cache when the CPU accesses a memory position that is not currently in the cache.
- When the CPU modifies data in the cache, the updated contents are written back to PSRAM.

As of Zephyr v4.5, every PSRAM-capable ESP32 SoC series supported by Zephyr can use its PSRAM.

| SoC series | PSRAM interface supported in Zephyr | Default PSRAM clock |
|:-----------|:-----------------------------------:|:-------------------:|
| ESP32      | Quad SPI                            | 40 MHz              |
| ESP32-S2   | Quad SPI                            | 40 MHz              |
| ESP32-S3   | Quad SPI or Octal SPI               | 40 MHz              |
| ESP32-C5   | Quad SPI                            | 40 MHz              |
| ESP32-C61  | Quad SPI                            | 40 MHz              |
| ESP32-P4   | 16-line (hex)                       | 200 MHz             |

## What Are ESP32 Modules and PSRAM?

To know which ESP32 modules contain PSRAM, we have to understand the module naming nomenclature. As an example, let's look at the module whose name is [ESP32-S3-WROOM-1-N8R8](https://www.espressif.com/sites/default/files/documentation/esp32-s3-wroom-1_wroom-1u_datasheet_en.pdf#page=3).

| Field      | Contents | Meaning             |
|:-----------|:--------:|:-------------------:|
| SoC series | ESP32-S3 | ESP32-S3 SoC series |
| Flash size | N8       | 8 MB                |
| PSRAM size | R8       | 8 MB                |

If a module does not contain PSRAM, the R field is absent. The PSRAM interface also depends on the part. On ESP32-S3-WROOM-1 modules, for example, the R2 variants carry quad PSRAM while the R8 and R16 variants carry octal PSRAM, and the Zephyr configuration must match the part you have.

Additional resources for deciphering product nomenclatures can be found in the chip datasheet and module datasheet of each series. For example, see the ESP32-S3 series [chip datasheet](https://www.espressif.com/sites/default/files/documentation/esp32-s3_datasheet_en.pdf#cd-series-nomenclature) and [module datasheet](https://www.espressif.com/sites/default/files/documentation/esp32-s3-wroom-1_wroom-1u_datasheet_en.pdf#subsection.1.2), or read the article [Espressif part numbers explained](/blog/2025/03/espressif-part-numbers-explained/).

## Using PSRAM with Custom ESP32 Hardware

Although Espressif offers modules with PSRAM across various ESP32 SoC series, some projects need custom hardware to meet specific requirements, such as a larger PSRAM capacity or a different bus width, which affects the time for each memory operation and the overall data access speed. Other reasons unrelated to PSRAM may also lead to a custom design.

On the ESP32-S2, ESP32-S3, ESP32-C5 and ESP32-C61, the PSRAM shares the data I/O and clock lines with the external flash memory and has its own chip-select line (for example, see the [ESP32-S3 Chip Datasheet](https://www.espressif.com/sites/default/files/documentation/esp32-s3_datasheet_en.pdf#cd-pins-mapping-flash)). On the ESP32-D0WD and ESP32-D2WD, the PSRAM shares the data lines with the flash but uses separate GPIOs for its clock and chip select. On the ESP32-PICO, the PSRAM also shares the clock with the flash, and only the chip select is separate. The datasheet of the respective SoC explains how to connect the PSRAM lines. On the ESP32-P4, the PSRAM sits in the chip package and uses a memory bus of its own, so there are no PSRAM lines to connect.

Depending on the SoC, Zephyr accesses the PSRAM in quad, octal or 16-line mode, as shown in the table above. Each SoC series also has a limit on the PSRAM capacity it can manage. The ESP32-S3, for example, can manage PSRAMs of up to 32 MB, while the ESP32 can map at most 4 MB at a time.

## How to Set Up PSRAM in Zephyr

Setting up PSRAM in Zephyr takes two steps. The devicetree declares how much PSRAM the board has, and Kconfig enables the PSRAM support and selects how it is accessed.

### Declare the PSRAM Size in Devicetree

Every ESP32 SoC devicetree with PSRAM support provides a `psram0` node whose `size` property is zero by default. Since Zephyr v4.5, the board declares its flash and PSRAM sizes itself, because they depend on the module or SiP part soldered on the board and not on the SoC. The per-module devicetree include files used by earlier releases are gone, so an overlay that includes one of them, such as `esp32s3_wroom_n8r2.dtsi`, no longer builds. The [Zephyr v4.5 migration guide](https://docs.zephyrproject.org/4.5.0/releases/migration-guide-4.5.html) explains how to update such an overlay.

Many Espressif boards already set the size. The table below lists Espressif boards in Zephyr v4.5 that declare a PSRAM. A few of them, such as `esp32_ethernet_kit` and `esp32s3_eye`, also enable `ESP_SPIRAM` by default.

| Board target                                  | PSRAM size |
|:----------------------------------------------|:----------:|
| `esp32_devkitc/esp32/procpu`                  | 8 MB       |
| `esp32_ethernet_kit/esp32/procpu`             | 8 MB       |
| `esp_wrover_kit/esp32/procpu`                 | 8 MB       |
| `esp32s2_devkitc`                             | 2 MB       |
| `esp32s2_saola`                               | 2 MB       |
| `esp32s3_box3/esp32s3/procpu`                 | 16 MB      |
| `esp32s3_eye/esp32s3/procpu`                  | 8 MB       |
| `esp32c5_devkitc/esp32c5/hpcore`              | 8 MB       |
| `esp32c61_devkitc`                            | 2 MB       |
| `esp32p4x_function_ev_board/esp32p4/hpcore`   | 32 MB      |

The `esp32_devkitc` entry assumes the ESP32-DevKitC variant with an ESP32-WROVER-E module, because the variant with an ESP32-WROOM-32E module has no PSRAM, and only the lower 4 MB of the 8 MB part are mapped on the ESP32. The ESP32-P4X-Function-EV-Board carries 32 MB of in-package PSRAM, but the Zephyr v4.5 devicetree of `esp32p4x_function_ev_board` still declares only 8 MB, so declare 32 MB in an overlay to make all of it available to the application.

The `esp32s3_devkitc` board does not declare a PSRAM, because the ESP32-S3-DevKitC-1 ships with several module variants, some of them without PSRAM. If your board does not declare the PSRAM, or declares a different size than your module has, add a devicetree overlay to your application. For an ESP32-S3-DevKitC-1 with an ESP32-S3-WROOM-1-N8R8 module, the overlay `boards/esp32s3_devkitc_procpu.overlay` contains the following node.

```c
&psram0 {
	size = <DT_SIZE_M(8)>;
};
```

The `CONFIG_ESP_SPIRAM_SIZE` option takes its default value from this property, and the build fails if the data placed in PSRAM does not fit in that size. If the devicetree declares more PSRAM than the part has, the build succeeds and the boot only prints `External RAM size is less than configured.` before it carries on, so make sure the declared size matches your module.

### Configure PSRAM with Kconfig

The Kconfig options related to PSRAM are defined in [soc/espressif/common/Kconfig.spiram](https://github.com/zephyrproject-rtos/zephyr/blob/v4.5.0/soc/espressif/common/Kconfig.spiram). The main options are described below.

***ESP_SPIRAM*** enables support for the external PSRAM chip. It is disabled by default on most boards, so declaring the PSRAM in devicetree is not enough and the application must enable this option. When it is enabled, [SHARED_MULTI_HEAP](#using-psram-for-dynamic-memory-allocation) is enabled by default as well.

***ESP_SPIRAM_HEAP_SIZE*** sets the size of the PSRAM region managed by the shared multi-heap. The default is 1 MB.

***ESP_SPIRAM_MEMTEST*** runs a memory test on the PSRAM during initialization. It is disabled by default, and enabling it lengthens the boot time.

***SPIRAM_MODE*** selects the interface mode of the PSRAM chip. `SPIRAM_MODE_QUAD` is the default on all SoCs except the ESP32-P4, `SPIRAM_MODE_OCT` is available only on the ESP32-S3, and `SPIRAM_MODE_HEX` is the only mode on the ESP32-P4.

***SPIRAM_TYPE*** selects the type of PSRAM chip. Zephyr picks it from the PSRAM size declared in devicetree, so you normally do not need to set it.

***SPIRAM_SPEED*** sets the PSRAM clock. Not every speed is available on every SoC, as the following table shows.

| Value               | Clock speed | Availability                                                       |
|:--------------------|:-----------:|:-------------------------------------------------------------------|
| `SPIRAM_SPEED_20M`  | 20 MHz      | ESP32-S2 and ESP32-P4                                              |
| `SPIRAM_SPEED_26M`  | 26 MHz      | ESP32-S2                                                           |
| `SPIRAM_SPEED_40M`  | 40 MHz      | All SoCs except ESP32-P4 (default)                                 |
| `SPIRAM_SPEED_80M`  | 80 MHz      | When the flash runs at 80 MHz, and on ESP32-P4                     |
| `SPIRAM_SPEED_120M` | 120 MHz     | Quad mode on ESP32-S3 and ESP32-C5 with a 120 MHz flash            |
| `SPIRAM_SPEED_200M` | 200 MHz     | ESP32-P4 (default)                                                 |

***SPIRAM_FETCH_INSTRUCTIONS*** copies the instructions from flash to PSRAM during startup and executes them from there. It is available on the ESP32-S2 and ESP32-S3 and is disabled by default.

***SPIRAM_RODATA*** copies the read-only data from flash to PSRAM during startup. It is available on the ESP32-S2 and ESP32-S3 and is disabled by default. The section [Running Code from PSRAM Instead of Flash](#running-code-from-psram-instead-of-flash) explains what enabling both options changes.

***SPIRAM_ECC_ENABLE*** enables the error-correcting code of the memory SPI controller when accessing PSRAM. It is available on the ESP32-C5, ESP32-C61, ESP32-P4 and on the ESP32-S3 in octal mode. When enabled, 1/16 of the PSRAM is reserved for the error-correcting code, or 1/8 on the ESP32-C5 and ESP32-C61.

***ESP_SPIRAM_BSS_RELOC_LIBS_AND_OBJS*** takes a space-separated list of libraries or object files, such as `libapp.a` or `main.c.obj`, whose `.bss` sections are placed in PSRAM instead of internal RAM.

On the ESP32, a few more options set the GPIOs used for the PSRAM clock, chip select and WP lines when they differ from the defaults of the ESP32-D0WD, ESP32-D2WD and ESP32-PICO chips.

### Use the PSRAM Snippets

Zephyr v4.5 also provides snippets that apply common PSRAM settings through the `-S` option of `west build`. The `espressif-psram-2M`, `espressif-psram-4M` and `espressif-psram-8M` snippets declare the PSRAM size and enable `ESP_SPIRAM`. The `espressif-psram-reloc` snippet enables `ESP_SPIRAM`, `SPIRAM_FETCH_INSTRUCTIONS` and `SPIRAM_RODATA` but declares no size. The `espressif-psram-wifi` snippet enables both Wi-Fi PSRAM options described later in this article, but it neither enables `ESP_SPIRAM` nor declares a size. Combine either of them with a size snippet, as the `hello_world` example later in this article does. The snippets do not select the PSRAM mode or speed, so add those options on the command line when your module needs them.

## Installing Zephyr

To install Zephyr and the necessary tools, follow the [Zephyr Getting Started Guide](https://docs.zephyrproject.org/4.5.0/develop/getting_started/index.html). By the end of the process, you will have a command-line Zephyr development environment ready to build your application. Make sure every step finishes successfully.

The Getting Started Guide sets up the current development version of Zephyr. To follow this article with the release it refers to, create the workspace from the `v4.5.0` tag instead.

```sh
west init -m https://github.com/zephyrproject-rtos/zephyr --mr v4.5.0 zephyrproject
cd zephyrproject
west update
```

The Espressif Wi-Fi and Bluetooth drivers depend on binary blobs that are not part of the Zephyr repository. Fetch them once with the following command, otherwise the Wi-Fi examples later in this article build without the Wi-Fi driver.

```sh
west blobs fetch hal_espressif
```

The examples in this article were built with Zephyr v4.5 and run on an ESP32-S3 board with an 8 MB octal PSRAM.

## Using PSRAM for Dynamic Memory Allocation

PSRAM memory blocks can be made available to applications through Zephyr's shared multi-heap library. The shared multi-heap memory pool manager uses the multi-heap allocator to manage a set of reserved memory regions with different capabilities and attributes. When `ESP_SPIRAM` and `SHARED_MULTI_HEAP` are enabled, Zephyr initializes the PSRAM during early startup, maps it into the data address space, initializes the shared multi-heap framework and adds a PSRAM region of `ESP_SPIRAM_HEAP_SIZE` bytes to the pool.

An application that needs a memory block from PSRAM calls `shared_multi_heap_alloc()` with `SMH_REG_ATTR_EXTERNAL` as the attribute, and receives an address that points to a block inside PSRAM. If the block must be aligned, the application calls `shared_multi_heap_aligned_alloc()` instead.

The application can then read and write the block freely. Once the block is no longer needed, the application returns it to the pool by calling `shared_multi_heap_free()` with the pointer to the block.

The following sample shows how to use Zephyr's shared multi-heap API to allocate, use and free memory from PSRAM. Besides `src/main.c`, the application contains the devicetree overlay `boards/esp32s3_devkitc_procpu.overlay` shown in the previous section and the following `prj.conf`.

```ini
CONFIG_LOG=y
CONFIG_ESP_SPIRAM=y
CONFIG_SPIRAM_MODE_OCT=y
CONFIG_SPIRAM_SPEED_80M=y
CONFIG_ESP32S3_DATA_CACHE_64KB=y
CONFIG_ESP_SPIRAM_MEMTEST=y
```

The file `src/main.c` contains the following code.

```c
#include <errno.h>
#include <inttypes.h>
#include <zephyr/kernel.h>
#include <zephyr/logging/log.h>
#include <zephyr/multi_heap/shared_multi_heap.h>

LOG_MODULE_REGISTER(psram_sample, LOG_LEVEL_INF);

#define TEST_WORDS 1024U

int main(void)
{
	uint32_t *p_mem;
	uint32_t k;

	LOG_INF("Sample started");

	p_mem = shared_multi_heap_aligned_alloc(SMH_REG_ATTR_EXTERNAL, 32,
						TEST_WORDS * sizeof(uint32_t));
	if (p_mem == NULL) {
		LOG_ERR("PSRAM memory allocation failed");
		return -ENOMEM;
	}

	LOG_INF("Block allocated at %p", (void *)p_mem);

	for (k = 0; k < TEST_WORDS; k++) {
		p_mem[k] = k;
	}

	for (k = 0; k < TEST_WORDS; k++) {
		if (p_mem[k] != k) {
			LOG_ERR("p_mem[%" PRIu32 "]: %" PRIu32 " (expected %" PRIu32 ")",
				k, p_mem[k], k);
			break;
		}
	}

	shared_multi_heap_free(p_mem);

	if (k < TEST_WORDS) {
		LOG_ERR("Failed checking memory contents");
		return -EIO;
	}

	LOG_INF("Sample finished successfully");

	return 0;
}
```

To build the application for the `ESP32-S3-DevKitC-1` board, run the following command.

```sh
west build -b esp32s3_devkitc/esp32s3/procpu <project folder path> --pristine
```

This command creates a directory called `build`, which contains the binary of the sample along with the intermediate files produced during the build.

To flash the binary to the board, run the following command.

```sh
west flash
```

To open a console and see the log messages produced by the sample, run the following command.

```sh
west espressif monitor
```

Here are the messages printed by the sample. The logs in this article were captured on a board with an ESP32-S3-WROOM-2-N32R8V module, which carries an 8 MB octal PSRAM that runs at 1.8 V instead of 3.3 V, and a 32 MB octal flash. That board also needs `CONFIG_ESPTOOLPY_OCT_FLASH=y`, and the logs omit the flash lines that differ from the quad flash of the ESP32-S3-WROOM-1-N8R8. On an N8R8 module, the `VCC` line reports `3V` instead of `1.8V`.

```text
I (soc_init): ESP Simple boot
...
I (boot): libc heap size 331 kB.
...
I (octal_psram): vendor id    : 0x0d (AP)
I (octal_psram): dev id       : 0x02 (generation 3)
I (octal_psram): density      : 0x03 (64 Mbit)
I (octal_psram): good-die     : 0x01 (Pass)
I (octal_psram): Latency      : 0x01 (Fixed)
I (octal_psram): VCC          : 0x00 (1.8V)
I (octal_psram): SRF          : 0x01 (Fast Refresh)
I (octal_psram): BurstType    : 0x01 (Hybrid Wrap)
I (octal_psram): BurstLen     : 0x01 (32 Byte)
I (octal_psram): Readlatency  : 0x02 (10 cycles@Fixed)
I (octal_psram): DriveStrength: 0x00 (1/1)
I (MSPI Timing): Enter psram timing tuning
I (esp_psram): Found 8MB PSRAM device
I (esp_psram): Speed: 80MHz
I (esp_psram): SPI SRAM memory test OK
*** Booting Zephyr OS build v4.5.0 ***
[00:00:00.000,000] <inf> psram_sample: Sample started
[00:00:00.000,000] <inf> psram_sample: Block allocated at 0x3c020060
[00:00:00.000,000] <inf> psram_sample: Sample finished successfully
```

The block address `0x3c020060` lies in the address range where the ESP32-S3 maps the external RAM, and the sample finishes successfully, so the memory allocated from PSRAM was written and read back without any issues.

## Adding PSRAM to Your ESP32 Memory Map

Once `ESP_SPIRAM` is enabled, the linker creates an output section called `.ext_ram.data` in PSRAM. Global variables declared with `__attribute__((section(".ext_ram.bss")))` are placed in this section and zeroed during startup, like regular `.bss` variables. Large buffers that do not need to be zeroed, such as frame buffers, can use a section whose name starts with `.ext_ram_noinit.`, for example `__attribute__((section(".ext_ram_noinit.my_buffer")))`, which also skips the zeroing time at boot.

The overlay is the same as in the previous example, and `prj.conf` contains the following lines.

```ini
CONFIG_LOG=y
CONFIG_ESP_SPIRAM=y
CONFIG_SPIRAM_MODE_OCT=y
CONFIG_SPIRAM_SPEED_80M=y
CONFIG_ESP32S3_DATA_CACHE_64KB=y
```

The file `src/main.c` contains the following code.

```c
#include <errno.h>
#include <inttypes.h>
#include <zephyr/kernel.h>
#include <zephyr/logging/log.h>

LOG_MODULE_REGISTER(psram_sample, LOG_LEVEL_INF);

#define PSRAM_TEST_VECTOR_LEN (512U * 1024U)

static uint8_t psram_vector[PSRAM_TEST_VECTOR_LEN]
	__attribute__((section(".ext_ram.bss")));

int main(void)
{
	uint32_t k;

	LOG_INF("Sample started, psram_vector at %p", (void *)psram_vector);

	for (k = 0; k < PSRAM_TEST_VECTOR_LEN; k++) {
		psram_vector[k] = (uint8_t)k;
	}

	for (k = 0; k < PSRAM_TEST_VECTOR_LEN; k++) {
		if (psram_vector[k] != (uint8_t)k) {
			LOG_ERR("psram_vector[%" PRIu32 "]: %" PRIu8 " (expected %" PRIu8 ")",
				k, psram_vector[k], (uint8_t)k);
			return -EIO;
		}
	}

	LOG_INF("Sample finished successfully");

	return 0;
}
```

To build the application for the `ESP32-S3-DevKitC-1` board, run the following command.

```sh
west build -b esp32s3_devkitc/esp32s3/procpu <project folder path> --pristine
```

Before we move on, let's take a look at the `.ext_ram.data` section in the `build/zephyr/zephyr.map` file.

```text
.ext_ram.data   0x3c020000   0x180000
                0x3c020000                        _ext_ram_start = ABSOLUTE (.)
                0x3c020000                        _ext_ram_noinit_start = ABSOLUTE (.)
 *(SORT_BY_ALIGNMENT(.ext_ram_noinit.*))
                0x3c020000                        _ext_ram_noinit_end = ABSOLUTE (.)
                0x3c020000                        _ext_ram_bss_start = ABSOLUTE (.)
 *(SORT_BY_ALIGNMENT(.ext_ram.bss*))
 .ext_ram.bss   0x3c020000    0x80000 app/libapp.a(main.c.obj)
...
                0x3c0a0000                        _ext_ram_bss_end = ABSOLUTE (.)
                0x3c0a0000                        _ext_ram_heap_start = ABSOLUTE (.)
                0x3c1a0000                        . = (. + 0x100000)
 *fill*         0x3c0a0000   0x100000
                0x3c1a0000                        _ext_ram_heap_end = ABSOLUTE (.)
                0x3c1a0000                        _ext_ram_end = ABSOLUTE (.)
```

The map shows how the section is laid out. The `psram_vector` array starts at `0x3c020000`, inside the region where the ESP32-S3 maps the external PSRAM, and takes 512 KB. Right after the `.bss` data, the linker reserves a 1 MB window for the shared multi-heap, the default `ESP_SPIRAM_HEAP_SIZE`. The linker reserves this window whenever `ESP_SPIRAM` is enabled.

Now let's flash the binary to the board and observe the messages from the sample.

```sh
west flash
west espressif monitor
```

```text
I (soc_init): ESP Simple boot
...
I (boot): libc heap size 331 kB.
...
I (MSPI Timing): Enter psram timing tuning
I (esp_psram): Found 8MB PSRAM device
I (esp_psram): Speed: 80MHz
*** Booting Zephyr OS build v4.5.0 ***
[00:00:00.000,000] <inf> psram_sample: Sample started, psram_vector at 0x3c020000
[00:00:00.035,000] <inf> psram_sample: Sample finished successfully
```

This time the log has no `SPI SRAM memory test OK` line, because `ESP_SPIRAM_MEMTEST` is disabled.

### Relocate the .bss of Whole Libraries

Adding a section attribute to every variable is not practical for third-party code. The `ESP_SPIRAM_BSS_RELOC_LIBS_AND_OBJS` option moves the whole `.bss` of the listed libraries or object files to PSRAM instead. The following line in `prj.conf` would place every zero-initialized variable of the application library in PSRAM.

```ini
CONFIG_ESP_SPIRAM_BSS_RELOC_LIBS_AND_OBJS="libapp.a"
```

## Placing Thread Stacks in PSRAM

Thread stacks can also live in PSRAM. One way to do this is to define the stack with `Z_KERNEL_STACK_DEFINE_IN()` and pass `__attribute__((section(".ext_ram.bss")))` as its third parameter, `lsect`. Note that the `Z_` prefix marks this macro as internal to the Zephyr kernel, so it may change between releases.

> [!WARNING]
> Think carefully before placing a thread stack in PSRAM. While the flash is being read, written or erased, the flash cache is disabled and the PSRAM is not accessible either, so a thread that uses a PSRAM stack at that moment can hang the system without printing any error.

By default a flash operation runs in the context of the thread that requested it, so a thread whose stack lives in PSRAM must not access the flash, directly or through subsystems such as settings, NVS or a file system. Two options avoid this restriction. Enabling `ESP_FLASH_ASYNC` moves flash operations to the system work queue, or to a dedicated work queue when `ESP_FLASH_ASYNC_WORK` is also enabled, and both keep their stacks in internal RAM. On the ESP32-S2 and ESP32-S3, enabling both `SPIRAM_FETCH_INSTRUCTIONS` and `SPIRAM_RODATA` keeps the cache enabled during plain flash operations, as described in the next section, although encrypted flash reads still disable it.

The following sample shows how to place a Zephyr thread stack in PSRAM. The overlay is the same as in the previous examples, and `prj.conf` contains the following lines.

```ini
CONFIG_ESP_SPIRAM=y
CONFIG_SPIRAM_MODE_OCT=y
CONFIG_SPIRAM_SPEED_80M=y
CONFIG_ESP32S3_DATA_CACHE_64KB=y
```

The file `src/main.c` contains the following code.

```c
#include <inttypes.h>
#include <stdio.h>
#include <zephyr/kernel.h>

#define MY_TSTACK_SIZE 1024

static Z_KERNEL_STACK_DEFINE_IN(my_tstack, MY_TSTACK_SIZE,
				__attribute__((section(".ext_ram.bss"))));
static struct k_thread my_tdata;

static void my_tfunc(void *arg1, void *arg2, void *arg3)
{
	uint32_t my_tcounter = 0;

	ARG_UNUSED(arg1);
	ARG_UNUSED(arg2);
	ARG_UNUSED(arg3);

	printf("my_tstack: %p\n", (void *)my_tstack);

	while (true) {
		printf("%" PRIu32 " - Hello World! - %s\n", ++my_tcounter, CONFIG_BOARD_TARGET);
		k_sleep(K_MSEC(250));
	}
}

int main(void)
{
	k_thread_create(&my_tdata, my_tstack, MY_TSTACK_SIZE, my_tfunc, NULL, NULL, NULL,
			K_PRIO_PREEMPT(0), 0, K_NO_WAIT);

	return 0;
}
```

To build, flash and see the sample log, run the following commands.

```sh
west build -b esp32s3_devkitc/esp32s3/procpu <project folder path> --pristine
west flash
west espressif monitor
```

Here is the log printed by the board.

```text
I (soc_init): ESP Simple boot
...
I (boot): libc heap size 342 kB.
...
I (MSPI Timing): Enter psram timing tuning
I (esp_psram): Found 8MB PSRAM device
I (esp_psram): Speed: 80MHz
*** Booting Zephyr OS build v4.5.0 ***
my_tstack: 0x3c020000
1 - Hello World! - esp32s3_devkitc/esp32s3/procpu
2 - Hello World! - esp32s3_devkitc/esp32s3/procpu
3 - Hello World! - esp32s3_devkitc/esp32s3/procpu
4 - Hello World! - esp32s3_devkitc/esp32s3/procpu
5 - Hello World! - esp32s3_devkitc/esp32s3/procpu
...
```

The stack `my_tstack` is at `0x3c020000`, an address that maps an external RAM position, which confirms that the stack was placed in PSRAM.

## Running Code from PSRAM Instead of Flash

On the ESP32-S2 and ESP32-S3, enabling `SPIRAM_FETCH_INSTRUCTIONS` copies the instructions from flash to PSRAM during startup, and enabling `SPIRAM_RODATA` does the same with the read-only data. The reason to enable both is that the flash cache then stays enabled while the flash is read, written or erased, so code, constants and PSRAM data stay reachable and interrupts keep running during flash operations. This has a cost. In the `hello_world` builds below, the PSRAM driver and its memory test add 4832 bytes of IRAM and 6752 bytes of DRAM, and code fetched from PSRAM shares the PSRAM bandwidth with the data stored there.

To see the effect of these options, let's build the `hello_world` sample first without PSRAM and then with both options enabled.

### Build `hello_world` without PSRAM

```sh
west build -b esp32s3_devkitc/esp32s3/procpu zephyr/samples/hello_world --pristine
```

```text
Memory region         Used Size  Region Size  %age Used
           FLASH:      135028 B    8388352 B      1.61%
     iram0_0_seg:       38904 B     415492 B      9.36%
     dram0_0_seg:       41744 B     399108 B     10.46%
     irom0_0_seg:       15008 B        32 MB      0.04%
     drom0_0_seg:       69492 B        32 MB      0.21%
    rtc_iram_seg:           0 B       8168 B      0.00%
rtc_reserved_seg:           0 B         24 B      0.00%
    rtc_slow_seg:          36 B         8 KB      0.44%
        IDT_LIST:           0 B         8 KB      0.00%
```

```text
I (soc_init): ESP Simple boot
...
I (boot): libc heap size 346 kB.
...
*** Booting Zephyr OS build v4.5.0 ***
Hello World! esp32s3_devkitc/esp32s3/procpu
```

### Build `hello_world` with `SPIRAM_FETCH_INSTRUCTIONS` and `SPIRAM_RODATA`

Since `hello_world` has no overlay for the PSRAM, use the `espressif-psram-8M` and `espressif-psram-reloc` snippets and pass the remaining options on the command line. The command also enables `ESP_SPIRAM_MEMTEST`, so that the log confirms the PSRAM works before the application starts.

```sh
west build -b esp32s3_devkitc/esp32s3/procpu -S espressif-psram-8M -S espressif-psram-reloc zephyr/samples/hello_world --pristine -- -DCONFIG_SPIRAM_MODE_OCT=y -DCONFIG_SPIRAM_SPEED_80M=y -DCONFIG_ESP32S3_DATA_CACHE_64KB=y -DCONFIG_ESP_SPIRAM_MEMTEST=y
```

```text
Memory region         Used Size  Region Size  %age Used
           FLASH:      135540 B    8388352 B      1.62%
     iram0_0_seg:       43736 B     415492 B     10.53%
     dram0_0_seg:       48496 B     399108 B     12.15%
     irom0_0_seg:       16768 B        32 MB      0.05%
     drom0_0_seg:       70004 B        32 MB      0.21%
    ext_dram_seg:       1152 KB        32 MB      3.52%
    ext_iram_seg:           0 B        32 MB      0.00%
    rtc_iram_seg:           0 B       8168 B      0.00%
rtc_reserved_seg:           0 B         24 B      0.00%
    rtc_slow_seg:          36 B         8 KB      0.44%
        IDT_LIST:           0 B         8 KB      0.00%
```

```text
I (soc_init): ESP Simple boot
...
I (boot): libc heap size 341 kB.
...
I (MSPI Timing): Enter psram timing tuning
I (esp_psram): Found 8MB PSRAM device
I (esp_psram): Speed: 80MHz
I (mmu_psram): Read only data copied and mapped to SPIRAM
I (mmu_psram): Instructions copied and mapped to SPIRAM
I (esp_psram): SPI SRAM memory test OK
*** Booting Zephyr OS build v4.5.0 ***
Hello World! esp32s3_devkitc/esp32s3/procpu
```

The log confirms that the instructions and the read-only data were copied to PSRAM and mapped there. Zephyr v4.5 keeps its own flash-operation code in IRAM with or without these options. An application can still save internal RAM by moving its own `IRAM_ATTR` functions back to flash. `IRAM_ATTR` is the attribute that places a function in internal instruction RAM, so that it can run while the flash cache is disabled, and with both options enabled that is no longer needed.

## Letting ESP32 Wi-Fi Use PSRAM

Another way to save internal SRAM is to enable `ESP32_WIFI_NET_ALLOC_SPIRAM`, which moves the uninitialized data of the Wi-Fi driver and of the network stack, including the network packet and buffer pools, to PSRAM. The dynamic allocations of the Wi-Fi driver stay in internal RAM unless `ESP_WIFI_HEAP_SPIRAM` is also selected, which makes the driver allocate from the PSRAM shared multi-heap. The `espressif-psram-wifi` snippet enables both options, while the example below enables only `ESP32_WIFI_NET_ALLOC_SPIRAM`.

To check the results, let's build `zephyr/samples/net/wifi/shell` first with `ESP32_WIFI_NET_ALLOC_SPIRAM` disabled and then with it enabled. Both builds enable the PSRAM, so this option is the only difference between them. In both cases, we flash the binary to the board, open a console, connect to an access point, send a few pings and then run `net allocs` to see where the network stack allocated its memory.

### Build the Wi-Fi Shell with `ESP32_WIFI_NET_ALLOC_SPIRAM` Disabled

```sh
west build -b esp32s3_devkitc/esp32s3/procpu -S espressif-psram-8M zephyr/samples/net/wifi/shell --pristine -- -DCONFIG_SPIRAM_MODE_OCT=y -DCONFIG_SPIRAM_SPEED_80M=y -DCONFIG_ESP32S3_DATA_CACHE_64KB=y -DCONFIG_NET_DEBUG_NET_PKT_ALLOC=y
west flash
west espressif monitor
```

The following session connects to an access point and shows where the network stack allocated its memory.

```console
I (soc_init): ESP Simple boot
...
I (boot): libc heap size 200 kB.
...
I (esp_psram): Found 8MB PSRAM device
I (esp_psram): Speed: 80MHz
...
*** Booting Zephyr OS build v4.5.0 ***
uart:~$ wifi connect -s <SSID> -k 1 -p <PASSPHRASE>
Connection requested
Connected
[00:00:17.163,000] <inf> net_dhcpv4: Received: 192.168.15.8
uart:~$ net ping -c 3 8.8.8.8
PING 8.8.8.8
28 bytes from 8.8.8.8 to 192.168.15.8: icmp_seq=1 ttl=115 time=13 ms
28 bytes from 8.8.8.8 to 192.168.15.8: icmp_seq=2 ttl=115 time=10 ms
28 bytes from 8.8.8.8 to 192.168.15.8: icmp_seq=3 ttl=115 time=11 ms
--- ping statistics ---
3 packets transmitted, 3 received, 0% packet loss
rtt min/avg/max = 10/11/13 ms
uart:~$ net allocs
Network memory allocations

memory		Status	Pool	Function alloc -> freed
0x3fcb0d14	 free	   RX	eth_esp32_rx():392 -> net_arp_input():1031
0x3fcb0814	 free	RDATA	eth_esp32_rx():392 -> net_arp_input():1031
0x3fcb0830	 free	RDATA	eth_esp32_rx():392 -> net_dhcpv4_input():1892
0x3fcb084c	 free	RDATA	eth_esp32_rx():392 -> net_dhcpv4_input():1892
0x3fcb0a44	 free	   TX	arp_prepare_reply():856 -> ethernet_send():1101
0x3fcafc1c	 free	TDATA	ethernet_fill_header():886 -> ethernet_send():1101
0x3fcafc00	 free	TDATA	ethernet_fill_header():886 -> ethernet_send():1101
0x3fcafbe4	 free	TDATA	arp_prepare_reply():856 -> ethernet_send():1101
0x3fcafc38	 free	TDATA	ethernet_fill_header():886 -> ethernet_send():1101
```

### Build the Wi-Fi Shell with `ESP32_WIFI_NET_ALLOC_SPIRAM` Enabled

```sh
west build -b esp32s3_devkitc/esp32s3/procpu -S espressif-psram-8M zephyr/samples/net/wifi/shell --pristine -- -DCONFIG_SPIRAM_MODE_OCT=y -DCONFIG_SPIRAM_SPEED_80M=y -DCONFIG_ESP32S3_DATA_CACHE_64KB=y -DCONFIG_ESP32_WIFI_NET_ALLOC_SPIRAM=y -DCONFIG_NET_DEBUG_NET_PKT_ALLOC=y
west flash
west espressif monitor
```

The same session with this build gives the following output.

```console
I (soc_init): ESP Simple boot
...
I (boot): libc heap size 225 kB.
...
I (esp_psram): Found 8MB PSRAM device
I (esp_psram): Speed: 80MHz
...
*** Booting Zephyr OS build v4.5.0 ***
uart:~$ wifi connect -s <SSID> -k 1 -p <PASSPHRASE>
Connection requested
Connected
[00:00:09.997,000] <inf> net_dhcpv4: Received: 192.168.15.8
uart:~$ net ping -c 3 8.8.8.8
PING 8.8.8.8
28 bytes from 8.8.8.8 to 192.168.15.8: icmp_seq=1 ttl=115 time=10 ms
28 bytes from 8.8.8.8 to 192.168.15.8: icmp_seq=2 ttl=115 time=10 ms
28 bytes from 8.8.8.8 to 192.168.15.8: icmp_seq=3 ttl=115 time=9 ms
--- ping statistics ---
3 packets transmitted, 3 received, 0% packet loss
rtt min/avg/max = 9/10/10 ms
uart:~$ net allocs
Network memory allocations

memory		Status	Pool	Function alloc -> freed
0x3c096200	 free	   RX	eth_esp32_rx():392 -> processing_data():160
0x3c095d00	 free	RDATA	eth_esp32_rx():392 -> processing_data():160
0x3c095d1c	 free	RDATA	eth_esp32_rx():392 -> net_dhcpv4_input():1892
0x3c095d38	 free	RDATA	eth_esp32_rx():392 -> net_dhcpv4_input():1892
0x3c095f30	 free	   TX	send_icmpv4_echo_request():147 -> ethernet_send():1101
0x3c095108	 free	TDATA	dhcpv4_create_message():294 -> ethernet_send():1101
0x3c0950ec	 free	TDATA	ethernet_fill_header():886 -> ethernet_send():1101
0x3c0950d0	 free	TDATA	send_icmpv4_echo_request():147 -> ethernet_send():1101
0x3c095124	 free	TDATA	ethernet_fill_header():886 -> ethernet_send():1101
```

Comparing both sessions, the network packets and buffers of the first build come from internal RAM, at addresses such as `0x3fcb0d14` and `0x3fcafc1c`. In the second build they come from PSRAM, at addresses such as `0x3c096200` and `0x3c095108`. The build reports tell the same story. The internal data RAM used by static data drops from 193648 bytes to 167840 bytes, and the libc heap printed at boot grows from 200 kB to 225 kB. Enabling `ESP32_WIFI_NET_ALLOC_SPIRAM` therefore keeps the network buffers out of the precious internal SRAM and leaves more of it for the application.

## Trying PSRAM on Other ESP32 SoCs

Zephyr provides the [spiram_test](https://github.com/zephyrproject-rtos/zephyr/tree/v4.5.0/samples/boards/espressif/spiram_test) sample, which allocates memory from both PSRAM and internal RAM and checks that both work. Its overlay declares a 2 MB PSRAM, the smallest size available, so it fits any board with PSRAM. The following commands build it for the boards it supports. The ESP32-S3 line enables octal mode for modules with octal PSRAM, such as the N8R8 used in this article. Drop that option on a module with quad PSRAM. The ESP32-C61 is not in the sample's test list, but the last command builds it for the ESP32-C61-DevKitC, and the sample also passes on an ESP32-C61 with 2 MB of in-package PSRAM.

```sh
west build -b esp32_devkitc/esp32/procpu zephyr/samples/boards/espressif/spiram_test --pristine
west build -b esp32s2_devkitc zephyr/samples/boards/espressif/spiram_test --pristine
west build -b esp32s3_devkitc/esp32s3/procpu zephyr/samples/boards/espressif/spiram_test --pristine -- -DCONFIG_SPIRAM_MODE_OCT=y
west build -b esp32c5_devkitc/esp32c5/hpcore zephyr/samples/boards/espressif/spiram_test --pristine
west build -b esp32p4x_function_ev_board/esp32p4/hpcore zephyr/samples/boards/espressif/spiram_test --pristine
west build -b esp32c61_devkitc zephyr/samples/boards/espressif/spiram_test --pristine
```

The same Kconfig options work on every SoC, with a few differences.

- On the ESP32-P4, the PSRAM runs in 16-line mode at 200 MHz by default, and Zephyr initializes it after the internal LDO regulator that powers it.
- On the ESP32-C5 and ESP32-C61, the PSRAM runs in quad mode. On the ESP32-C5, 120 MHz is available when the flash also runs at 120 MHz.
- On the ESP32, only 4 MB of PSRAM can be mapped at a time, so with an 8 MB part only the lower 4 MB are available to the heap.
- `SPIRAM_FETCH_INSTRUCTIONS` and `SPIRAM_RODATA` are available only on the ESP32-S2 and ESP32-S3.

## Final Thoughts

Throughout this article, we explored several strategies for using PSRAM with Zephyr on ESP32 SoCs. We used it for dynamic memory allocation, placed static buffers and thread stacks in the memory map, ran code from PSRAM instead of flash, and let the Wi-Fi and network stacks keep their buffers there.

PSRAM can also hold external code compiled as position-independent code (PIC), which a loader places in PSRAM for execution. You can find more information about this approach in Zephyr's [Linkable Loadable Extensions (LLEXT)](https://docs.zephyrproject.org/4.5.0/services/llext/index.html) documentation.

## References

- [Zephyr on ESP Devices](https://www.espressif.com/en/sdks/esp-zephyr)
- [Zephyr Project Official Site](https://www.zephyrproject.org)
- [Zephyr Project Documentation Site](https://docs.zephyrproject.org/4.5.0/index.html)
  - [Getting Started Guide](https://docs.zephyrproject.org/4.5.0/develop/getting_started/index.html)
  - Supported boards
    - [Espressif](https://docs.zephyrproject.org/4.5.0/boards/espressif/index.html)
      - [ESP32-DevKitC](https://docs.zephyrproject.org/4.5.0/boards/espressif/esp32_devkitc/doc/index.html)
      - [ESP32-S2-DevKitC](https://docs.zephyrproject.org/4.5.0/boards/espressif/esp32s2_devkitc/doc/index.html)
      - [ESP32-S3-DevKitC-1](https://docs.zephyrproject.org/4.5.0/boards/espressif/esp32s3_devkitc/doc/index.html)
      - [ESP32-C5-DevKitC-1](https://docs.zephyrproject.org/4.5.0/boards/espressif/esp32c5_devkitc/doc/index.html)
      - [ESP32-C61-DevKitC-1](https://docs.zephyrproject.org/4.5.0/boards/espressif/esp32c61_devkitc/doc/index.html)
      - [ESP32-P4X-Function-EV-Board](https://docs.zephyrproject.org/4.5.0/boards/espressif/esp32p4x_function_ev_board/doc/index.html)
  - [Shared Multi Heap](https://docs.zephyrproject.org/4.5.0/kernel/memory_management/shared_multi_heap.html)
  - [Code And Data Relocation](https://docs.zephyrproject.org/4.5.0/kernel/code-relocation.html)
  - [Linkable Loadable Extensions](https://docs.zephyrproject.org/4.5.0/services/llext/index.html)
  - [Zephyr v4.5 Migration Guide](https://docs.zephyrproject.org/4.5.0/releases/migration-guide-4.5.html)
