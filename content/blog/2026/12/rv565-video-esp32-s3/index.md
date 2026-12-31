---
title: "24 FPS video on an ESP32-S3 SPI display with RV565"
date: "2026-12-31"
summary: "RV565 is an open video format designed around what the ESP32-S3 already has: a zlib inflater in ROM, two cores and DMA-driven SPI. This article explains how a test clip on a 320x240 ST7789 panel plays at 24 FPS with no late frames, and how to play your own clips with the ESP-IDF component."
authors:
  - "ayushman-bhattacharya"
tags:
  - ESP32-S3
  - ESP-IDF
  - ESP-IDF component
  - video
  - display
  - practitioner
  - community contribution
---

When I built the first breadboard prototype of the Falera badge, I wanted it to play videos. My first try was a Spider-Man clip in the Gallery app of FaleraOS, and it was painfully slow: barely half a frame per second. I blamed MicroPython. Then I measured what the microcontroller was actually doing, and the bottleneck was neither the language nor the OS. It was the sheer amount of data being moved around, one step after another. That led me to build RV565, a tiny video format. On a 320x240 ST7789 display, a test clip now plays at a steady 24 FPS without a single late frame. This article explains how the format works and how you can use it in your own ESP-IDF project.


## The board and the budget

RV565 was built on Falera, an open-source conference badge (OSHWA IN000107) powered by a 240 MHz ESP32-S3 with octal PSRAM and a 2-inch 320x240 ST7789 screen over a 40 MHz SPI bus.

At 24 FPS, we get 41.67 ms per frame. A full 320x240 RGB565 frame is 153,600 bytes, and just pushing that raw data over a 40 MHz SPI bus takes about 30.7 ms. Now if we handle everything one step at a time, that leaves us with roughly 11 ms to read, decode and scale the image, which honestly is not much.

When I timed each stage of the Gallery app, a frame took 80.4 ms in total, and MicroPython plus the OS accounted for only 0.83 ms of it. Nearly all of the time was being eaten up by sequential file reads and pixel transfers. Rewriting the whole thing in a faster language would have saved me less than a millisecond.

## Doing the heavy lifting on a PC

The takeaway was simple: make the badge do as little work as possible for each frame. So RV565 shifts all the expensive processing to the encoder on your computer:

- **Native pixels.** Frames are already stored in the panel's native RGB565 byte order, so decompressed bytes go straight to SPI with zero color conversion.
- **Built-in zlib.** ESP32 chips already have the miniz `tinfl` inflater baked into ROM. Using it for decompression costs no extra flash space and requires no external libraries.
- **Simple frame records.** After a 16-byte header, every frame is just a length, a type byte, and a payload. Keyframes store a full image, deltas XOR against the previous frame, and repeats are empty. Version 8 adds region deltas, which only store the changed span inside each changed row band. The band mask sits right before the compressed data so the player knows exactly what to update before it inflates a single byte.
- **Keyframes every second**, keeping seeking fast and cheap.

{{< figure
    src="img/rv565-header.webp"
    alt="Table of the 16-byte RV565 header"
    caption="The 16-byte header: magic, version, size, fps, frame count, pixel format, codec, keyframe interval"
    >}}

## Two cores and DMA

Shrinking the data only gets you so far if the chip sits idle while the screen updates. The ESP32-S3 has two cores and an SPI peripheral that supports DMA, so the player splits the workload into two parallel lanes:

- Core 1 inflates the **next** frame.
- Core 0 scales the **current** frame into a stripe buffer and hands it off to SPI DMA.

With that setup, a frame only costs as much time as the slower lane, rather than both combined. In every clip I tested, the screen was the bottleneck: decoding took just 1.3 to 4 ms, while SPI transfers took anywhere from 6 to 28 ms.

{{< figure
    src="img/rv565-lanes.webp"
    alt="Timeline of core 1 inflating while core 0 sends frames"
    caption="Core 1 inflates the next frame while core 0 sends the current one. On the low-motion clip, core 0 is busy about 16 ms of each 41.67 ms frame."
    >}}

That bottleneck is why version 8 made such a big difference. On a low-motion 10-second clip, region deltas cut the updated screen area from 86.9% down to 42.5%, dropping the SPI transfer time from 27.47 ms to 15.78 ms. Total frame work averaged 15.96 ms out of the 41.67 ms budget, and all 240 frames hit the screen on time, with none late or skipped.

The clips themselves are stored at 180x135 and scaled up to fill the 320x240 panel. Inside the badge's MicroPython OS, the Gallery app still runs sequentially and plays these same files at around 12 FPS, so moving that onto the second core is next on my list.

{{< figure
    src="img/badge-gallery.webp"
    alt="The Falera badge prototype playing a video clip"
    caption="The breadboard prototype playing an RV565 clip in the Gallery app (Big Buck Bunny, (c) Blender Foundation, CC BY 3.0)"
    >}}

## How to use it from ESP-IDF

RV565 is available on the ESP Component Registry as `elixpo/rv565` under the MIT license. You can add it to an existing project with:

```bash
idf.py add-dependency "elixpo/rv565"
```

Or spin up the example player directly:

```bash
idf.py create-project-from-example "elixpo/rv565:player"
```

To encode a clip on your computer (make sure you have FFmpeg installed):

```bash
pip install rv565
rv565 encode input.mp4 main/clip.rv565
```

The example embeds the clip right into the firmware, opens it, and initializes both the display and the dual-core decoder. Here is the abridged core of `main.c`:

```c
rv565_clip_t clip;
rv565_open(&clip, clip_start, clip_end - clip_start,
           frame_index, MAX_FRAMES, PANEL_W, PANEL_H);

const rv565_esp32_display_config_t display = {
    .host = SPI2_HOST, .pin_mosi = 11, .pin_sclk = 12, .pin_cs = 14,
    .pin_dc = 15, .pin_rst = 16, .pin_bl = 17,
    .clock_hz = 40 * 1000 * 1000, .max_stripe_bytes = stripe_bytes,
    .panel = RV565_PANEL_320X240,
};
rv565_esp32_display_init(&display, &player.display);
rv565_esp32_decoder_init(&clip, 1, &player.decoder);   /* inflate on core 1 */
rv565_player_init(&player);
```

Stripe buffers are allocated from DMA-capable internal RAM (`MALLOC_CAP_DMA | MALLOC_CAP_INTERNAL`). The library also includes `rv565_check_schedule()`, which uses measured per-stage costs on the ESP32-S3 to predict whether a clip will drop frames before you even play it.

Presets are built in for 320x240, 240x320, 240x240, 135x240, and 240x135 ST7789 modules. So far, I've only verified the 320x240 panel on real hardware; the other presets rely on the controller's documented offsets.

## What I'd tell someone starting out

On a microcontroller you can't see what the chip is doing the way you can step through a program on your laptop, so it is tempting to guess where the time goes and start fixing that. Writing and flashing timing tests feels slow and boring. What I learnt is to measure first and optimise after.

My gut told me to rewrite everything in C, but the numbers showed the SPI bus was the real bottleneck. Once I saw that, the ESP32-S3's ROM inflater, second core and SPI DMA did most of the work for me.

Everything is open source if you want to dig further:

- The format, encoder and players: [github.com/elixpo/rv565](https://github.com/elixpo/rv565)
- The Falera badge hardware: [github.com/elixpo/falera](https://github.com/elixpo/falera)
- The raw measurements: [doi.org/10.5281/zenodo.23543367](https://doi.org/10.5281/zenodo.23543367)
- An arXiv preprint with the full method: [arXiv:2610.35935](https://arxiv.org/abs/2610.35935)

