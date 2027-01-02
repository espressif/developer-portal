---
title: "Dual-core software rasterization on ESP32-S3 with SoftGPU"
date: 2026-12-21
summary: "Explore how a voxel game splits pixel ownership between two ESP32-S3 cores, places parts of its depth buffer in internal SRAM, and feeds a 320 × 240 display while preparing the next frame."
featureAsset: "img/featured/featured-insights.webp"
authors:
  - "clocteck"
tags:
  - ESP32-S3
  - Graphics
  - PSRAM
---

A cliff occupies the left side of the screen. On the right, the camera looks out over open water. Rotate the camera, and the expensive side of the frame changes. How do you divide the work between the two cores of an ESP32-S3 when even the next frame may have a different distribution of geometry?

At ClocTeck we built SoftGPU, a C99 software rasterizer used by a voxel game and a kart racer on HoloCubic. The board has two 240 MHz Xtensa LX7 cores and 8 MiB of external PSRAM. Both games run the 3D pipeline on the CPU. The two most important boundaries in the voxel renderer run perpendicular to each other. A vertical split assigns work to cores. Horizontal bands determine which depth samples fit in internal SRAM.

## Assign pixels to cores

Splitting a list of meshes in half looks attractive until two triangles from different meshes overlap. Both workers can read the same old depth value, pass the depth test and then write conflicting color and depth values. Even if each individual store is atomic, the sequence of operations can still race.

Instead we assign each worker a range of columns. For an internal width of 224 pixels, a split at column 112 gives the first worker columns 0 through 111 and the second columns 112 through 223. A projected triangle spanning columns 108 through 118 contributes four samples to the first region and seven to the second on that scanline. No sample belongs to both workers.

SoftGPU keeps task scheduling in the game. The application registers reusable meshes, submits instances with their own transforms and prepares the draw stream once. The sequence below shows the synchronization points in pseudocode.

~~~text
prepare_stream(&target)
run in parallel:
    core 0 -> stream_draw(0)
    core 1 -> stream_draw(1)
wait for both workers
finish_counts()
~~~

The split stays fixed throughout a draw. Once both workers finish, their measured draw times inform the split for subsequent frames. If one side consistently takes longer, moving the boundary toward that side gives the slower worker fewer columns. This only helps when the work near the boundary is significant. A small, expensive object far from the split can still leave the two workers unevenly loaded.

## Allocate depth in 24-row bands

The voxel game renders at 224 × 168. Each RGB565 pixel occupies two bytes, and each inverse-depth sample occupies another two. A single color surface and its depth buffer therefore need 150,528 bytes before accounting for textures, geometry or display buffers.

A depth test sits inside the rasterization loop. Even fragments that never change the color buffer can generate depth reads. We wanted to use internal SRAM for those reads even when the entire depth buffer would not fit.

| Allocation | Calculation | Bytes |
| --- | --- | ---: |
| One row of depth | 224 × 2 | 448 |
| One depth band | 24 × 448 | 10,752 |
| Full depth buffer | 7 × 10,752 | 75,264 |

The allocator gives the central bands priority for internal SRAM. The remaining bands can live in PSRAM. For example, if three bands fit internally, 32,256 bytes cover the middle 72 rows.

Consider pixel (110, 82). It lies in band 3, counting from zero, ten rows into the band. Its byte offset from the band's base is (10 × 224 + 110) × 2 = 4,700. If the column split moves from 112 to 108 between frames, a different worker owns this pixel. Its depth address stays the same. We can rebalance work without copying depth data.

## Keep openings visible

Drawing nearby terrain groups early gives later groups a populated depth buffer to test against. A tempting shortcut is to reject a group if all four corners of its projected bounds are hidden. Picture a distant patch of ice seen through a narrow doorway. The wall can cover all four corners while the ice remains visible in the center.

For small bounds we use the corner tests as an early exit in the other direction. A visible corner is enough to keep the group. When all corners are hidden, the renderer checks the interior before rejecting the group. A narrow opening is a useful regression scene for this optimization.

## Overlap display output and terrain selection

The LCD expects a 320 × 240 image. Core 0 scales strips of the previous frame and composites the heads-up display at panel resolution. Two alternating DMA buffers let it prepare one strip while the LCD receives the other. Core 1 can select visible terrain for the next frame during this interval.

Keeping the output stage separate also lets the kart racer use a 256 × 192 internal image on the same display. The game chooses the rendering resolution independently of the panel dimensions.

## Interpret the frame count

With the voxel game capped at 20 fps, version 1.1.0 averaged 19.50 fps across six scenes. A continuous 60-frame sample in Ice Fjord averaged **17.05 fps at 224 × 168**, with **10,010 triangles submitted per frame** on average. Submission counts include geometry subsequently rejected by depth tests. The frame rate covers the game loop, audio and LCD transfer. We recorded these numbers before packaging the renderer as a static library.

For a port to another board, start by timing both workers separately and recording the frame completion time. If one worker repeatedly waits for the other, investigate the column split. If both finish early but the frame still arrives late, measure the strip conversion and LCD transfer before changing the rasterizer.

The [frame pipeline diagram and on-device recordings](https://clocteck.com/blogs/news/esp32-s3-software-3d-rendering) show both games running on the board. The game projects are available separately for the [voxel world](https://github.com/clocteck/minecraft-esp32s3) and [Drift Kart](https://github.com/clocteck/holocubic-drift-kart).

The ClocTeck project team developed the games and renderer with contributions from GPT Astra and Claude. AI tools also assisted with this article.
