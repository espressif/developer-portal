---
title: "PHP on ESP32: create your first project"
date: "2027-01-08"
summary: "This article shows how to run PHP code on an ESP32-S3 with php-baremetal. You will learn what each phpbm command does and how a project is organized, then create, build and flash your first PHP firmware and add a hardware extension to blink an LED."
authors:
  - "gianfrancesco-aurecchia"
tags:
  - ESP32-S3
  - ESP32-P4
  - PHP
  - Beginner
  - Tutorial
---

## Introduction

[php-baremetal](https://github.com/php-baremetal) runs the official PHP interpreter on microcontrollers. It is not a subset of the language or a transpiler: the Zend engine from [php.net](https://www.php.net/) is cross-compiled for the chip and runs your script the same way it would on a server. Classes, enums, closures, exceptions, JSON, PCRE and the rest of the standard library work as you know them.

On Espressif chips, PHP runs on top of ESP-IDF and FreeRTOS, and the PHP heap lives in external PSRAM. For this reason, you need a chip with **at least 2 MB of PSRAM**, such as the ESP32-S3 or the ESP32-P4.

In this article, you will:

- Install the tools
- Learn what each `phpbm` command does
- Create, build and flash your first PHP project
- Add a hardware extension and blink an LED

## Prerequisites

Hardware:

- An ESP32-S3 board with PSRAM. This article uses the [ESP32-S3-DevKitC-1](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32s3/esp32-s3-devkitc-1/index.html) N8R8 (8 MB flash, 8 MB PSRAM), but any ESP32-S3 board with PSRAM works.
- A USB cable that carries data, not just power
- For the last section: an LED and a resistor of about 330 ohm

Software on your computer (Linux, macOS or Windows):

- PHP 8.4 or later, with the `fileinfo` extension
- [Composer](https://getcomposer.org/) 2
- `git`
- Python 3.10 or later, used by the ESP-IDF installer

You don't need to install ESP-IDF yourself: phpbm installs and drives it for you.

{{< alert icon="circle-info" >}}
**No board at hand?** The [php-baremetal simulator](https://sim.php-baremetal.com/) runs PHP firmware on an emulated ESP32-S3 in your browser. You can edit `index.php` and `composer.json`, run the [examples](https://sim.php-baremetal.com/examples) and watch LEDs and the serial console react, without installing anything. The simulator is a fork of [Velxio](https://github.com/davidmonterocrespo24/velxio), the open-source board emulator by David Montero Crespo, released under the AGPLv3; the source of the fork is available at [php-baremetal/php-baremetal-sim](https://github.com/php-baremetal/php-baremetal-sim).
{{< /alert >}}

## How it works

Four parts work together:

| Part | Where it runs | What it does |
|---|---|---|
| **phpbm** | Your computer | The command-line tool: creates projects, builds, flashes and monitors |
| **SDK** | Your computer | Everything specific to a chip family. For Espressif chips, it's the `esp32` SDK: board definitions, the PHP sources and patches, and the build logic on top of ESP-IDF |
| **conductor** | Inside Composer | A Composer plugin that resolves the project's packages and tells phpbm what to build |
| **Packages** | In your firmware | Extensions and drivers, such as GPIO, I2C, Wi-Fi or a display, installed with `composer require` |

A php-baremetal project is a regular Composer project. The firmware's PHP version, its board and its features are all described in `composer.json`, and you add hardware support the same way you add a library to a web application.

The following diagram shows how your project becomes a firmware running on the board:

```mermaid
flowchart LR
    subgraph PROJECT[Your project]
        CJ[composer.json<br/>board, runtime, PHP version]
        SRC[project-src/index.php<br/>your PHP code]
    end
    REG[(php-baremetal<br/>registry)]
    CJ -->|composer install / require| COND[conductor]
    REG -->|extensions and drivers| COND
    COND -->|.phpbm/manifest.json| PHPBM[phpbm]
    SRC --> PHPBM
    SDK[esp32 SDK<br/>boards, PHP sources, patches] --> PHPBM
    PHPBM -->|phpbm build| IDF[ESP-IDF]
    IDF -->|firmware| BOARD[ESP32-S3<br/>PHP engine + your code]
    PHPBM -.->|phpbm flash / monitor| BOARD
```

1. Composer reads `composer.json` and installs the packages from the php-baremetal registry. While it does so, the conductor writes `.phpbm/manifest.json` with everything the firmware needs.
2. `phpbm build` combines the manifest, your PHP code and the SDK, then compiles the firmware with ESP-IDF.
3. `phpbm flash` writes the firmware to the board, and `phpbm monitor` shows its serial console.

## Install the tools

These steps are done once per computer.

### Install phpbm and the conductor

```sh
composer global require php-baremetal/phpbm php-baremetal/conductor
```

When Composer asks whether to allow the `php-baremetal/conductor` plugin, answer yes. The conductor must be installed globally because it needs to be active while Composer resolves the packages of a project.

Make sure that Composer's global `vendor/bin` directory is on your `PATH`. The following command prints it:

```sh
composer global config bin-dir --absolute
```

Then check the installation:

```sh
phpbm --version
```

{{< alert icon="circle-info" >}}
phpbm is also published as a single PHAR file with a `SHA256SUMS` file on its [releases page](https://github.com/php-baremetal/phpbm/releases). If you use the PHAR, you still need to install the conductor with `composer global require php-baremetal/conductor`.
{{< /alert >}}

### Install the ESP32 SDK

```sh
phpbm sdk:install esp32
```

phpbm downloads the newest release of the `esp32` SDK, verifies its SHA-256 checksum and unpacks it into `~/.phpbm/sdks/esp32/<version>`. Run `phpbm sdk:list` to see the installed SDKs.

## The phpbm commands

Before you create the project, here is an overview of the commands you will use. Run `phpbm help <command>` to see all the options of a command.

| Command | What it does |
|---|---|
| `phpbm init [dir]` | Creates a new project: `composer.json`, `project-src/index.php` and `.gitignore` |
| `phpbm discover` | Lists the serial ports, the chip connected to each one and the boards that match it |
| `phpbm toolchain:install` | Installs the toolchain of the project's SDK. For `esp32`, it's ESP-IDF |
| `phpbm build` | Builds the firmware of the project in the current folder. Add `--clean` to rebuild from scratch |
| `phpbm flash` | Builds the firmware if needed, checks the connected chip and flashes the board |
| `phpbm monitor` | Opens the serial console of the board |
| `phpbm board` | Changes the board of the project, or adds and removes its features |
| `phpbm sdk:update` | Moves the project to the newest SDK version allowed by its constraint |
| `phpbm self-update` | Updates phpbm to the latest release |

Most of the time, you will only need `phpbm flash` and `phpbm monitor`: the first one rebuilds only what changed.

## Connect the board

Connect the board to your computer. The ESP32-S3-DevKitC-1 has two USB ports: use the one labeled **USB**, which is connected to the chip's native USB. php-baremetal sends the serial console to the native USB, so on the **UART** port you would not see the output of your scripts.

Check that phpbm can see the board:

```sh
phpbm discover
```

For each serial port, phpbm prints the chip and the SDK boards built on that chip:

```text
/dev/ttyACM0  USB JTAG/serial debug unit
  chip    ESP32-S3 (revision v0.2)
  flash   8MB
  mac     xx:xx:xx:xx:xx:xx
  radio   WiFi, BLE
  sdk     esp32 2.0.0
  board   espressif-esp32-s3-devkitc-1-n8r8  Espressif ESP32-S3-DevKitC-1 (N8R8)
  board   generic-esp32s3-octal  ESP32-S3 (octal PSRAM, generic)
  ...
```

The chip alone cannot tell which board it is mounted on, so pick the board ID whose name and flash size match the board you have. If your board is not in the list, use a generic board with the same PSRAM type: `generic-esp32s3-quad` or `generic-esp32s3-octal`.

{{< alert icon="circle-info" >}}
**Permission denied on Linux?** Your user needs access to the serial port. Run `sudo usermod -aG dialout $USER`, then log out and log in again.
{{< /alert >}}

## Create the project

Create a project called `hello-php`:

```sh
phpbm init hello-php
```

`phpbm init` asks you for four things:

- **SDK**: `esp32`
- **Board**: the board ID that you found with `phpbm discover`, for example `espressif-esp32-s3-devkitc-1-n8r8`
- **Runtime**: how your PHP code runs. Choose `init-loop`, described in [The init-loop runtime](#the-init-loop-runtime).
- **Storage**: where your PHP code is stored. Choose `embedded`, which packs the code into the firmware image in flash.

phpbm only offers the runtimes and storages that the chosen board supports. You can also give the answers as options:

```sh
phpbm init hello-php --sdk=esp32 --board=espressif-esp32-s3-devkitc-1-n8r8 --runtime=init-loop --storage=embedded
```

Then enter the project folder:

```sh
cd hello-php
```

### What is inside

```text
hello-php/
├── composer.json        the project description
├── .gitignore
└── project-src/
    └── index.php        your PHP code
```

Open `composer.json`:

```json
{
  "name": "local/hello-php",
  "description": "php-baremetal firmware",
  "type": "project",
  "repositories": [
    { "type": "composer", "url": "https://repository.php-baremetal.com", "canonical": true }
  ],
  "require": {
    "php-baremetal/conductor": "^1.0"
  },
  "config": {
    "platform": { "php": "8.6.0" },
    "allow-plugins": { "php-baremetal/conductor": true }
  },
  "extra": {
    "baremetal": {
      "sdk": "esp32@^2.0",
      "board": "espressif-esp32-s3-devkitc-1-n8r8",
      "runtime": "init-loop",
      "storage": "embedded"
    }
  }
}
```

The important keys are:

- `repositories`: the [php-baremetal registry](https://repository.php-baremetal.com), which hosts the extensions and drivers
- `config.platform.php`: the PHP version built into the firmware. By default, `phpbm init` picks the newest version that the SDK ships.
- `extra.baremetal`: the input for the SDK
  - `sdk`: the SDK name and its version constraint
  - `board`: the board definition
  - `runtime` and `storage`: the answers you gave to `phpbm init`

### Install the packages

Run Composer once to install the conductor:

```sh
composer install
```

The conductor writes `.phpbm/manifest.json`, which describes everything the firmware needs. All the other phpbm commands read this file.

### Install the toolchain

```sh
phpbm toolchain:install
```

This command installs ESP-IDF, the official Espressif development framework, in `~/.phpbm/toolchains/esp32`. It runs inside a project because it installs the toolchain version that the project's SDK requires. It's a one-time download of about 6 GB, shared by all the projects on your computer.

{{< alert icon="mug-hot" >}}
**This step takes a while.** Start it now and read the next section while it runs.
{{< /alert >}}

## Write the script

`phpbm init` created `project-src/index.php`, which prints a greeting. Replace its content with:

```php
<?php
enum Unit: string {
    case Celsius = 'C';
    case Fahrenheit = 'F';
}

function convert(float $value, Unit $to): float {
    return match ($to) {
        Unit::Celsius    => ($value - 32) * 5 / 9,
        Unit::Fahrenheit => $value * 9 / 5 + 32,
    };
}

echo "Hello from PHP " . PHP_VERSION . "!\n";
echo json_encode([
    'celsius'    => 21.5,
    'fahrenheit' => round(convert(21.5, Unit::Fahrenheit), 1),
]) . "\n";
```

There is nothing special about this code: it is plain PHP, and it prints the same output on your computer if you run it with `php project-src/index.php`.

### The init-loop runtime

With the `init-loop` runtime, the program runs as follows:

1. The whole script runs once, from top to bottom.
2. If the script defines a `loop()` function, the runtime calls `setup()` once, if defined.
3. Then the runtime calls `loop($tick)` forever. `$tick` starts at 0 and grows by one on every call.

The script above has no `loop()` function, so it runs once and ends. Afterwards, the board restarts and runs it again.

This model is similar to Arduino sketches. The `esp32` SDK offers two more runtimes: `web-server`, which runs your script for each HTTP request like PHP behind a web server, and `event-driven`, where your script registers listeners and a reactor calls them when events occur.

## Build, flash and monitor

Flash the board:

```sh
phpbm flash
```

`phpbm flash` builds the firmware if needed, checks that the connected chip matches the board in `composer.json`, and writes the firmware. The first build compiles the PHP engine and ESP-IDF, so it takes a few minutes. Later builds only compile what changed.

The first command that needs the SDK also writes `phpbm.lock` with the SDK version and its checksum. Commit this file with your project, so that every build uses exactly the same SDK.

Open the serial console:

```sh
phpbm monitor
```

After the boot log, the firmware prints a line with the project, the PHP version, the board and the ESP-IDF version, followed by the output of your script:

```text
hello-php 0.0.0: PHP 8.6.0 on Espressif ESP32-S3-DevKitC-1 (N8R8) (esp32s3), ESP-IDF v6.1.1, memory_limit 5120 KB, core 1
phpbm: PSRAM free after start 1241 KB (largest 1216 KB)
--- /app/index.php (init-loop) ---
Hello from PHP 8.6.0!
{"celsius":21.5,"fahrenheit":70.7}
--- end ---
phpbm: restarti
```

To leave the monitor, press `Ctrl+]`.

{{< alert icon="circle-info" >}}
**The board doesn't respond?** Hold the **BOOT** button, press and release **RESET**, then release **BOOT**. The chip now waits in download mode. Run `phpbm flash` again.
{{< /alert >}}

## Add a loop

Now make the program run forever. Add a `loop()` function at the end of `project-src/index.php`:

```php
function loop(int $tick): void {
    printf("tick %d, memory %d KB\n", $tick, memory_get_usage() / 1024);
}
```

Then set the time between two calls of `loop()` in `composer.json`, with the `loop-interval` option in milliseconds:

```json
"extra": {
  "baremetal": {
    "sdk": "esp32@^2.0",
    "board": "espressif-esp32-s3-devkitc-1-n8r8",
    "runtime": "init-loop",
    "storage": "embedded",
    "options": { "loop-interval": 1000 }
  }
}
```

Flash and monitor again:

```sh
phpbm flash && phpbm monitor
```

With `embedded` storage, the PHP code is part of the firmware, so every change needs a new `phpbm flash`. The console now prints a new line every second. Between two calls, the PHP engine keeps running, so functions, globals and static variables keep their values.

## Blink an LED

PHP functions that talk to the hardware come from extensions, which you install as Composer packages. To blink an LED, you need two of them:

- `php-baremetal/ext-gpio`: `gpio_mode()` and `gpio_write()`
- `php-baremetal/ext-sys`: `delay()` and other system functions

Connect an LED with a resistor of about 330 ohm between GPIO2 and GND:

{{< figure
    default=true
    src="img/led-wiring.webp"
    alt="Wiring diagram: on the ESP32-S3-DevKitC-1, GPIO2 goes through a 330 ohm resistor to the anode (long leg) of an LED; the cathode (short leg) goes to a GND pin of the board"
    caption="The LED and its resistor between GPIO2 and GND. The long leg of the LED goes toward GPIO2."
    >}}

Then install the extensions:

```sh
composer require php-baremetal/ext-gpio php-baremetal/ext-sys
```

The conductor installs the packages and updates `.phpbm/manifest.json`, so the next build includes them in the firmware.

Replace the content of `project-src/index.php` with:

```php
<?php
const LED = 2;

function setup(): void {
    gpio_mode(LED, GPIO_OUTPUT);
    echo "blinking the LED on GPIO " . LED . "\n";
}

function loop(int $tick): void {
    gpio_write(LED, $tick % 2);
    delay(500);
}
```

This time, the script calls `delay()` inside `loop()`, so you can remove the `loop-interval` option from `composer.json`. Flash the board:

```sh
phpbm flash && phpbm monitor
```

The LED turns on and off every half second.

The [php-baremetal registry](https://repository.php-baremetal.com) lists all the available packages, such as I2C, SPI, Wi-Fi, HTTP, addressable LEDs and displays, with the API of each extension.

## Conclusion

In this article, you have:

- Installed phpbm, the conductor, the `esp32` SDK and ESP-IDF
- Learned what each phpbm command does
- Created a PHP project and seen how `composer.json` describes the firmware
- Built and flashed PHP code to an ESP32-S3, and added hardware extensions with Composer

From here, you can try the `web-server` runtime to serve web pages from the board, or the `event-driven` runtime to react to buttons and timers.

## Further reading

- [phpbm documentation](https://www.php-baremetal.com/documentation/phpbm)
- [php-esp32-sdk](https://github.com/php-baremetal/php-esp32-sdk)
- [php-baremetal registry](https://repository.php-baremetal.com)
- [php-baremetal simulator](https://sim.php-baremetal.com/), based on [Velxio](https://github.com/davidmonterocrespo24/velxio) by David Montero Crespo
- [ESP32-S3-DevKitC-1 user guide](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32s3/esp32-s3-devkitc-1/index.html)
