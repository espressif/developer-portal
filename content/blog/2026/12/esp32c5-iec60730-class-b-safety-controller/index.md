---
title: "Building an IEC 60730 Class B safety controller on ESP32-C5"
date: 2026-12-15
showAuthor: false
authors:
  - lucas-tamborrino
showTableOfContents: true
summary: "Learn how to build an IEC 60730-1 Class B industrial safety controller on the ESP32-C5 using ESP-BIST, isolating real-time safety control loops from Wi-Fi 6, ESP-GSP touch HMI, and cloud telemetry."
tags:
  - ESP32-C5
  - ESP-BIST
  - IEC-60730
  - Safety
  - LP-Core
  - ESP-RainMaker
  - ESP-GSP
---

Modern connected appliances, HVAC controllers, and environmental safety monitors combine remote control, cloud reporting, and rich touchscreen interfaces. These features rely on substantial software stacks for wireless connectivity, secure communications, messaging, and graphics.

At the same time, these devices must prevent faults from causing hazards such as overheating or unsafe motor operation. For products subject to [IEC 60730-1 Annex H (Class B)](https://webstore.iec.ch/en/publication/66089) requirements, diagnostic checks of CPU registers, memory, and safety-relevant peripherals help detect faults that could compromise safe operation.

Traditionally, manufacturers solved this dilemma by adding a dedicated external safety microcontroller to run self-tests and supervise the main application processor.

In this article, we show how to simplify this two-chip design by bringing application processing and safety monitoring together on a single ESP32-C5 SoC, using Espressif’s [ESP-BIST](https://github.com/espressif/esp-bist) library. The SoC's Low-Power (LP) core serves as an internal bare-metal safety supervisor, while the High-Performance (HP) core runs FreeRTOS, touch graphics, and cloud connectivity. This division separates safety checks from application workloads, with Freedom From Interference (FFI) as a design objective. Where greater hardware independence is needed, an external watchdog can complement the on-chip supervisor without adding a second full microcontroller.

We demonstrate this architecture with an end-to-end reference implementation on the [ESP-SensairShuttle](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32c5/esp-sensairshuttle/user_guide_v1.0.html) evaluation board, combining an environmental sensor with a fail-safe relay actuator.

> [!NOTE] ESP-BIST status and certification
> The formal IEC 60730-1 Class B software certificate for [espressif/esp-bist](https://github.com/espressif/esp-bist) covers the standalone bare-metal Software Test Library (STL) baseline established in **v1.1.0**.
>
> The **Host Diagnostics (HD)** OS-integration framework demonstrated in this article provides architectural host supervision building on this foundation; it is an architectural supervision framework, not a certified safety OS kernel. In functional safety workflows, end-product certification is performed at the system level by the appliance manufacturer. Espressif assists this process by providing certified STL test routines, safety documentation, and diagnostic coverage evidence to streamline end-product compliance.

> [!TIP] Reference implementation
> All source code, board configuration, and test scenarios referenced in this article are available in the [esp-co2-safety-demo](https://github.com/LucasTambor/esp-co2-safety-demo) repository.

This article is structured across six key areas:
1. **The asymmetric safety architecture**: System partitioning between the LP supervisor and HP application core.
2. **Implementing IEC 60730-1 Table H.1 tests**: Mapping mandatory diagnostic tests across CPU, memory, and peripheral hardware.
3. **Host Diagnostics architecture for integrated OS**: Communication protocol and non-destructive RAM test mechanisms.
4. **System design features for Freedom From Interference (FFI)**: Hardware isolation, memory protection, and non-blocking sensing.
5. **Application state machine and fail-safe actuation**: Fail-closed relay operation and interactive fault injection.
6. **Build, flash, and reproduction guide**: Bill of materials, firmware build instructions, and expected runtime telemetry.

## 1. The asymmetric safety architecture

The ESP32-C5 features two independent RISC-V processors integrated into a single chip:
- **Low-Power Core (LP-Core)**: A 32-bit RISC-V processor clocked up to 48 MHz (running at 20 MHz by default) with 16 KB of dedicated LP SRAM.
- **High-Performance Core (HP-Core)**: A 32-bit RISC-V processor clocked up to 240 MHz (160 MHz in this demo) with 384 KB of HP SRAM and external PSRAM support, running FreeRTOS.

Rather than treating the LP-Core merely as a sleep-mode wake-up timer, we deploy it as an internal software **Safety Supervisor** over the Quality Managed (QM) host. In functional safety terminology, "Quality Managed" denotes standard, non-safety software—such as FreeRTOS, Wi-Fi 6 networking stacks, and GUI graphics—operating without safety certification.

```mermaid
flowchart TB
    subgraph SoC [ESP32-C5 SoC on ESP-SensairShuttle]
        subgraph LPCore [LP-Core RISC-V Safety Supervisor]
            LPBIST[Post-Boot and Runtime LP BIST]
            LPCOMP[Host Diagnostics Companion]
            LPWDT[LP Watchdog Timer 250ms]
            LPBIST --> LPCOMP
            LPCOMP -->|"Feeds only when LP and HP healthy"| LPWDT
        end

        subgraph HPCore [HP-Core RISC-V 160MHz FreeRTOS]
            HDA[Host Diagnostic Agent Priority 24]
            CTRL[Application Controller Priority 10]
            RELAY[Fail-Safe Relay GPIO4]
            BME[BME690 Environmental Sensor I2C]
            HMI[Industrial HMI 240x284 LCD]
            IIOT[ESP RainMaker Cloud Wi-Fi 6]

            CTRL -->|Checkpoints| HDA
            HDA -->|Read-Only Telemetry| CTRL
            CTRL -->|Command and Pad Readback| RELAY
            BME -->|eCO2 and Plausibility| CTRL
            CTRL -->|app_telemetry_t| HMI
            CTRL -->|app_telemetry_t| IIOT
        end

        LPCOMP <-->|"LP Mailbox 4-Word Frames"| HDA
    end
```

### Domain roles and separation of concerns

Our architecture establishes strict safety boundaries across four software layers:

1. **Safety Supervisor**:
   - Implemented by the **Host Diagnostics Companion** firmware from `esp-bist`, running bare-metal in dedicated LP SRAM on the Low-Power Core (LP-Core).
   - Executes Class B self-tests on its own CPU and memory.
   - Schedules audits on the HP-Core, sends keyed Question-and-Answer (Q&A) challenges, and verifies periodic alive checkpoints.
   - Exclusively controls the hardware **LP Watchdog Timer (LP WDT)**. If any self-test fails or a checkpoint deadline is missed, it stops feeding the LP WDT, triggering an immediate hardware reset.
2. **Diagnostic Agent**:
   - Implemented by the **Host Diagnostic Agent** (HDA), a high-priority background worker task inside `esp-bist` running under FreeRTOS on the High-Performance Core (HP-Core).
   - Responds to companion Q&A challenges within 25 ms, executes companion-triggered CPU/CSR/RAM audits, and flushes checkpoints emitted by the application.
3. **Supervised Application Controller**:
   - Runs the process control loop in [`main/app_controller.c`](https://github.com/LucasTambor/esp-co2-safety-demo/blob/main/main/app_controller.c).
   - Reads environmental data, evaluates sensor plausibility, checks output pad electrical state, and verifies inverted shadow data in RAM.
   - Signals `bist_hd_checkpoint_reached()` **only when all safety checks pass**. If any sensor or actuator discrepancy occurs, it withholds checkpoints to allow the supervisor to trip.
4. **Non-Interfering QM Observers (HMI & Cloud)**:
   - Renders a 3-screen touch interface on a 1.83" ST7789P3 LCD using [ESP-GSP](https://components.espressif.com/components/espressif/esp-gsp) ([`main/ui_dashboard.c`](https://github.com/LucasTambor/esp-co2-safety-demo/blob/main/main/ui_dashboard.c)).
   - Publishes telemetry to the ESP RainMaker cloud over Wi-Fi 6 ([`main/iiot_rainmaker.c`](https://github.com/LucasTambor/esp-co2-safety-demo/blob/main/main/iiot_rainmaker.c)).
   - These components are Quality Managed (QM); their buffers reside in external PSRAM, preventing them from corrupting internal SRAM or delaying safety checkpoints.

### Inter-core communication: Mailbox protocol

The two cores communicate through a shared mailbox in memory. To keep messages reliable and easy to validate, every message uses a simple 4-word (16-byte) format:

| Word | Field | Purpose |
| :--- | :--- | :--- |
| **Word 0** | Header | Specifies the message type (challenge, answer, test request, or status) and the test ID. |
| **Word 1** | Sequence Counter | Increments with each message to detect lost, duplicate, or out-of-order packets. |
| **Word 2** | Payload | Carries the actual data: challenge values, computed answers, test results, or alive checkpoints. |
| **Word 3** | Deadline | Sets the response time limit before the supervisor declares a timeout fault. |

At startup, the main core sends a single `AGENT_READY` handshake word to signal that it has booted and is ready for supervision.

## 2. Implementing IEC 60730-1 Table H.1 tests

**IEC 60730-1 Annex H, Table H.1** specifies mandatory diagnostic measures for Class B control software. The table below outlines how each hardware component, when supported, is supervised in this architecture:

| Component Under Test | Fault Detected | Normative Measure | Clause | Implementation in Demo |
| :--- | :--- | :--- | :--- | :--- |
| **1.1 CPU Registers** | Stuck-at bit fault | Periodic static test | H.2.16.5 | `bist_cpu_regs_test()` runs on LP; `BIST_HD_AUDIT_CPU` audits HP registers |
| **1.1 CPU CSRs** | Stuck-at bit fault | Periodic static test | H.2.16.5 | `bist_cpu_csr_regs_test()` checks `mepc`, `mcause`, `mstatus`, `mtvec` |
| **1.3 Program Counter** | Frozen PC or task hang | Logical & time-slot monitoring | H.2.18.10.4 | Keyed Q&A challenge and monotonic checkpoint counter (`bist_hd_checkpoint_reached`) |
| **2 Interrupt Handling** | No IRQ or interrupt storm | Time-slot budget monitoring | H.2.18.10.4 | Companion measures `BIST_HD_AUDIT_IRQ_LATENCY` (budget ≤ 25 ms) |
| **3 Clock** | Frequency drift or dead oscillator | Frequency monitoring | H.2.18.10.1 | Not supported by Host Diagnostics |
| **4.1 Invariable Memory** | LP companion image corruption | Modified checksum / CRC | H.2.19.3.1 | Post-build IEEE 802.3 CRC-32 of the LP image (HP application image not covered) |
| **4.2 Variable Memory (RAM)** | Stuck-at faults (DC faults) | Periodic static memory test | H.2.19.6 | LP: March-X (post-boot) / March-A (runtime); HP: 3-pass March-A (`w0, r0/w1, r1`) with backup and restore |
| **4.2 Stack Boundary** | Stack overflow / overrun | Canary pattern monitoring | H.2.19.6 | Boundary word (`0xDEADBEEF`) placed by `bist_cpu_stack_overflow_init()` and checked cyclically |
| **4.2 Safety Variables** | Memory cell soft error | Complementary redundancy | H.2.19.4.2 | Safety states maintain bitwise-inverted shadow copies (`~val`) in `.dram0.bss` verified every cycle |
| **7.1 Digital I/O** | Pin shorted to VDD or GND | Output pad readback | H.2.18.12 | Output pin configured as `GPIO_MODE_INPUT_OUTPUT`; readback checked against command |
| **7.1 Actuator Drive** | GPIO output stage stuck ON | Periodic test pattern | H.2.16.7 | In-flight 15 µs dark-pulse test executed periodically while relay is energized |
| **7.2 Analog Sensor (I2C)** | Frozen reading, drift, heater failure | Plausibility & timeout checks | H.2.18.13 | BME690 heater stability check, physical range validation, spike re-verification, and BSEC3 baseline freeze above warning |

## 3. Host Diagnostics (HD) architecture for integrated OS

In `esp-bist v1.1.0`, tests operate in standalone bare-metal environments: the CPU halts other work, executes the test routines, and proceeds.

However, in an embedded system running a full operating system (FreeRTOS under ESP-IDF or Zephyr RTOS), safety diagnostics cannot assume the CPU is idle. Tasks are preempting, interrupts are firing, and network packets are arriving via Direct Memory Access (DMA).

**Host Diagnostics (HD)** extends the `v1.1.0` standalone baseline into a bidirectional supervision framework between the bare-metal LP supervisor and the QM host OS.

> [!IMPORTANT]
> Host Diagnostics is a software collaboration framework for Quality Managed host operating systems, not a certified Safety OS kernel.

```mermaid
sequenceDiagram
    autonumber
    participant LP as LP Safety Companion (ULP)
    participant HDA as Host Diagnostic Agent (Priority 24)
    participant App as Application Task (Priority 10)

    Note over LP,HDA: One-Shot Startup Handshake
    HDA->>LP: AGENT_READY (0xCAFECAFE)
    LP-->>HDA: LP_STATUS (Post-Boot BIST Bitmask)
    HDA->>App: Forward Status via Platform Queue

    Note over LP,App: Runtime Periodic Supervision Loop
    App->>HDA: bist_hd_checkpoint_reached()
    LP->>HDA: CHALLENGE (Sequence N, Random Seed)
    HDA->>LP: CHECKPOINT (Flushes Pending App Checkpoint)
    HDA->>LP: ANSWER (Keyed CRC-32 Response)
    LP->>LP: Feed LP Watchdog Timer (250 ms)

    opt Periodic Hardware Audit
        LP->>HDA: DIAG_REQ (BIST_HD_AUDIT_RAM)
        Note over HDA: Quiesce DMA, Switch to Safe Stack, Run March-A
        HDA->>LP: DIAG_RSP (Status PASS, Elapsed Time)
    end
```

### Phase 1: One-shot startup handshake (AGENT_READY and LP_STATUS)
When the application starts, it invokes `bist_hd_agent_start()`:
1. **Queue Creation**: Allocates an OS message queue to receive asynchronous LP status bitmasks.
2. **Mailbox Drain**: Flushes stale frames leftover from previous warm restarts so old messages do not corrupt state.
3. **Ready Handshake**: Emits the magic word across the LP mailbox.
4. **Worker Spawn**: Spawns the dedicated agent task at high priority.
5. **Hardware Memory Protection**: Automatically locks Physical Memory Protection (PMP) registers and configures hardware Access Permission Management (APM) to block the HP core and its DMA engines from accessing LP SRAM or the LP WDT.

### Phase 2: Message Dispatching and Alive Checkpoint Flush
The agent worker thread blocks on mailbox reception. When a frame arrives:
- **`LP_STATUS`**: Pushes the companion's latest self-test bitmask into the queue for the application to inspect via `bist_hd_agent_wait_lp_status()`.
- **`CHALLENGE`**: Checks sequence freshness. If the application has flagged an alive checkpoint via `bist_hd_checkpoint_reached()`, the agent flushes the `CHECKPOINT` frame back to the companion first. It then computes the keyed CRC-32 challenge response and sends the answer within the 25 ms IRQ budget.
- **`DIAG_REQ`**: Dispatches catalog audits requested by the companion (`BIST_HD_AUDIT_CPU`, `BIST_HD_AUDIT_CSR`, or `BIST_HD_AUDIT_RAM`), measures execution time, and responds with the result.

### Phase 3: Periodic hardware audits and live RAM marching
Testing volatile RAM on an active OS is historically hazardous: if a memory diagnostic inverts RAM cells while another task or DMA engine writes to them, memory corrupts instantly.

ESP-BIST solves this through a non-destructive backup-and-restore architecture:
- **Dedicated Safe Stack**: A pre-allocated memory chunk in `.dram0.safe_ram` holds the test stack. Before touching live memory, it tests its own backup buffer and stack for stuck-at faults.
- **Scheduler & IRQ Masking**: The agent disables task preemption and masks interrupts on the testing core. On multi-core chips (such as ESP32-P4), secondary cores are held with `esp_cpu_stall()`.
- **Chunked March**: Memory is verified in discrete partitions (e.g., 2 KB chunks). Each chunk is backed up to safe RAM, marched with all-0 then all-1 patterns, and restored before moving to the next chunk.
- **Span Coverage**: The audit marches through valid application DRAM, validating `.data`, `.bss`, task stacks, and the active heap.

## 4. System design features for Freedom From Interference (FFI)

Achieving functional safety alongside network connectivity and graphical user interfaces requires concrete architectural mechanisms to prevent Quality Managed (QM) software tasks from disrupting safety functions.

> [!TIP] Hardware Note
> The evaluation board used in this demonstration has hardware limitations to provide all the necessary safety features (such as sharing the I2C bus between the safety sensor and the touch controller). Production safety designs require dedicated hardware isolation for all safety peripherals.

```mermaid
flowchart TB
    subgraph MemoryDomains [Memory and DMA Domain Separation]
        PSRAM["External 8MB PSRAM<br/>ESP-GSP Draw Buffers and Wi-Fi/TLS Packets"]
        DRAM["Live Marched HP DRAM (_data_start .. sram_seg)<br/>FreeRTOS Stacks, Heap, and Application State"]
        SAFERAM[".dram0.safe_ram (Below _data_start)<br/>Safe DMA Pool (s_safe_dma_pool) and BIST March Stack"]
        LPSRAM["LP SRAM (Isolated via PMP and LP_APM0)<br/>LP Safety Companion and Mailbox Context"]
    end

    subgraph HardwareFFI [Hardware FFI Containment Mechanisms]
        DMA_ISOL["Safe DMA Pool Allocation<br/>MALLOC_CAP_DMA Stripped from Live Marched DRAM"]
        PMP_LOCK["PMP and LP_APM0 Lockdown<br/>HP Core and DMA Blocked from LP Companion SRAM"]
    end

    DMA_ISOL --> SAFERAM
    PMP_LOCK --> LPSRAM
```

### Dedicated safe DMA pool and PSRAM memory separation
While CPU interrupt masking stops software tasks during `BIST_HD_AUDIT_RAM`, it does not stop autonomous hardware DMA bus masters (such as Wi-Fi/BLE baseband engines or display SPI DMA controllers) from accessing internal SRAM. The March-A test inverts memory cells (`0x00000000` / `0xFFFFFFFF`) while walking memory chunks, which would corrupt any in-flight DMA packet or cause false test failures.

In `esp-bist` this is resolved through structural memory isolation:

1. **Dedicated Safe-RAM DMA Pool**:
   Early in boot (before the main application runs), the system reserves and validates a dedicated memory pool exclusively for DMA, while disabling DMA allocations across general internal RAM. This ensures high-priority network and peripheral buffers (such as Wi-Fi, Bluetooth, and hardware descriptors) remain isolated from regions of RAM that are undergoing active memory self-tests.
2. **External PSRAM Allocation for Display DMA**:
   Large display draw buffers for the 240x284 LCD are allocated in external PSRAM, routing SPI LCD DMA traffic completely outside internal SRAM.
3. **PMP and APM Hardware Lockdown**:
   During startup, the agent automatically locks core-level Physical Memory Protection (PMP) registers and configures hardware Access Permission Management (`LP_APM0`), revoking HP-Core and DMA master access to LP SRAM and the LP Watchdog Timer.

### Non-blocking environmental sensing
Driven by **Bosch BSEC v3.3.0.0**, the BME690 environmental sensor heats its MOX plate for 100 ms in steady-state Low-Power mode (every 3 seconds) and up to 2.5 seconds during initial power-on conditioning. If the application waited synchronously for these heater windows to finish, it would stall the main control loop, delaying periodic safety checkpoints and actuator pad readback.

To keep the safety loop responsive, the application uses a non-blocking approach:
1. **Trigger measurement**: Queries BSEC for the required heater profile, starts the BME690 conversion over I2C, and returns immediately to the safety loop.
2. **Read and process**: Once the heating period completes on a subsequent loop pass, the driver validates sensor readings and passes them to BSEC to update air quality and equivalent CO2.

This allows the main application to continuously verify actuator states and feed safety checkpoints without pausing for slow physical sensor conversions.

### Cross-core pin multiplexing (IOMUX) isolation
On Espressif chips with an LP-Core, certain GPIOs can be owned by either the HP GPIO matrix or the LP-Core IOMUX. Default board initialization functions can silently reconfigure safety pins like `GPIO4`, handing control of the pin over to the LP-Core as an input.

Our architecture enforces strict domain isolation: LP UART pins are explicitly configured to `GPIO_NUM_NC` (`-1`). This guarantees that safety-critical output pins—such as the `GPIO4` fail-safe relay driver—remain solely and permanently under the control of the high-performance GPIO matrix.

### Closed-loop output pad readback and in-flight dark-pulse test
To satisfy IEC 60730-1 Clause H.2.18.12, driving an output pin is not enough—the firmware must verify that the physical pad actually reached the target voltage.

To achieve this, the GPIO is initialized in bidirectional mode with its input buffer enabled simultaneously with the output driver, allowing firmware to read back the physical pad state directly via `gpio_get_level()` while actively driving the output:

```c
// Configure pin with input buffer enabled simultaneously
gpio_config_t io_conf = {
    .pin_bit_mask = (1ULL << CONFIG_CO2_RELAY_GPIO),
    .mode = GPIO_MODE_INPUT_OUTPUT,
    .pull_down_en = GPIO_PULLDOWN_ENABLE,
};
gpio_config(&io_conf);
```

1. **Cycle Readback**: Every loop cycle, [`main/relay_actuator.c`](https://github.com/LucasTambor/esp-co2-safety-demo/blob/main/main/relay_actuator.c) compares `gpio_get_level(GPIO4)` against the commanded relay state.
2. **In-Flight Dark-Pulse Test**: While the relay is energized (`HIGH`), the driver periodically pulses the pin `LOW` for 15 µs and reads back the voltage. Because mechanical relays take 5–10 ms to drop out, a 15 µs pulse detects stuck-high transistor shorts without opening the relay contacts.

> [!TIP] Actuator Dynamics Note
> For electromechanical relays, the 15 µs pulse is absorbed by coil inductance and mechanical inertia. When driving faster actuator circuits, such as solid-state relays (SSRs), optical isolators, or MOSFET gate drivers, ensure the circuit includes adequate low-pass RC filtering or that the dark-pulse duration is matched to the device's turn-off delay to prevent transient load glitches.

## 5. Application state machine and fail-safe actuation

> [!WARNING] Sensor Physics Scope Note (`eCO2` vs. Direct CO2 Measurement)
> The BME690 is a heated metal-oxide (MOX) volatile gas sensor. Bosch BSEC v3.3.0.0 reports **equivalent CO2** inferred from breath and indoor Volatile Organic Compounds (VOCs)—it does not measure CO2 concentration directly. In this reference design, `eCO2` serves strictly as a convenient on-board stimulus to exercise the IEC 60730-1 Class B supervision and fail-safe relay architecture. Do not copy a VOC-based `eCO2` estimate or these demo thresholds into a real CO2 safety function.

The application controller implements a deterministic state machine managing the fail-safe relay. The threshold setpoints are configurable via Kconfig (`CONFIG_CO2_WARNING_THRESHOLD_PPM`, `CONFIG_CO2_ALARM_THRESHOLD_PPM`, and `CONFIG_CO2_HYSTERESIS_PPM`) and can also be updated dynamically at runtime via ESP RainMaker:

```mermaid
stateDiagram-v2
    state "Initialization" as Init
    state "Normal Operation" as Normal
    state "Warning" as Warning
    state "CO2 Alarm" as Alarm
    state "Peripheral Fault" as Fault

    [*] --> Init : Power-On / Reset (Relay OPEN)
    Init --> Normal : Post-Boot BIST PASS and Init OK (Relay CLOSED)
    Init --> Fault : Sensor or Pad Fault (Withhold Checkpoints)

    Normal --> Warning : eCO2 >= Warning (default 800 ppm)
    Warning --> Normal : eCO2 < Warning (default 800 ppm)

    Normal --> Alarm : eCO2 >= Alarm (default 1000 ppm) (Relay OPEN, Buzzer ON)
    Warning --> Alarm : eCO2 >= Alarm (default 1000 ppm) (Relay OPEN, Buzzer ON)

    Alarm --> Normal : eCO2 <= Recovery (Alarm - Hysteresis, default 850 ppm) (Relay CLOSED, Buzzer OFF)

    Normal --> Fault : Discrepancy or Injected Hang (Withhold Checkpoints)
    Warning --> Fault : Discrepancy or Injected Hang (Withhold Checkpoints)
    Alarm --> Fault : Discrepancy or Injected Hang (Withhold Checkpoints)

    Fault --> [*] : LP WDT Hardware Reset (~1.06s max)
```

### De-energize to trip polarity
The safety relay is wired in **De-Energize to Trip** configuration:
- `GPIO4 = HIGH (1)`: Relay coil energized, contacts closed (Safe operation / ventilation normal).
- `GPIO4 = LOW (0)`: Relay coil de-energized, contacts open (Safe state / emergency cut-off).

If power is lost, the drive wire breaks, or the microcontroller enters reset, the relay naturally drops out into the safe open state. A short of the drive line to the supply is not covered by this polarity.

### Checkpoint withholding: The fail-closed mechanism
Rather than letting the HP core attempt complex error recovery when its own peripherals or memory might be corrupted, the system practices **checkpoint withholding**:
1. If the sensor reports out-of-bounds readings, pad readback fails, or shadow data integrity checks fail, `app_controller` immediately sets `GPIO4 = LOW`.
2. It transitions to the **peripheral fault** state and **stops calling `bist_hd_checkpoint_reached()`**.
3. On the LP-Core, the companion observes that the alive checkpoint counter has stopped advancing.
4. When the checkpoint miss threshold expires, the companion enters safe state and ceases feeding the LP WDT.
5. The hardware LP WDT fires within 250 ms, cleanly resetting the entire SoC.

### Interactive fault injection
To verify this fail-closed mechanism, the demo maps the on-board **Boot Button (`GPIO28`)**:
- **Short Press**: Acknowledges a latched CO2 alarm once levels return below hysteresis (only with `CONFIG_CO2_RELAY_MANUAL_LATCH=y`, off by default).
- **Hold for 2.5 seconds**: Simulates an HP core software deadlock by halting checkpoint emission. The LCD displays `FAULT: HANG INJ`, checkpoints halt, and the LP Watchdog resets the chip within ~1.06 seconds.

### Visualizing safety on the industrial HMI

The ESP-SensairShuttle's 1.83" ST7789P3 LCD runs an ESP-GSP 3-screen swipeable interface providing real-time visual grounding for the safety supervisor and process state:

{{< figure
    src="img/screen1-safety-dashboard.webp"
    alt="Screen 1: Industrial Safety Dashboard on ESP-SensairShuttle LCD"
    caption="Screen 1 (Center Tile): Real-time eCO2 process telemetry, BSEC3 calibration status, relay contact readback status, mailbox statistics, and individual LP/HP BIST status badges."
    >}}

The center tile displays:
- **Process Status**: Live eCO2 concentration, IAQ index, temperature, humidity, and barometric pressure.
- **Calibration Status**: Bosch BSEC3 calibration badge (warmup run-in timer, accuracy level `0..3`, and background history window).
- **Actuator Health**: Relay commanded state and cycle-by-cycle pad voltage readback.
- **Diagnostic Badges**: Individual indicator badges for LP BIST tests (`LP:REG`, `LP:CSR`, `LP:MAR`, `LP:STK`, `LP:CRC`) and HP Host Diagnostic audits (`HP:CPU`, `HP:CSR`, `HP:RAM`).
- **Supervision Counters**: Cumulative mailbox frame counts and alive checkpoints (`CKPT`).

Swiping across the capacitive touch panel reveals the companion screens:

{{< figure
    src="img/screen2-rainmaker-qr.webp"
    alt="Screen 2: ESP RainMaker Provisioning and Cloud Status"
    caption="Screen 2 (Right Tile): Dynamic BLE provisioning QR code and Wi-Fi 6 / RainMaker cloud connection status."
    >}}

{{< figure
    src="img/screen3-system-log.webp"
    alt="Screen 3: Scrollable System Event Log"
    caption="Screen 3 (Left Tile): Scrollable 32-entry system event log recording boot BIST results, relay transitions, alarms, and faults."
    >}}

## 6. Build, flash, and reproduction guide

To reproduce this safety controller on your desk, follow the steps below.

### Hardware bill of materials
- **Mainboard**: [ESP-SensairShuttle](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32c5/esp-sensairshuttle/user_guide_v1.0.html#getting-started) evaluation board with `ESP32-C5-WROOM-1-N16R8` (16 MB Flash, 8 MB PSRAM).
- **Sensor**: Bosch Sensortec ShuttleBoard-BME690 connected via the standard I2C shuttle connector.
- **Actuator**: 3.3V active-high (high-level trigger) optocoupler relay module connected to header `CN4` (`Pin 2 = GPIO4`, `Pin 3 = 3.3V`, `Pin 4 = GND`).
- **Display**: On-board 1.83" ST7789P3 SPI LCD (`240x284`) with CST816S capacitive touch.

### Software prerequisites and build steps
Ensure you have the development branch of ESP-IDF v6.2 installed and exported in your environment:

```bash
# Clone the reference project
git clone https://github.com/LucasTambor/esp-co2-safety-demo.git
cd esp-co2-safety-demo

# Set build target to ESP32-C5
idf.py set-target esp32c5

# Build, flash, and open monitor
idf.py -p <PORT> flash monitor
```

### Component dependencies
The build system automatically pulls verified component releases from the [ESP Component Registry](https://components.espressif.com/):
- `espressif/esp-bist`: `v2.0.0-rc.2`
- `espressif/esp-gsp`: `^1.10.4` (ahead-of-time compiled embedded UI framework)
- `espressif/bme690`: `^1.1.0` (Environmental sensor driver)
- `espressif/esp_sensairshuttle`: `^1.0.0` (SensairShuttle Board Support Package)
- `espressif/esp_rainmaker`: `^1.17.0` (IoT cloud framework)
- `espressif/rmaker_app_network`: `^1.4.5` (Wi-Fi & BLE provisioning)

In addition, the project automatically downloads **Bosch BSEC v3.3.0.0** into a folder on first configure and verifies pinned SHA-256 checksums (governed by the [Bosch Sensortec Software License Agreement](https://www.bosch-sensortec.com/en/software-tools/software/bme688-and-bme690-software) via `CONFIG_CO2_BSEC_ACCEPT_LICENSE=y`).

### Expected boot telemetry
During startup, you will observe the LP companion executing post-boot self-tests, handing off supervision, and establishing periodic runtime audits:

```text
I (3394) relay_io: Initialized fail-safe relay on GPIO4 (state=DE-ENERGIZED/LOW, readback=OK)
I (3394) app_ctrl: LP Safety Companion loaded and running
I (3494) app_ctrl: Host Diagnostic Agent started (AGENT_READY sent)
I (3504) app_ctrl: === Post-Boot LP BIST Telemetry (8000001bh) ===
I (3504) app_ctrl:   CPU_REG    : PASS
I (3504) app_ctrl:   CPU_CSR    : PASS
I (3504) app_ctrl:   RAM_MARCH_X: PASS
I (3504) app_ctrl:   FLASH_CRC  : PASS
I (3504) app_ctrl: Post-boot BIST: PASS
I (3504) relay_io: Post-boot I/O self-test: PASS (GPIO4 verified LOW / de-energized)
I (3548) co2_sensor: Bosch BSEC v3.3.0.0 initialized (inst=1392 B in PSRAM, profile=bme690_iaq_33v_3s_4d, inputs=8)
I (3554) co2_sensor: ShuttleBoard-BME690 initialized at I2C 0x76 (chip_id=0x61, BSEC v3.3.0.0 BME690 LP 3s)
I (3924) app_ctrl: Application Controller initialized -> State=NORMAL, Relay=ENERGIZED (Warning=800 ppm, Alarm=1000 ppm, Recovery<=850 ppm)
I (3924) co2_safety: [Loop 4 | AppState=NORMAL | MBX=ACTIVE (RX=5 CKPT=4)] LP_BIST=PASS (40000027h) | HP_Audit=PASS [CPU=0ms CSR=0ms RAM=10ms] | Relay[GPIO4]=CLOSED/ENERGIZED (rdbk=1:OK)
```

### Forced failure and hardware reset telemetry
When a fault is injected by holding the on-board Boot button (`GPIO28`) for 2.5 seconds, the application transitions to the **peripheral fault** state, drops the relay to its safe de-energized state, and withholds alive checkpoints. The LP Safety Companion detects the missed checkpoint deadline, ceases feeding the LP WDT, and allows the hardware watchdog to reset the SoC:

```text
W (12124) relay_io: Relay forced to SAFE STATE (GPIO4 = LOW / de-energized)
W (12134) app_ctrl: ====================================================================
W (12134) app_ctrl:  FAULT INJECTION TRIGGERED: Withholding HP alive checkpoints!
W (12144) app_ctrl:  Relay placed in SAFE STATE (GPIO4=LOW). LP Safety Companion will
W (12144) app_ctrl:  detect checkpoint starvation and trigger an LP WDT reset (~1.06s)
W (12154) app_ctrl: ====================================================================
W (12164) relay_io: Relay forced to SAFE STATE (GPIO4 = LOW / de-energized)
I (12174) co2_safety: [BME690+BSEC3 #2 | AppState=PERIPH_FAULT] eCO2=500 ppm (Warn=737 Alarm=1381 Rec<=1231) | IAQ=50 (acc=1) | TVOC=50 ppb | T=31.45 C | RH=53.9 % | P=931.1 hPa | Gas=132883 Ohm (comp=130906) | Relay=OPEN(0) | plaus=PASS (fault=0x00)
I (12194) co2_safety: [Loop 64 | AppState=PERIPH_FAULT | MBX=CKPT_WITHHELD (RX=65 CKPT=63)] LP_BIST=PASS (40000027h) | HP_Audit=PASS [CPU=0ms CSR=0ms RAM=10ms] | Relay[GPIO4]=OPEN/SAFE (rdbk=0:OK)
E (12204) co2_safety: App peripheral fault active (app_fault_mask=0x0004, MBX=CKPT_WITHHELD). Checkpoints withheld; awaiting LP Companion WDT reset...
...
rst:0x10 (LP_WDT_SYS),boot:0x1e (SPI_FAST_FLASH_BOOT)
```

## Conclusion

Meeting IEC 60730 Class B requirements for connected appliances does not always require adding a second physical microcontroller.

By leveraging the asymmetric architecture (HP core plus LP core) of the **ESP32-C5** and the **ESP-BIST Host Diagnostics** framework, developers can host a built-in bare-metal safety supervisor alongside feature-rich FreeRTOS, touch graphics, and Wi-Fi 6 applications, achieving robust software Freedom From Interference while substantially reducing system BOM cost. For designs requiring full physical fault containment and independent supply or reset domains, this internal supervision cleanly complements an external watchdog or PMIC monitor.

To explore the complete codebase, inspect configuration files, or port this architecture to your own hardware, visit the [esp-co2-safety-demo](https://github.com/LucasTambor/esp-co2-safety-demo) repository on GitHub.

## Related links

- Reference Project: [esp-co2-safety-demo on GitHub](https://github.com/LucasTambor/esp-co2-safety-demo)
- Related Article: [ESP-BIST in Action: A Self-Testing HMI using ESP32-P4](https://developer.espressif.com/blog/2026/08/esp-bist-motor-controller-hmi/) by Filipe Cavalcanti
- Related Article: [Safe GPIOs under IEC 60730 Class C: Hardware Inversion and Dual-Core Reciprocal Testing on ESP32-P4](https://developer.espressif.com/blog/2026/11/iec-60730-class-c-safe-gpio-esp32-p4/) by Filipe Cavalcanti
- Component Registry: [espressif/esp-bist](https://components.espressif.com/components/espressif/esp-bist)
- Component Registry: [espressif/esp_sensairshuttle](https://components.espressif.com/components/espressif/esp_sensairshuttle)
