---
title: "LE Audio and Auracast in Arduino ESP32 v4.0"
date: 2026-12-23
series:
  - "Bluetooth in Arduino ESP32 v4.0"
series_order: 2
tags:
  - Arduino
  - BLE
  - Bluetooth
  - LE Audio
  - Audio
  - ESP32-S31
showAuthor: false
featureAsset: "img/featured/featured-arduino.webp"
authors:
  - "lucas-vaz"
summary: "Arduino ESP32 v4.0 lets users build wireless speakers, microphones, and Auracast devices using Bluetooth LE Audio. Learn how BLE sets up an audio stream, how the radio delivers it on time, and how to use the new BLEAudio library."
---

The original ESP32 supported Bluetooth audio through Bluetooth Classic: A2DP for music and HFP for calls. Many ESP32 SoCs that followed dropped Classic and kept Bluetooth Low Energy (BLE). That left a gap for audio projects. Ordinary BLE can exchange data and commands, but it doesn't give a live audio stream the timing it needs.

The introduction of the Low Energy Audio (LE Audio) standard solves this problem. It defines how devices share audio settings and gives the sound a transport of its own. The radio sends short chunks on a schedule, and the receiver knows when to play them. If a chunk misses its window, the receiver can fill in the missing audio and keep playing.

Arduino ESP32 v4.0 brings LE Audio to the Arduino ecosystem with the `BLEAudio` library. It allows users to build wireless speakers, microphones, and Auracast devices on boards with LE Audio support. You can use it now on ESP32-S31 boards, with ESP32-H4 support coming in release v4.1.

## Why audio needs a different transport

If a BLE temperature reading arrives a little late, it can still be useful. If the next chunk of a song is missing, waiting for a retry would interrupt playback. By the time the chunk arrives, its place in the song may already have passed.

A typical BLE sketch puts data in characteristics, which are grouped into services. The Bluetooth rules for reading, writing, or subscribing to those values are called the Generic Attribute Profile (GATT). GATT works well for exchanging readings from sensors, checking which formats a speaker supports, or changing its volume. It has no way to schedule audio packets so they arrive in time for playback.

LE Audio still uses GATT for control when two devices connect. The sound travels separately, over Isochronous Channels (ISO). The radio schedules chunks of audio at regular intervals and retries only while there's time to deliver them. If a chunk misses its window, the stream moves on and the decoder can fill in for the missing audio.

Before sending the sound, the source compresses the raw audio samples, called PCM, with the LC3 codec. The receiver decodes them back to PCM for playback. With `BLEAudio`, you can also select a preset for the codec and transport settings instead of setting each parameter yourself.

## How devices agree on a stream

### Unicast: Configure a connected peer

Unicast sends LE Audio over a direct connection between two compatible devices. For example, when a phone plays music through a speaker, it connects, reads the speaker's capabilities over GATT, and configures a format the speaker can play. The audio then travels over a Connected Isochronous Stream (CIS). In a headset setup, a single CIS can carry playback audio to the headset and microphone audio back to the phone.

### Auracast: Advertise a stream receivers can join

If you want to send the same audio to many devices, Auracast lets you broadcast it without connecting to each receiver. At a conference, for example, the venue can broadcast the stage microphones so attendees can hear the speakers through their own compatible hearing aids or earbuds. The transmitter chooses the format up front and advertises the broadcast so receivers can find it and learn how to listen. Receivers can join or leave without changing what the transmitter sends. A broadcast can be open or encrypted. To join an encrypted broadcast, the receiver needs its Broadcast Code.

## Set up `BLEAudio` on ESP32-S31

Both the ESP32-S31 and ESP32-H4 have Bluetooth 5.4 controllers with LE Audio hardware. Precompiled Arduino ESP32 v4.0.0 builds enable the audio stack on the ESP32-S31, and ESP32-H4 builds follow in v4.1.

The I2S examples below target the [ESP32-S31 Function CoreBoard 1](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32s31/esp32-s31-function-coreboard-1/user_guide.html), which has an onboard microphone and speaker output so you don't have to wire up an external codec. Because the Bluetooth stack and LC3 codec need room in flash, select **Tools > Partition Scheme > Huge APP (3MB No OTA/1MB SPIFFS)**, or pass `PartitionScheme=huge_app` in Arduino CLI.

`BLEAudio` is a separate library, so sketches that include only `<BLE.h>` do not compile or link the audio engine. Including `<BLEAudio.h>` reserves the extra Bluetooth controller RAM and hooks role cleanup into `BLE.end()`. Once `BLE.begin()` starts the host, `BLE.getAudioController()` returns the shared audio engine:

```cpp {title="Enabling the LE Audio engine"}
#include <BLE.h>
#include <BLEAudio.h>

BLEAudio audio;

void setup() {
  BLE.begin("LE Audio Device");      // start the Bluetooth controller and host
  audio = BLE.getAudioController();  // handle to the shared LE Audio engine
}
```

Factory methods on `audio`, such as `createBroadcastSink()`, `createUnicastServer()`, and `createVolumeRenderer()`, return copyable role handles like `BLEServer` and `BLEClient` in `<BLE.h>`. When a role is disabled in the build or unavailable, `if (!role)` evaluates to `true`. Stage your audio roles alongside any custom `BLEServer` services such as battery level or telemetry, then call `audio.begin()` once before advertising or scanning to publish one shared GATT table:

```cpp {title="Staging a role before audio.begin()"}
// Stage roles before audio.begin(), checking for an empty handle
BLEAudioBroadcastSink sink = audio.createBroadcastSink();
if (!sink) {
  return;  // role disabled in build config or engine unavailable
}
sink.configureAuracast("ESP32 Auracast", 1);  // auto-join a mono Auracast stream

// Publish all staged audio roles and custom BLEServer services in one GATT table
BTStatus st = audio.begin();
```

Unicast streams require an encrypted BLE link. If your sketch hasn't configured `BLE.getSecurity()`, `audio.begin()` turns on Just Works pairing with Secure Connections and bonding so headless boards can pair without a passkey prompt. Configure `BLE.getSecurity()` before `audio.begin()` if you need authenticated pairing against man-in-the-middle attacks, or call `audio.setAutoSecurityPolicy(false)` to manage security yourself.

`audio.begin()` registers the Bluetooth roles on the radio without opening I2S pins or starting codec tasks. Local audio stays separate: declare `BLEAudioPlayer` to decode incoming streams to PCM, or `BLEAudioRecorder` to encode PCM into outgoing streams. Each one runs LC3 and I2S on its own background task so `loop()` never moves audio frames. To connect a role to local audio, get a `BLEAudioStream` handle with `stream(index)`. Unicast roles can carry audio both ways, so they also accept a direction: `stream(BLEAudioStream::Direction::Rx)` for incoming sound and `Direction::Tx` for outgoing sound:

```cpp {title="Connecting a stream to local audio"}
BLEAudioPlayer player;

// Inside setup(), after audio.begin():
player.begin(I2S_SCLK, I2S_LRCK, I2S_DOUT, I2S_MCLK);  // open I2S output (bit, word, data, master clocks)
BLEAudioStream rxStream = sink.stream(0);              // get the incoming stream handle from the role
player.attach(rxStream);                               // bind the decoder to rxStream
player.startPlayback();                                // start the background LC3 decode task
```

## Connect a stream to local audio

### Receive audio from a unicast peer

In the [`UnicastSpeaker` example](https://github.com/espressif/arduino-esp32/blob/release/v4.0.x/libraries/BLEAudio/examples/UnicastSpeaker/UnicastSpeaker.ino), `setup()` stages three roles before `audio.begin()`. A Common Audio Profile (CAP) acceptor publishes the speaker as a coordinated set of one, which phones and PCs expect when connecting through CAP even when there is only one speaker. Alongside it, `configureMediaSink()` sets up a stereo-capable unicast receive endpoint, and a Volume Control Profile (VCP) renderer maps Bluetooth's `0` to `255` volume scale to the board's ES8311 codec:

```cpp {title="UnicastSpeaker: staging speaker and volume roles"}
BLEAudioCapAcceptor capAcceptor;
BLEAudioUnicastServer unicastServer;
BLEAudioVolumeRenderer volumeRenderer;
BLEAudioPlayer player;

// Set from the Bluetooth host task when a peer configures our sink stream
static volatile bool sinkReady = false;

void setup() {
  BLE.begin("LE Audio Speaker");
  BLEAudio audio = BLE.getAudioController();

  // Register as a coordinated set of 1 so phones and PCs can drive us via CAP
  capAcceptor = audio.createCapAcceptor();
  capAcceptor.setSetSize(1);
  capAcceptor.setRank(1);

  // Expose one stereo-capable sink endpoint (PACS + ASCS)
  unicastServer = audio.createUnicastServer();
  unicastServer.configureMediaSink();
  unicastServer.stream(0).onConfigured([](BLEAudioStream &stream) {
    sinkReady = true;  // runs on the Bluetooth task, so defer player.attach() to loop()
  });

  // Expose Volume Control Service (0..255) and forward changes to the ES8311 DAC
  volumeRenderer = audio.createVolumeRenderer();
  volumeRenderer.setInitialVolume(160);
  volumeRenderer.onStateChanged([](uint8_t volume, bool muted) {
    es8311SetVolume(muted ? 0 : (uint8_t)((volume * 100u) / 255u));
  });

  // Freeze and publish all staged GATT services (starts no audio yet)
  audio.begin();
  // hardware and advertising setup follows below
}
```

After `audio.begin()`, the sketch brings up the ES8311 codec and NS4150B amplifier, opens I2S output on `player`, and starts connectable advertising as a standalone speaker. The `es8311Begin()` helper and the `I2S_*` and `PA_CTRL` constants come from the Function CoreBoard 1 variant, so replace them with your own codec setup and pins on another board. On the other end of the link, pair it with `UnicastMic` or a phone or PC that supports the matching LE Audio role:

```cpp {title="UnicastSpeaker: opening I2S output and advertising"}
// Still in setup(), after audio.begin():
es8311Begin();                // initialize the onboard ES8311 audio codec over I2C
pinMode(PA_CTRL, OUTPUT);
digitalWrite(PA_CTRL, HIGH);  // enable the NS4150B speaker amplifier
player.begin(I2S_SCLK, I2S_LRCK, I2S_DOUT, I2S_MCLK);  // open I2S output (LC3 task stays stopped)

// Advertise as a connectable standalone speaker so a phone, PC, or mic can find us
BLEAdvertising adv = BLE.getAdvertising();
adv.setType(BLEAdvType::ConnectableScannable);
adv.setName("LE Audio Speaker");
adv.setAppearance(BLE_APPEARANCE_AUDIO_SINK_STANDALONE_SPEAKER);
adv.start();
```

The speaker doesn't know the sample rate or channel count until a peer connects and configures the stream. When that happens, `onConfigured()` fires on the Bluetooth host task and sets `sinkReady = true`, leaving `loop()` to grab the configured `Direction::Rx` stream and start the LC3 decoder task:

```cpp {title="UnicastSpeaker: binding the configured receive stream"}
void loop() {
  if (sinkReady) {
    sinkReady = false;
    player.stopPlayback();  // no-op unless a previous stream was attached

    // Retrieve the peer-configured receive (Rx) stream and bind the decoder to it
    BLEAudioStream rxStream = unicastServer.stream(BLEAudioStream::Direction::Rx);
    if (player.attach(rxStream)) {
      player.startPlayback();  // spawns the LC3 decode task and follows stream start/stop
    }
  }
  delay(100);
}
```

Once running, playback follows the stream on its own as the peer starts and stops audio. For a two-way headset, replace `configureMediaSink()` with `unicastServer.configureHeadset()` and attach a `BLEAudioRecorder` to `unicastServer.stream(BLEAudioStream::Direction::Tx)` to send microphone audio back over the same bidirectional CIS.

### Initiate a unicast stream

The [`UnicastMic` example](https://github.com/espressif/arduino-esp32/blob/release/v4.0.x/libraries/BLEAudio/examples/UnicastMic/UnicastMic.ino) flips the roles so the microphone scans for the speaker, connects, and configures the stream. Calling `createUnicastClient()` gives you one outgoing (`Tx`) stream set to the 16 kHz `LC3_16_2_1` voice preset. Each `BLEAudioCodecPreset` pairs the LC3 format with transport quality of service (QoS): SDU interval, retry budget, and maximum transport latency. `BLEAudio` also defaults to a 40 ms presentation delay so multiple receivers render in sync. Call `setPreset(BLEAudioCodecPreset::LC3_48_2_1)` for 48 kHz audio when the peer supports it, or `setQos()` to tune transport timing separately:

```cpp {title="UnicastMic: staging the unicast client, recorder, and scan"}
BLEAudio audio;
BLEAudioUnicastClient audioClient;
BLEAudioRecorder recorder;
static BTAddress peerAddress;
static volatile bool pendingConnect = false;
static volatile bool pendingStart = false;

void setup() {
  BLE.begin("LE Audio Wireless Mic");
  audio = BLE.getAudioController();

  // Fires once the ACL link is encrypted and the speaker's PACS/ASCS are discovered
  audio.onLinkReady([](uint16_t connHandle) {
    audioClient.connectAndStart(connHandle);  // configure codec/QoS, open CIS, enter Streaming
  });

  // Create a unicast initiator (defaults to 1 Tx stream with 16 kHz LC3_16_2_1)
  audioClient = audio.createUnicastClient();
  audioClient.onStarted([] {
    pendingStart = true;  // stream is live, so attach the recorder from loop()
  });
  audio.begin();

  // Open the onboard microphone ADC and I2S input (LC3 encode task stays stopped)
  es8311Begin();
  recorder.begin(I2S_SCLK, I2S_LRCK, I2S_DIN, I2S_MCLK);

  // Actively scan for the speaker by advertised name
  BLEScan scan = BLE.getScan();
  scan.setActiveScan(true);
  scan.onResult([](BLEAdvertisedDevice device) {
    if (device.getName() == "LE Audio Speaker") {
      peerAddress = device.getAddress();
      pendingConnect = true;  // defer audio.connect() to loop() off the Bluetooth task
      BLE.getScan().stop();
    }
  });
  scan.start(0);  // 0 = scan continuously until stopped
}
```

Once the scan callback spots the target speaker, `loop()` opens the connection with `audio.connect(peerAddress)` instead of `BLEClient::connect()`. Going through `audio.connect()` lets the audio engine open and encrypt the link, then read the speaker's Basic Audio Profile (`BAP`) capabilities (`PACS`) and stream control service (`ASCS`). It then fires `onLinkReady()`, where `connectAndStart()` brings the remote endpoint to `Streaming` before `loop()` binds `audioClient.stream(BLEAudioStream::Direction::Tx)` to `recorder`:

```cpp {title="UnicastMic: connecting and starting capture"}
void loop() {
  if (pendingConnect) {
    pendingConnect = false;
    // Connect through the audio engine so it encrypts the link and discovers BAP services
    audio.connect(peerAddress);
  }
  if (pendingStart) {
    pendingStart = false;
    // Bind the outgoing (Tx) stream and start encoding microphone PCM to LC3
    BLEAudioStream txStream = audioClient.stream(BLEAudioStream::Direction::Tx);
    if (recorder.attach(txStream)) {
      recorder.startCapture();
    }
  }
  delay(100);
}
```

### Send or join a stereo broadcast

In [`AuracastSource`](https://github.com/espressif/arduino-esp32/blob/release/v4.0.x/libraries/BLEAudio/examples/AuracastSource/AuracastSource.ino), `configureAuracast(name, channels)` sets up the Public Broadcast Profile (PBP) announcement, broadcast name, channel count, and 48 kHz `LC3_48_2_1` preset. Because a broadcast doesn't wait for a peer to negotiate codecs, its streams exist right away and the recorder can attach in `setup()`.

Stereo Auracast uses the two-stream `attach(leftStream, rightStream)` overload instead of the single-stream `attach(stream)` call in `UnicastSpeaker`. On the air, left and right travel on separate mono Broadcast Isochronous Streams (BIS) inside one Broadcast Isochronous Group (BIG), so a mono receiver such as a single earbud can sync to just one channel:

```cpp {title="AuracastSource: configuring and starting a stereo broadcast"}
BLEAudioBroadcastSource source;
BLEAudioRecorder recorder;

void setup() {
  BLE.begin("LE Audio Auracast Source");
  BLEAudio audio = BLE.getAudioController();

  // Configure a 2-channel (stereo) 48 kHz Public Broadcast Profile source
  source = audio.createBroadcastSource();
  source.configureAuracast("ESP32 Auracast", 2);
  // source.setBroadcastCode("my-secret-code");  // optional encryption key (up to 16 chars)
  audio.begin();

  // Broadcast stream slots exist up front, so attach left (0) and right (1) in setup()
  es8311Begin();
  recorder.begin(I2S_SCLK, I2S_LRCK, I2S_DIN, I2S_MCLK);
  recorder.attach(source.stream(0), source.stream(1));
  recorder.startCapture();

  // Start extended + periodic advertising and transmit the BIG on the air
  source.start();
}
```

The indices in `stream(0)` and `stream(1)` are zero-based Arduino stream slots, whereas BIS indices over the air start at `1`. The Function CoreBoard 1 microphone and ES8311 input path are mono, so feed a stereo source if you want separate left and right audio.

On the receiving board, [`AuracastSink`](https://github.com/espressif/arduino-esp32/blob/release/v4.0.x/libraries/BLEAudio/examples/AuracastSink/AuracastSink.ino) calls `sink.configureAuracast(name, channels)` to match the channel count and filter by broadcast name. Pass `""` to accept any broadcast, and call `sink.setBroadcastCode()` with the matching code when the broadcast is encrypted. Calling `sink.start()` scans for the announcement, syncs to periodic advertising to read the `BASE` codec and stream layout, and joins the BIG. If periodic sync drops later, the sink goes back to scanning on its own:

```cpp {title="AuracastSink: joining a stereo broadcast"}
BLEAudioBroadcastSink sink;
BLEAudioPlayer player;

void setup() {
  BLE.begin("LE Audio Auracast Sink");
  BLEAudio audio = BLE.getAudioController();

  // Auto-join an Auracast broadcast named "ESP32 Auracast" with 2 BIS channels
  sink = audio.createBroadcastSink();
  sink.configureAuracast("ESP32 Auracast", 2);
  // sink.setBroadcastCode("my-secret-code");  // must match the source when encrypted
  audio.begin();

  // Open speaker output and bind left (0) and right (1) receive stream slots
  es8311Begin();
  pinMode(PA_CTRL, OUTPUT);
  digitalWrite(PA_CTRL, HIGH);
  player.begin(I2S_SCLK, I2S_LRCK, I2S_DOUT, I2S_MCLK);
  player.attach(sink.stream(0), sink.stream(1));
  player.startPlayback();

  // Scan for the broadcast, sync to periodic advertising, and join the BIG
  sink.start();
}
```

A headless receiver with no screen or buttons can also start connectable legacy advertising alongside `sink.start()` to expose its built-in Broadcast Audio Scan Service (BASS). A phone or another ESP32 running `audio.createBroadcastAssistant()` can then connect over BLE to pick a broadcast, pass its Broadcast Code, and transfer periodic sync via Periodic Advertising Sync Transfer (PAST). The audio packets still arrive straight from the broadcaster:

```cpp {title="AuracastSink: advertising BASS for a Broadcast Assistant"}
// In setup(), alongside sink.start():
// Advertise over legacy BLE so a phone or Broadcast Assistant can connect to BASS
BLEAdvertising adv = BLE.getAdvertising();
adv.setType(BLEAdvType::ConnectableScannable);
adv.setName("LE Audio Auracast Sink");
adv.setAppearance(BLE_APPEARANCE_AUDIO_SINK_STANDALONE_SPEAKER);
adv.start();
```

## Use USB or bring your own PCM

If your board has no I2S codec, or you want to exchange audio with another peripheral, register `recorder.setPCMSource()` or `player.setPCMSink()` before calling the pinless `begin()` overload. Both callbacks process 16-bit PCM on the codec task, so pass samples through a shared ring buffer without blocking or calling BLE control APIs inside the callback.

[`UnicastUSBTransmitter`](https://github.com/espressif/arduino-esp32/blob/release/v4.0.x/libraries/BLEAudio/examples/UnicastUSBTransmitter/UnicastUSBTransmitter.ino) pairs `setPCMSource()` with `USBAudioCard` over native USB so the ESP32-S31 appears to the computer as a 48 kHz stereo USB speaker and downmixes into its default mono LE Audio stream:

```cpp {title="UnicastUSBTransmitter: feeding the recorder from USB Audio"}
#include "USB.h"
#include "USBAudioCard.h"

BLEAudioUnicastClient audioClient;
BLEAudioRecorder recorder;

// Present a 48 kHz, 16-bit stereo USB speaker to the host computer
USBAudioCard uac(48000, UAC_BPS_16, UAC_SPK_STEREO, UAC_MIC_NONE);

// USB task callback: push incoming PC stereo PCM into a shared ring buffer
void onUsbPlayback(void *data, uint16_t len);

// Codec task callback: pull PCM from that ring buffer and return samples written
size_t onUsbPcmSource(int16_t *pcm, size_t maxSamples);

void setup() {
  BLE.begin("LE Audio USB Tx");
  BLEAudio audio = BLE.getAudioController();

  // Match the 48 kHz USB rate on one outgoing LE Audio stream
  audioClient = audio.createUnicastClient();
  audioClient.setPreset(BLEAudioCodecPreset::LC3_48_2_1);
  audioClient.setSinkStreams(1);
  audio.begin();

  // Pull PCM from software instead of opening an I2S peripheral
  recorder.setPCMSource(onUsbPcmSource);
  recorder.begin();  // pinless begin() requires setPCMSource() first

  // Start the USB Audio class device on the native USB port
  uac.onData(onUsbPlayback);
  uac.begin();
  USB.begin();
}
```

[`UnicastUSBReceiver`](https://github.com/espressif/arduino-esp32/blob/release/v4.0.x/libraries/BLEAudio/examples/UnicastUSBReceiver/UnicastUSBReceiver.ino) runs the reverse path with `player.setPCMSink()` and presents the decoded Bluetooth stream to the computer as a USB microphone. Run the pair on two ESP32-S31 boards to test the wireless link over USB cables, or set the transmitter's `TARGET_NAME` to `"LE Audio Speaker"`. See the [USB example setup notes](https://github.com/espressif/arduino-esp32/tree/release/v4.0.x/libraries/BLEAudio/examples/UnicastUSBTransmitter) for the Function CoreBoard 1 native USB port and cable requirements.

When your sketch already works with encoded LC3 frames, for example to log a stream to flash, bridge it over Wi-Fi, or feed an external DSP, you can skip `BLEAudioPlayer` and `BLEAudioRecorder` and read or write raw service data units (`SDU`s) on `BLEAudioStream`. On an incoming stream, `onReceive()` delivers each packet with its sequence number and controller status flag:

```cpp {title="Raw LC3 SDUs on an incoming stream"}
BLEAudioBroadcastSink sink;

void setup() {
  BLE.begin("LE Audio Raw Sink");
  BLEAudio audio = BLE.getAudioController();

  sink = audio.createBroadcastSink();
  sink.configureAuracast("ESP32 Auracast", 1);
  audio.begin();

  // Tap raw encoded LC3 SDUs directly on the Bluetooth host task (no BLEAudioPlayer)
  BLEAudioStream rxStream = sink.stream(0);
  rxStream.onReceive([](BLEAudioStream &s, const BLEAudioSduInfo &info, const uint8_t *sdu, uint16_t len) {
    if (info.status == BLEAudioSduInfo::Status::Valid) {  // skip lost or corrupted intervals
      // forward sdu[0..len - 1] to flash, Wi-Fi, or an external DSP
    }
  });
  sink.start();
}
```

On an outgoing broadcast or unicast stream, call `write()` once per `qos().sduIntervalUs` with `codecConfig().sduOctets()` bytes while the stream is active:

```cpp {title="Raw LC3 SDUs on an outgoing stream"}
// Call once per txStream.qos().sduIntervalUs with txStream.codecConfig().sduOctets() bytes
void sendEncodedFrame(BLEAudioBroadcastSource &source, const uint8_t *lc3Frame, uint16_t len) {
  BLEAudioStream txStream = source.stream(0);
  if (txStream.isStreaming()) {     // true once the BIG or CIS is active
    txStream.write(lc3Frame, len);  // sequence numbering is managed internally
  }
}
```

## Add coordination and controls as needed

Two ESP32 boards can act as a single wireless stereo pair through CAP and the Coordinated Set Identification Profile (CSIP). Program both boards with the same product-specific 16-byte Set Identity Resolving Key via `setSirk()`, set the group size to `2`, and assign ranks `1` and `2`. Rank orders the members without picking their audio channels, so set mono `FrontLeft` and `FrontRight` locations on each board's unicast endpoint as well. After `audio.begin()`, generate a six-byte Resolvable Set Identifier (`RSI`) and place it in legacy advertising data as AD type `0x2E`:

```cpp {title="Coordinated set with SIRK and advertised RSI"}
// Shared 16-byte Set Identity Resolving Key programmed onto every member of the pair
const uint8_t productSirk[BLE_AUDIO_SIRK_SIZE] = {
  0x10, 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87,
  0x98, 0xA9, 0xBA, 0xCB, 0xDC, 0xED, 0xFE, 0x0F,
};

void setup() {
  BLE.begin("LE Audio Left Speaker");
  BLEAudio audio = BLE.getAudioController();

  // Declare a 2-speaker coordinated set (rank 1 on left, rank 2 on right)
  BLEAudioCapAcceptor capAcceptor = audio.createCapAcceptor();
  capAcceptor.setSirk(productSirk);
  capAcceptor.setSetSize(2);
  capAcceptor.setRank(1);  // use 2 on the right speaker

  // Override configureMediaSink() so this board accepts 1 mono channel (FrontLeft)
  BLEAudioUnicastServer unicastServer = audio.createUnicastServer();
  unicastServer.configureMediaSink();
  unicastServer.setMaxChannelsPerStream(1);
  unicastServer.setSinkLocation(BLEAudioLocation::FrontLeft);  // FrontRight on the second board

  audio.begin();  // must run before generateRsi()

  // Build legacy advertising data with a fresh 6-byte Resolvable Set Identifier (AD type 0x2E)
  BLEAdvertisementData advData;
  advData.setFlags(BLEAdvFlag::GeneralDisc | BLEAdvFlag::BrEdrNotSupported);
  uint8_t rsi[BLE_AUDIO_RSI_SIZE];
  if (capAcceptor.coordinatedSet().generateRsi(rsi)) {
    uint8_t ad[2 + BLE_AUDIO_RSI_SIZE] = {1 + BLE_AUDIO_RSI_SIZE, 0x2E};
    memcpy(ad + 2, rsi, sizeof(rsi));
    advData.addRaw(ad, sizeof(ad));
  }
  BLE.getAdvertising().setAdvertisementData(advData);
  BLE.getAdvertising().start();
}
```

A CAP initiator resolves that `RSI` to find both members and starts their streams together. On the initiator side, `BLEAudioUnicastClient` can also stream to multiple peers with `addPeer()`. In builds where `BLE_AUDIO_CAP_HANDOVER_SUPPORTED` is enabled, `handoverToBroadcast()` and `handoverToUnicast()` move an active CAP session between unicast and Auracast.

The GATT control profiles use the same `audio.create*()` pattern without carrying audio packets of their own. VCP and the Microphone Control Profile (MICP, which includes a disabled mute state) handle volume, per-output offset (`VOCS`), input gain (`AICS`), and microphone mute. Media playback actions, call state, hearing-aid presets, and telephony or gaming role discovery live in MCP, CCP, HAS, TMAP, and GMAP. For any controller role, call `discover(connHandle)` once the encrypted link is ready and wait for discovery to finish before sending commands:

```cpp {title="Volume controller with GATT discovery"}
BLEAudioVolumeController volCtrl;

void setup() {
  BLE.begin("LE Audio Remote");
  BLEAudio audio = BLE.getAudioController();

  volCtrl = audio.createVolumeController();

  // Discover the peer's Volume Control Service once the encrypted link is ready
  audio.onLinkReady([](uint16_t connHandle) {
    volCtrl.discover(connHandle);
  });

  // Send volume commands only after GATT discovery succeeds (range 0..255)
  volCtrl.onDiscovered([](BTStatus st, uint8_t, uint8_t) {
    if (st) {
      volCtrl.setVolume(200);
    }
  });

  // Track volume and mute notifications reported by the peer
  volCtrl.onStateChanged([](uint8_t volume, bool muted) {
    Serial.printf("Peer volume: %u, muted: %d\n", volume, muted);
  });

  audio.begin();
}
```

Sketches shared across multiple ESP32 targets can check the feature and role guards in `core/BLEGuards.h`, such as `BLE_AUDIO_SUPPORTED`, `BLE_AUDIO_LC3_SUPPORTED`, `BLE_AUDIO_UNICAST_SERVER_SUPPORTED`, and matching macros for each profile. Avoid combining `BLEAudio` with Matter in the same Arduino sketch, since Matter claims the BLE host for commissioning. If you only need raw timed packets without LC3 or LE Audio profiles, such as a custom codec or synchronized sensor streams, `<BLE.h>` provides `BLEIso` (covered in [Part 1](/blog/2026/10/arduino-bluetooth-refactor/#isochronous-channels-with-bleiso)). Both can share the host as long as `BLEAudio` starts first.

## Examples and reference

Open **File > Examples > BLEAudio** for the [six complete sketches](https://github.com/espressif/arduino-esp32/tree/release/v4.0.x/libraries/BLEAudio/examples). Start with `UnicastMic` and `UnicastSpeaker` for a connected stream, `AuracastSource` and `AuracastSink` for a broadcast, or the two USB sketches to use a computer for audio input and output. For raw isochronous transport, look under **File > Examples > BLE** for `ISO_CisCentral`, `ISO_CisPeripheral`, `ISO_BigBroadcaster`, and `ISO_BigReceiver`.

- [Arduino BLEAudio documentation](https://docs.espressif.com/projects/arduino-esp32/en/latest/libraries/ble_audio.html)
- [Arduino BLE documentation](https://docs.espressif.com/projects/arduino-esp32/en/latest/libraries/ble.html)
- [BLEAudio library README](https://github.com/espressif/arduino-esp32/blob/release/v4.0.x/libraries/BLEAudio/README.md) and [design notes](https://github.com/espressif/arduino-esp32/blob/release/v4.0.x/libraries/BLEAudio/DESIGN.md)
