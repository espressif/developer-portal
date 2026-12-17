---
title: "Keeping network waits out of an ESP32 control loop"
date: 2026-12-15
summary: "A pump controller built on Arduino-ESP32 runs its safety checks in loop(), so anything that blocks the loop also disables the protections. This article measures how long a slow HTTP client, a WebSocket peer that loses coverage, an MQTT reconnect over TLS and a stalled TLS write could freeze the loop, and shows how each wait was bounded to about 1.5 seconds."
tags:
  - Arduino
  - ESP32
  - practitioner
  - community contribution
  - WebSocket
  - MQTT
  - Watchdog
authors:
  - "jose-diago"
---

Our ESP32 controls a household water pump that lifts water from a ground cistern to a rooftop tank. Three protections run in the Arduino `loop()`: stop when the tank reaches 100%, stop when the pump runs but the level does not rise (dry running), and stop on overcurrent. Like many Arduino projects, the same loop also serves a local web page, a WebSocket for the phone app and an MQTT connection to the cloud.

That shared loop has a consequence that is easy to miss: **any network call that waits also switches the protections off for as long as it waits**. A 10-second stall is enough for a tank to overflow on a strong pump, or for a dry pump to keep heating up.

So we set a rule: nothing in the loop may wait for the network for more than about 1.5 seconds. Then we went looking for the places that broke it. We found more than we expected, and almost none of them were in our own code.

## TL;DR

- Measure the longest gap between two loop iterations before optimizing anything.
- Assume every library call that touches a socket can block, including `write()`.
- Bound reads with a total budget per request, not only a timeout per read.
- Send broadcast frames without waiting: whole frame or nothing, and drop peers that stay stuck.
- Do DNS, TCP and the TLS handshake for MQTT reconnects in a separate FreeRTOS task.
- Shorten the TLS write timeout so a dead uplink fails fast.
- Keep a loop watchdog as the last line of defense, and add regression checks for each fix.

## Measure the loop gap first

You cannot fix stalls you cannot see. We added a small probe, compiled in only for test builds, that records the longest time between two consecutive `loop()` calls and prints it every two seconds together with the free and minimum heap:

```cpp
void perfProbeTick() {
  static uint32_t last = 0, maxGap = 0, lastPrint = 0;
  uint32_t now = micros();
  if (last != 0 && now - last > maxGap) maxGap = now - last;
  last = now;
  if (millis() - lastPrint >= 2000) {
    lastPrint = millis();
    Serial.printf("maxgap_us=%lu heap=%u min=%u\n", (unsigned long)maxGap,
                  ESP.getFreeHeap(), ESP.getMinFreeHeap());
    maxGap = 0;
  }
}
```

Then we attacked the device from a laptop on the same network and watched `maxgap_us`. Our bench board simulates the tank level and pump current, so we could also check that the 100% cut still arrived on time while the network misbehaved.

## Slow HTTP clients

The `WebServer` library that ships with Arduino-ESP32 parses each request inside `handleClient()`, which runs in the loop. With the default timeouts, measured on our board with `nc`:

- A client that sent half of the request line blocked the loop for about 10 seconds.
- A client that never finished its headers blocked it for about 20 seconds.
- A client that sent half of a POST body blocked it for about 5 seconds.

All of this happens before the request reaches a handler, so authentication does not help: anyone on the local network could freeze the pump logic.

We copied the library into our project (`lib/WebServer`) and changed only the waits. A per-read timeout is not enough, because a client can send one byte just before each timeout expires. What fixes it is a **total budget** for each phase:

- Request line and headers: 1.5 seconds in total, with at most 300 ms per individual read.
- A normal POST body (JSON): 1.5 seconds in total.
- A file upload (OTA) keeps longer limits, but only when the update window was armed with a physical button. For a rejected upload, the server reads the rest of the body for at most 1.2 seconds and then drops the connection.

```cpp
const uint32_t bodyStart = millis();
while (dataLength < maxLength) {
  if (millis() - bodyStart > BODY_BUDGET_MS) break;  // client is trickling bytes: give up
  // ... wait for client.available() with a short per-read timeout, then read ...
}
```

Keeping a patched copy of a core library has a cost: when you update the core, you have to apply the patch again. We keep the patch in one marked block at the top of the file, and a test fails if that block disappears.

## Writes can block too

It is natural to think of reads as the dangerous part. On the ESP32, `WiFiClient::write()` can also wait: when the socket's send buffer is full, it retries `select()` up to 10 times with a 1-second timeout each, so a single call can take about 10 seconds.

The send buffer fills up when the peer stops acknowledging data, for example when a phone walks out of WiFi range with the app open. In the web server we bounded the time spent sending a response to 1.5 seconds. Static files are sent with non-blocking writes and a 2.5-second cap for the whole file.

## WebSocket broadcasts

The local app receives live state through a WebSocket, and the firmware broadcasts a status frame whenever something changes. The broadcast in the WebSocket library we use writes with `WiFiClient::write()`. When one phone lost coverage, the send buffer filled after about six broadcasts (about 5.7 KB), and from then on **every broadcast froze the loop for up to 10 seconds**, for the roughly 46 seconds that the heartbeat needed to declare the client dead.

The fix was to send each frame with `MSG_DONTWAIT` and treat it as all or nothing:

```cpp
#include <lwip/sockets.h>

// Returns false if the client should be disconnected.
bool sendFrameNoWait(WiFiClient &client, const uint8_t *frame, size_t len, uint8_t &misses) {
  int n = send(client.fd(), frame, len, MSG_DONTWAIT);
  if (n == (int)len) { misses = 0; return true; }           // whole frame sent
  if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) { // no room at all: skip this one
    return ++misses < 2;                                    // twice in a row: client is stuck
  }
  return false;  // partial write or error: the frame stream is broken
}
```

Skipping a frame is safe here because each status frame is a complete snapshot; the next one brings the app up to date. A healthy client never fills the buffer, because it acknowledges data within milliseconds. A stuck client is closed without waiting, and the app reconnects by itself when the phone comes back.

We did not need to copy this library: the client list and the disconnect function are `protected`, so a subclass was enough.

## MQTT reconnects: move DNS, TCP and TLS out of the loop

`PubSubClient::connect()` resolves the broker's name, opens TCP and, with `WiFiClientSecure`, performs the TLS handshake, all inside the loop. Our devices often have WiFi but no internet, because the router has no uplink. Every reconnect attempt then stalled the loop while DNS and TCP timed out.

On the ESP32 we moved that work into a FreeRTOS task. The task resolves the name, opens the socket and, for TLS connections, completes the whole handshake. The loop only checks the result. When the task reports success, the loop hands the already encrypted client to `PubSubClient`, which reuses it because it is already connected. Only the MQTT CONNECT and CONNACK exchange is left in the loop. While the task owns the client, the loop does not touch it.

Measured on the bench, the stall per reconnect dropped from about 1.7 seconds with the TLS handshake in the loop to about 0.15 seconds.

## A dead uplink should fail fast

Even when connected, a write can stall. If the internet link dies silently, TCP stops getting acknowledgments, the send buffer fills, and each TLS write waits. The Arduino-ESP32 secure client uses 30 seconds for this, the same value it uses for connecting. In our case, each publish could freeze the loop for 30 seconds.

We gave TLS writes their own timeout of 1 second. When it expires, the client closes the connection, and the reconnect path, which no longer blocks, takes over.

## The one we did not fix

A synchronous WiFi scan (`WiFi.scanNetworks()`) blocks the loop for about 7 seconds on our board. The app now requests an asynchronous scan and collects the results later. The synchronous version is still available for compatibility, but the firmware refuses it while the pump is running.

## A watchdog for everything else

Bounding each wait is the real fix, but a loop watchdog catches what we have not found yet. We subscribe the loop task to the ESP-IDF task watchdog with a 60-second timeout. Anything that blocks longer on purpose, like flashing an update, must feed it explicitly. We keep that list short and test it.

## Keeping it fixed

Each fix comes with a check that fails if someone undoes it. Most are simple scripts that look for the bounded version in the source (for example, that broadcasts go through the non-blocking sender). Others run on the bench board: one scenario opens slow HTTP connections and verifies that the 100% cut still happens within its normal time.

## Checklist

- [ ] Print the longest loop gap in test builds and watch it while you abuse the network.
- [ ] Look at every library call in `loop()` that reads from or writes to a socket.
- [ ] Give each request phase a total time budget, not only a per-read timeout.
- [ ] Make broadcast sends non-blocking and drop clients that stay stuck.
- [ ] Do DNS, TCP and TLS handshakes in a separate task.
- [ ] Set a short write timeout for TLS connections.
- [ ] Add a loop watchdog, and a test for each fix.
