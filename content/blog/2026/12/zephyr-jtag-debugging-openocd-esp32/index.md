---
title: "Debugging Zephyr on Espressif SoCs with JTAG and openocd-esp32"
date: 2026-12-22
showAuthor: false
authors:
  - "tiago-medicci"
tags:
  - Zephyr
  - tutorial
  - JTAG
  - debugging
  - OpenOCD
summary: "Zephyr now ships Espressif's OpenOCD as a Python package, so JTAG debugging on Espressif SoCs requires nothing beyond a Zephyr workspace. This tutorial debugs a multithreaded application on the ESP32-S31 with west and GDB, then uses semihosting to load Zephyr extensions from the host without reflashing the board."
---

Want to debug your Zephyr application on an Espressif SoC? Now you don't need to install anything else!

Zephyr's `main` branch now integrates Espressif's fork of OpenOCD, [`openocd-esp32`](https://github.com/espressif/openocd-esp32), right out of the box, and the upcoming Zephyr 4.6 release will come with it as well. The fork is published as a Python package ([`openocd-esp32` on PyPI](https://pypi.org/project/openocd-esp32/)) and is listed in the requirements of Espressif's HAL module. Thus, it's installed together with Zephyr's other Python dependencies, and the build system selects it automatically.

This article shows how to do that using the [ESP32-S31-Function-CoreBoard-1](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32s31/esp32-s31-function-coreboard-1/user_guide.html) (V1.0) as the target. The same steps apply to other Espressif SoCs and boards supported by Zephyr: only the board name (and, sometimes, the way the debugger is connected) changes. We start with the basics (breakpoints, threads, and backtraces) and, then, move to an advanced use case: **semihosting**, which lets the SoC read files from the host computer. We'll use it to load a Zephyr extension built separately from the firmware, without reflashing the board.

## Connecting the debugger

> [!NOTE]
> **Not every board needs an external JTAG adapter!** Most of the newer Espressif SoCs (ESP32-S3, ESP32-C3, ESP32-C5, ESP32-C6, ESP32-C61, ESP32-H2, ESP32-P4, and ESP32-S31) integrate a **USB Serial/JTAG** controller, and most of their boards expose it on a USB port. For those boards, a single USB cable is enough: no wiring and no external adapter are required. On the other hand, ESP32, ESP32-S2, and ESP32-C2 don't have this controller, and some boards don't route it to a USB connector. In these cases, an external JTAG adapter (such as the [ESP-Prog](https://docs.espressif.com/projects/esp-dev-kits/en/latest/other/esp-prog/user_guide.html)) or some wiring is required: the table below lists the pins for each board.

The following table summarizes how JTAG is connected on Espressif's boards that support debugging in Zephyr (according to each board's user guide):

| Board | SoC | JTAG connection |
|-------|-----|-----------------|
| ESP32-S31-Function-CoreBoard-1 | ESP32-S31 | **USB Serial/JTAG**: "USB Serial/JTAG Port" |
| ESP32-P4X-Function-EV-Board | ESP32-P4 | **USB Serial/JTAG**: "USB Serial/JTAG Port" |
| ESP32-P4-Function-EV-Board v1.5.2 | ESP32-P4 | **USB Serial/JTAG**: "USB Serial/JTAG Port" |
| ESP32-P4-Function-EV-Board v1.4 | ESP32-P4 | **Wiring needed**: USB D- on GPIO24 and D+ on GPIO25 ([details](https://docs.espressif.com/projects/esp-idf/en/v6.1.1/esp32p4/api-guides/jtag-debugging/configure-builtin-jtag.html)) |
| ESP32-C6-DevKitC-1 | ESP32-C6 | **USB Serial/JTAG**: "ESP32-C6 USB Type-C Port" |
| ESP32-C5-DevKitC-1 | ESP32-C5 | **USB Serial/JTAG**: "ESP32-C5 USB Type-C Port" |
| ESP32-C61-DevKitC-1 | ESP32-C61 | **USB Serial/JTAG**: "ESP32-C61 USB Type-C Port" |
| ESP32-H2-DevKitM-1 | ESP32-H2 | **USB Serial/JTAG**: "ESP32-H2 USB Type-C Port" |
| ESP32-S3-DevKitC-1 | ESP32-S3 | **USB Serial/JTAG**: "USB Port" ("ESP32-S3 USB Port" on v1.0) |
| ESP32-S3-EYE | ESP32-S3 | **USB Serial/JTAG**: its only USB port |
| ESP Thread Border Router | ESP32-S3 | **USB Serial/JTAG**: the ESP32-S3 USB port |
| ESP32-C3-DevKit-RUST-1 | ESP32-C3 | **USB Serial/JTAG**: its only USB port |
| ESP32-C3-DevKitM-1 / ESP32-C3-DevKitC-02 | ESP32-C3 | **Wiring needed**: USB D- on GPIO18 and D+ on GPIO19 ([details](https://docs.espressif.com/projects/esp-idf/en/v6.1.1/esp32c3/api-guides/jtag-debugging/configure-builtin-jtag.html)). Zephyr's default configuration expects an external adapter (ESP-Prog), so in the board's `openocd.cfg` uncomment `source [find interface/esp_usb_jtag.cfg]` and remove the `interface/ftdi/...` line. Using the external JTAG pins instead requires burning the `DIS_USB_JTAG` eFuse, which is irreversible |
| ESP-WROVER-KIT | ESP32 | **On-board FT2232HL** adapter: set the JTAG jumpers |
| ESP32-Ethernet-Kit | ESP32 | **On-board FT2232H** adapter: enable it with the function switch |
| ESP32-DevKitC | ESP32 | **External adapter**: TDI GPIO12, TCK GPIO13, TMS GPIO14, TDO GPIO15 ([details](https://docs.espressif.com/projects/esp-idf/en/v6.1.1/esp32/api-guides/jtag-debugging/configure-other-jtag.html)) |
| ESP32-S2-DevKitC-1 / ESP32-S2-Saola-1 | ESP32-S2 | **External adapter**: TCK GPIO39, TDO GPIO40, TDI GPIO41, TMS GPIO42 ([details](https://docs.espressif.com/projects/esp-idf/en/v6.1.1/esp32s2/api-guides/jtag-debugging/configure-other-jtag.html)) |
| ESP8684-DevKitM-1 | ESP32-C2 | **External adapter**: TMS GPIO4, TDI GPIO5, TCK GPIO6, TDO GPIO7 ([details](https://docs.espressif.com/projects/esp-idf/en/v6.1.1/esp32c2/api-guides/jtag-debugging/configure-other-jtag.html)) |

Note that each board's OpenOCD configuration (`boards/espressif/<board>/support/openocd.cfg`) expects the connection listed above, except for the ESP32-C3-DevKitM-1 and ESP32-C3-DevKitC-02, as explained in their row. If you use a different adapter, update it accordingly.

The ESP32-S31-Function-CoreBoard-1 provides two USB Type-C ports: the **USB Type-C to UART Port** (labeled `USB-UART` on the board), used by the console, and the **USB Serial/JTAG Port** (labeled `USB-DBG`), connected to the SoC's USB Serial/JTAG controller. Connect the `USB-DBG` port to your computer and you are ready to go! Note that the `USB-DBG` port is also used for flashing, so the `USB-UART` port is only needed to see the console output.

{{< figure
    default=true
    src="img/esp32-s31-function-coreboard-1.webp"
    alt="ESP32-S31-Function-CoreBoard-1 with its USB-UART and USB-DBG ports"
    caption="ESP32-S31-Function-CoreBoard-1: the USB-DBG port is connected to the SoC's USB Serial/JTAG controller"
    >}}

## Prerequisites

You need a Zephyr workspace on the `main` branch and the Zephyr SDK. If you are new to Zephyr, follow the [Getting Started Guide](https://docs.zephyrproject.org/latest/develop/getting_started/index.html) first.

If you already have a Zephyr workspace, update it first: `openocd-esp32` is only available with an up-to-date Zephyr `main` branch, its modules, and the Python packages they require. From the workspace directory, update Zephyr to the latest `main` and, then, its modules:

```shell
git -C zephyr checkout main
git -C zephyr pull
west update
```

Then, install the Python packages as described below. After that, you have everything you need to debug your application with JTAG and GDB.

### Installing openocd-esp32

`openocd-esp32` is installed together with the other Python dependencies of Zephyr and its modules. With the workspace's Python virtual environment active, run:

```shell
west packages pip --install
```

If you only want to install (or update) the requirements of Espressif's HAL, select the module with `-m`:

```shell
west packages -m hal_espressif pip --install
```

Check that OpenOCD is available:

```shell
openocd-esp32 --version
```

```console
Open On-Chip Debugger v0.12.0-esp32-20260831 (2026-08-31-22:04)
```

The package provides prebuilt binaries for Linux (x86_64, aarch64, armv7l, and armv6l), macOS, and Windows (except for ARM64).

Note that the `openocd-esp32` command is a wrapper that already points to the OpenOCD scripts shipped with the package. If you have another OpenOCD installed in your system, there's no need to remove it: Zephyr's build system takes the OpenOCD binary and scripts directly from the `openocd-esp32` package, unless you select another OpenOCD on purpose (with `-DOPENOCD=<path>`).

### Setting up USB access on Linux

On Linux, OpenOCD needs the `libusb-1.0` library and the udev rules that allow your user to access the debug adapter. These steps are required only once. Install `libusb-1.0` (for instance, on Ubuntu):

```shell
sudo apt install libusb-1.0-0
```

Then, with the virtual environment active, install the udev rules shipped with the `openocd-esp32` package:

```shell
sudo cp "$(python3 -c 'import openocd_esp32, pathlib; print(pathlib.Path(openocd_esp32.__file__).parent)')/share/openocd/contrib/60-openocd.rules" /etc/udev/rules.d/
sudo udevadm control --reload
```

Unplug and plug in the board again. Without the rules, OpenOCD fails with `LIBUSB_ERROR_ACCESS`. Check the [Zephyr documentation on OpenOCD debugging](https://docs.zephyrproject.org/latest/boards/espressif/common/openocd-debugging.html) for more details.

## Debugging an application

### Building with thread information

We'll use the `synchronization` sample: two threads, `thread_a` and `thread_b`, take turns printing a message to the console. It's just a "Hello World" application, but with more than one thread: this is where a debugger aware of Zephyr's threads shines.

Build the sample with `CONFIG_DEBUG_THREAD_INFO=y` and flash it:

```shell
west build -p -b esp32s31_function_coreboard/esp32s31/hpcore zephyr/samples/synchronization -- -DCONFIG_DEBUG_THREAD_INFO=y
west flash
```

`CONFIG_DEBUG_THREAD_INFO` adds the information OpenOCD needs to find Zephyr's threads in memory. Thus, GDB can list the threads, switch between them, and show a backtrace for each one of them. Each board's OpenOCD configuration already enables Zephyr's RTOS awareness (`set ESP_RTOS Zephyr`), so nothing else is needed.

Note that `west debug` still prints `no thread info available (OpenOCD Zephyr RTOS awareness is not supported on this architecture)`, and OpenOCD reports `Error: Only size_t of 4 bytes are supported` once, when GDB connects. Both are expected on Espressif SoCs: the first comes from a generic check in the runner, which doesn't apply here because the board configuration enables the RTOS awareness, and thread awareness works right after the second.

Note that `west debug` doesn't flash the application: always flash it before starting the debug session.

### Starting the debug session

Start the debug session:

```shell
west debug
```

`west debug` does the heavy lifting for you:

1. It starts `openocd-esp32` with the board's configuration (`boards/espressif/esp32s31_function_coreboard/support/openocd.cfg`).
2. It starts the Zephyr SDK's GDB with the application's ELF file (`build/zephyr/zephyr.elf`), which provides the symbols, and connects it to OpenOCD's GDB server.
3. It resets and halts the SoC (`monitor reset halt`) and sets a temporary breakpoint at `main()` (`thb main`).

When GDB's prompt shows up, run `continue` and the application stops at `main()`.

Now, let's set a breakpoint inside the loop where both threads print their messages:

```console
(gdb) hbreak main.c:55
(gdb) continue
```

Here's what happens:

```console
Thread 5 "thread_a" hit Breakpoint 2, hello_loop (
    my_name=my_name@entry=0x40010a48 <__func__.1> "thread_a_entry_point",
    my_sem=my_sem@entry=0x2f00bcc0 <thread_a_sem>, other_sem=other_sem@entry=0x2f00bcd0 <thread_b_sem>) at main.c:55
55              if (tname == NULL) {
```

Note that GDB tells us **which thread** hit the breakpoint: `thread_a`. Run `info threads` to check all of the application's threads:

```console
(gdb) info threads
  Id   Target Id                                                       Frame
  3    Thread 788588568 "thread_b" (Name: thread_b, prio:7,useropts:0) z_riscv_thread_start () at isr.S:1040
  4    Thread 788589160 "idle" (Name: idle, prio:15,useropts:1)        z_riscv_thread_start () at isr.S:1040
* 5    Thread 788588864 "thread_a" (Name: thread_a, prio:7,useropts:0) hello_loop (
    my_name=my_name@entry=0x40010a48 <__func__.1> "thread_a_entry_point",
    my_sem=my_sem@entry=0x2f00bcc0 <thread_a_sem>, other_sem=other_sem@entry=0x2f00bcd0 <thread_b_sem>) at main.c:55
```

Run `continue` again and, this time, `thread_b` is the one that hits the same breakpoint. That's Zephyr's scheduler at work!

The following recording shows the whole debug session:

{{< asciinema
  key="asciinema/gdb-session"
  idleTimeLimit="2"
  speed="1.5"
>}}

There are a couple of details worth noting about this session:

- `set filename-display basename` makes GDB show only the source file names, instead of their full paths.
- `thb main` stops at `kernel.h:81` instead of `main.c`: the first statement of `main()` is the inlined `k_thread_create()` syscall wrapper.

> [!NOTE]
> **Why `hbreak` instead of `break`?** For now, set breakpoints with `hbreak` (and `thb`, for temporary ones) when debugging Zephyr applications on Espressif SoCs. The number of hardware breakpoints is limited by the SoC (4 on the ESP32-S31), and breakpoints in flash beyond that number don't work yet on the RISC-V SoCs with PMP (see [zephyr#129187](https://github.com/zephyrproject-rtos/zephyr/pull/129187)).

The following table summarizes the GDB commands used in this article:

| Command | Description |
|---------|-------------|
| `continue` (`c`) | Resume the execution until the next breakpoint (or `Ctrl+C`) |
| `hbreak <location>` | Set a hardware breakpoint at a function or `file:line` |
| `thb <location>` | Set a temporary hardware breakpoint (removed after being hit) |
| `delete` | Delete all breakpoints |
| `info threads` | List the threads (requires `CONFIG_DEBUG_THREAD_INFO=y`) |
| `bt` | Show the backtrace of the current thread |
| `p <expression>` | Print the value of a variable or expression |
| `monitor <command>` | Run an OpenOCD command, such as `monitor reset halt` |
| `shell <command>` | Run a shell command without leaving GDB |
| `quit` | Detach from the target and quit GDB |

### Running the debug server only

`west debug` runs OpenOCD and GDB together. If you prefer to use another GDB client (for instance, the one integrated in your IDE), start only OpenOCD's GDB server with `west debugserver`:

```shell
west debugserver
```

Then, on a second terminal, connect the Zephyr SDK's GDB to it (port `3333`). Which GDB? The one that matches the SoC's architecture (`riscv64-zephyr-elf-gdb` for the ESP32-S31) from the Zephyr SDK that built the application. You don't need to look for it: the build system records its full path in the build directory's CMake cache, as `CMAKE_GDB`. Run the following commands from the workspace directory:

```shell
GDB=$(sed -n 's/^CMAKE_GDB:FILEPATH=//p' build/CMakeCache.txt)
$GDB -q build/zephyr/zephyr.elf -ex "target extended-remote :3333"
```

In this case, GDB doesn't run the initialization commands for you: reset and halt the SoC with `monitor reset halt`, discard GDB's stale register values with `maintenance flush register-cache` and, then, set the breakpoints you need.

The recording below shows `west debugserver` running on the first terminal:

{{< asciinema
  key="asciinema/debugserver-terminal-A"
  idleTimeLimit="2"
  speed="1.5"
>}}

And GDB connected to it, running on the second terminal:

{{< asciinema
  key="asciinema/debugserver-terminal-B"
  idleTimeLimit="2"
  speed="1.5"
>}}

Press `Ctrl+C` to stop the debug server when you're done. Note that `west` reports a `FATAL ERROR` when OpenOCD is interrupted: that's expected.

### Wrapping up the basics

Let's recap what we have done so far:

- `openocd-esp32` is installed by `west packages pip --install`, and Zephyr selects it automatically. No other software is required.
- Boards with a USB Serial/JTAG port (most of the boards based on newer SoCs) only need a USB cable for flashing and debugging.
- Build your application with `CONFIG_DEBUG_THREAD_INFO=y`, flash it with `west flash`, and start the debug session with `west debug`.
- Use hardware breakpoints (`hbreak` and `thb`) and check Zephyr's threads with `info threads` and `bt`.
- Use `west debugserver` to connect other GDB clients, such as IDEs.

## Going further: semihosting

JTAG is not only useful to stop the CPU and inspect it. **Semihosting** is a mechanism that allows the code running on the target to use the input/output facilities of the host computer running the debugger. The application executes a special sequence of instructions (on RISC-V, an `ebreak` surrounded by two "magic" instructions), which halts the CPU. OpenOCD detects it, performs the requested operation on the host (such as opening, reading, or writing a file), writes the result back to the target, and resumes the CPU.

In other words, **the application can access files on your computer** as if they were on the device. This is useful for:

- Reading large test datasets that don't fit in the flash.
- Writing logs or test results directly to the host.
- Loading code (or data) on demand, without reflashing the device.

Check Zephyr's [Semihosting Guide](https://docs.zephyrproject.org/latest/hardware/arch/semihost.html) for Zephyr's API and ESP-IDF's [Semihosting](https://docs.espressif.com/projects/esp-idf/en/v6.1.1/esp32s31/api-guides/jtag-debugging/semihosting.html) page for how OpenOCD handles it on Espressif SoCs.

There are a few things to keep in mind, though:

- **A debugger must be attached.** Without it, the semihosting instructions trigger a CPU exception: the application crashes with `ZEPHYR FATAL ERROR 0: CPU exception`.
- **Each semihosting call halts the CPU** for a round trip to the host (about 100 ms over USB Serial/JTAG). It's great for development and testing, but not a replacement for a real file system in production.
- **Paths are relative to OpenOCD's working directory**, which is the directory you run `west debug` from.
- At the time of writing, Zephyr's semihosting works with `openocd-esp32` on Espressif's **RISC-V** SoCs (such as the ESP32-C6 and the ESP32-S31). On Xtensa SoCs (ESP32, ESP32-S2, and ESP32-S3), Zephyr uses a different calling convention from the one expected by OpenOCD.

### Loading Zephyr extensions on demand

Zephyr's [Linkable Loadable Extensions](https://docs.zephyrproject.org/latest/services/llext/index.html) (LLEXT) subsystem loads code at runtime: an extension is built separately from the firmware, as an ELF file, and the firmware loads it into memory, links it against the symbols exported by the firmware (such as `printk()`), and calls its functions. LLEXT can load extensions from a buffer in memory, from a file system, or [from the host, using semihosting](https://docs.zephyrproject.org/latest/services/llext/load.html).

That's a powerful combination: the extension lives in a directory of your computer, and **the firmware reads it through JTAG whenever it loads the extension**. Change the extension, rebuild it (only the extension!), and the new code runs the next time the firmware loads it. No reflashing (and not even a reset) at all. Thinking further, the host directory works like a file system from which the board can load applications on demand :wink:

Let's create a small application, `llext-semihost`, in the Zephyr workspace:

```text
llext-semihost/
├── CMakeLists.txt
├── app.overlay
├── prj.conf
└── src/
    ├── hello_ext.c
    └── main.c
```

`CMakeLists.txt` builds the firmware from `main.c` and, separately, the extension from `hello_ext.c`, using `add_llext_target()`:

```cmake {title="llext-semihost/CMakeLists.txt"}
cmake_minimum_required(VERSION 3.20.0)
find_package(Zephyr REQUIRED HINTS $ENV{ZEPHYR_BASE})
project(llext_semihost)

target_sources(app PRIVATE src/main.c)

# Build the extension separately: it is not linked into the firmware
add_llext_target(hello_ext
  OUTPUT  ${PROJECT_BINARY_DIR}/llext/hello.llext
  SOURCES ${PROJECT_SOURCE_DIR}/src/hello_ext.c
)
add_dependencies(app hello_ext)
```

`prj.conf` enables LLEXT, semihosting, and the semihosting loader (and, as before, the thread information for the debugger):

```text {title="llext-semihost/prj.conf"}
CONFIG_LLEXT=y
CONFIG_LLEXT_HEAP_SIZE=64
CONFIG_SEMIHOST=y
CONFIG_LLEXT_SEMIHOST_LOADER=y
CONFIG_DEBUG_THREAD_INFO=y
```

`app.overlay` routes the console to the USB Serial/JTAG controller. This is optional, but it means that a single USB cable carries the console, the JTAG connection, and the file transfers:

```dts {title="llext-semihost/app.overlay"}
/* Console on the USB Serial/JTAG port: one cable for console, JTAG, and semihosting */
/ {
	chosen {
		zephyr,console = &usb_serial;
	};
};

&usb_serial {
	status = "okay";
};
```

The extension itself is just a function that prints a message. Note that it is exported with `EXPORT_SYMBOL()`, so the firmware can find it after loading the extension:

```c {title="llext-semihost/src/hello_ext.c"}
#include <zephyr/llext/symbol.h>
#include <zephyr/sys/printk.h>

void hello_entry(void *user_data)
{
	ARG_UNUSED(user_data);

	printk("Hello from an extension loaded over semihosting!\n");
}
EXPORT_SYMBOL(hello_entry);
```

The firmware creates a semihosting loader for `llext/hello.llext` (relative to OpenOCD's working directory). Then, every 5 seconds, it loads the extension, looks up `hello_entry()`, calls it with `llext_bootstrap()`, and unloads the extension. Thus, each iteration reads the extension from the host again:

```c {title="llext-semihost/src/main.c"}
#include <zephyr/kernel.h>
#include <zephyr/llext/llext.h>
#include <zephyr/llext/semihost_loader.h>

int main(void)
{
	struct llext_semihost_loader sh = LLEXT_SEMIHOST_LOADER("llext/hello.llext");
	struct llext_load_param ldr_parm = LLEXT_LOAD_PARAM_DEFAULT;
	llext_entry_fn_t hello;
	struct llext *ext;
	int ret;

	while (true) {
		printk("Loading the extension from the host...\n");
		ext = NULL;
		ret = llext_load(&sh.loader, "hello", &ext, &ldr_parm);
		if (ret != 0) {
			printk("Failed to load the extension: %d\n", ret);
		} else {
			hello = (llext_entry_fn_t)llext_find_sym(&ext->exp_tab, "hello_entry");
			if (hello != NULL) {
				llext_bootstrap(ext, hello, NULL);
			}
			llext_unload(&ext);
		}

		k_sleep(K_SECONDS(5));
	}

	return 0;
}
```

Build the application and flash it:

```shell
west build -p -b esp32s31_function_coreboard/esp32s31/hpcore -d build-llext llext-semihost
west flash -d build-llext
```

The build generates both the firmware and the extension (`build-llext/llext/hello.llext`, about 1 KB). The extension is **not** flashed: it stays on your computer.

Now, open the console on a terminal (the USB Serial/JTAG port is `/dev/ttyACM0` on Linux):

```shell
python -m serial.tools.miniterm /dev/ttyACM0 115200
```

Note that we use `miniterm` instead of `west espressif monitor` here: the latter resets the board when it opens the serial port, which would disturb the debug session.

On a second terminal, start the debug session **from the build directory**, so `llext/hello.llext` is found relative to OpenOCD's working directory, and run `continue` twice (the first one stops at `main()`):

```shell
cd build-llext
west debug
```

The firmware loads the extension from the host and runs it every 5 seconds: check the console! Then, press `Ctrl+C` to halt the SoC and get GDB's prompt back. Without leaving GDB, change the extension's message, rebuild only the extension, and resume the execution:

```console
(gdb) shell sed -i 's/semihosting!/semihosting, v2!/' ../llext-semihost/src/hello_ext.c
(gdb) shell rm llext/hello_ext_debug.elf && west build -t hello_ext
(gdb) continue
```

Note that the SoC stays halted while the extension is rebuilt, so it never reads a partially written file.

> [!NOTE]
> At the time of writing, rebuilding an extension doesn't regenerate its `.llext` file: the `<name>_debug.elf` intermediate file is not rebuilt when the extension's sources change. Removing `llext/hello_ext_debug.elf` before running `west build -t hello_ext` works around it.

The following recordings show both terminals. The board reboots a few times while the debug session starts (OpenOCD and GDB reset the SoC). Then, the console shows the original message and, after the extension is rebuilt, the new one, without any reboot in between:

{{< asciinema
  key="asciinema/llext-semihost-console"
  idleTimeLimit="2"
  speed="1.5"
>}}

And the debug session, where the extension is changed and rebuilt:

{{< asciinema
  key="asciinema/llext-semihost-gdb"
  idleTimeLimit="2"
  speed="1.5"
>}}

Here we are! The firmware wasn't touched, and the board wasn't even reset: only the extension was rebuilt and read again from the host. Note that the loader uses the LLEXT heap (`CONFIG_LLEXT_HEAP_SIZE`, in KB), which must be large enough for the extension. This example was tested on the ESP32-S31, and the same approach applies to the ESP32-C5, ESP32-C6, ESP32-C61, ESP32-H2, and ESP32-P4.

## Conclusion

Debugging used to start with a scavenger hunt: which OpenOCD build, which version, which configuration files. With `openocd-esp32` shipped as a Python package and selected by Zephyr's build system, JTAG debugging on Espressif SoCs is now part of the regular Zephyr workflow: `west flash`, `west debug`, and you are inspecting your application's threads. On boards with a USB Serial/JTAG port, all it takes is a USB cable.

JTAG and GDB are not only about stopping the CPU when something goes wrong. Thread awareness shows what Zephyr's scheduler is doing, and semihosting turns the debugger into a bridge to the host computer. As we have seen with LLEXT, that's enough to build and test code on the actual hardware without reflashing it. That's why a debugger is one of the most useful tools of an embedded developer: it shortens the feedback loop between writing the code and seeing it running on the device.

*Happy debugging!*

## Useful links

- [Zephyr: OpenOCD Debugging (Espressif)](https://docs.zephyrproject.org/latest/boards/espressif/common/openocd-debugging.html)
- [Zephyr: ESP32-S31-Function-CoreBoard-1 board documentation](https://docs.zephyrproject.org/latest/boards/espressif/esp32s31_function_coreboard/doc/index.html)
- [Zephyr: Semihosting Guide](https://docs.zephyrproject.org/latest/hardware/arch/semihost.html)
- [Zephyr: Linkable Loadable Extensions (LLEXT)](https://docs.zephyrproject.org/latest/services/llext/index.html)
- [zephyrproject-rtos/zephyr#128229: use OpenOCD from the openocd-esp32 package](https://github.com/zephyrproject-rtos/zephyr/pull/128229)
- [openocd-esp32 on GitHub](https://github.com/espressif/openocd-esp32)
- [ESP-IDF: JTAG Debugging (ESP32-S31)](https://docs.espressif.com/projects/esp-idf/en/v6.1.1/esp32s31/api-guides/jtag-debugging/index.html)
- [ESP-IDF: Semihosting (ESP32-S31)](https://docs.espressif.com/projects/esp-idf/en/v6.1.1/esp32s31/api-guides/jtag-debugging/semihosting.html)
- [ESP-Prog User Guide](https://docs.espressif.com/projects/esp-dev-kits/en/latest/other/esp-prog/user_guide.html)
- [Run Zephyr on ESP32 with QEMU: no board required](../09/zephyr-espressif-qemu-hello-world/)
