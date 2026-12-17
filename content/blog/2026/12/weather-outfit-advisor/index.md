---
title: "A little screen by the door that tells you what to wear using Rust and ESP32-S31-Korvo-1"
date: 2026-12-15
summary: "A first-person account of turning an ESP32-S31-Korvo-1 into a weather and outfit advisor. The device retrieves current conditions for Brno, translates them into practical clothing, rain, and UV recommendations, and presents the result on an animated display."
authors:
  - "parsa-abbasi"
tags:
  - ESP32-S31
  - Wi-Fi
  - Hardware
showTableOfContents: true
---

Every morning before work, I found myself spending more time than I wanted on the balcony, trying to understand the weather and decide what to wear.

Should I take a warm coat or just a jacket? Do I need an umbrella? Is the sun strong enough for sunscreen? What about shoes? Some mornings, I spent so long making these decisions that I ended up late for work—and sometimes I still was not dressed properly for the weather.

Of course, I checked the forecast on my phone, but it never quite gave me the practical advice I wanted. I did not just want to know the temperature or whether it might rain. I wanted something that would combine the information and simply tell me what I needed before leaving home.

So I built my own solution: a small weather advisor powered by an [ESP32-S31-Korvo-1](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32s31/esp32-s31-korvo-1/user_guide.html).

Switch it on and it connects to Wi-Fi, retrieves the current weather, and displays a short message on its 4.3-inch color screen. It tells me how cold it is, whether I need a coat or umbrella, and how strong the sun is. Once running, it keeps everything updated automatically.

This is the story of how I built it, without getting into the code.

## What I set out to make

Before I leave home, I want the board to answer three questions:

- What should I wear for the current temperature?
- Do I need an umbrella or waterproof shoes, or should I watch out for ice?
- Is the sun strong enough for sunscreen?

I chose Brno, Czechia, as the default location and [Open-Meteo](https://open-meteo.com/) as the weather service. Open-Meteo is free for non-commercial use and does not require an API key, so the device needs no account or subscription for this project.

The ESP32-S31-Korvo-1 already provides Wi-Fi and an 800 × 480 display. I did not need to add a thermometer or any other sensor. The board acts as a small connected computer: it gets weather information from the internet and turns it into practical advice.

## Step 1: Decide what the advice should say

Before working on the display, I defined the recommendations the device should give. Establishing these rules first made its advice consistent and predictable.

### What to wear

Temperature determines the basic outfit:

| Temperature | Recommendation |
|---|---|
| Below 0 °C | Heavy winter coat, warm layers, gloves, and a hat |
| 0–9 °C | Warm coat |
| 10–15 °C | Lighter coat or jacket |
| 16–21 °C | Light jacket or cardigan |
| Above 21 °C | Light, breathable clothing |

On days above 25 °C, the screen also reminds me to drink water and consider sun protection.

### What to take

Rain and snow produce their own recommendations:

- **Freezing rain:** Watch out for slippery surfaces.
- **Snow:** Wear a warm coat and waterproof shoes.
- **Heavy rain:** Take an umbrella and wear a rain jacket.
- **Rain, drizzle, or showers:** Take an umbrella.
- **No precipitation:** No rain at the moment.

### Sun protection

The UV index determines the sun protection advice:

| UV index | Recommendation |
|---|---|
| 0–2 | Low UV |
| 3–5 | Use sunscreen |
| 6–7 | Use sunscreen, wear sunglasses, and look for shade |
| 8 and above | Use strong sun protection and spend less time in direct sunlight |

These are simple rules rather than personalized health advice, but they are enough to turn a weather report into a useful reminder by the door.

## Step 2: Start from a working display setup

When I started, the project folder was empty. One of the biggest challenges was getting the display to work reliably. If nothing appeared on the screen, it would be difficult to tell whether the problem was in the application or the display configuration.

Instead of beginning with a blank hardware configuration, I studied two existing projects: a Game of Life demo and a collection of examples developed for the ESP32-S31-Korvo-1.

I used those projects as references for the display setup. I kept their pin assignments, timing settings, and method of holding image data in PSRAM before transferring it to the LCD. That gave me a known-good hardware foundation and let me focus on the weather advisor itself.

## Step 3: Connect to Wi-Fi and Open-Meteo

Because the weather information comes from the internet, the device first needs to connect to Wi-Fi. The network name and password are supplied when preparing the application for the board, so they do not have to be entered each time it starts.

At startup, the screen shows a status message while the board connects to the network and obtains an IP address from the router.

The board then makes two requests to Open-Meteo:

1. It looks up Brno through the [Open-Meteo geocoding API](https://open-meteo.com/en/docs/geocoding-api) and receives the city's latitude and longitude. The device saves the result, so it only needs to resolve the city once.
2. It uses those coordinates with the [weather forecast API](https://open-meteo.com/en/docs) to request the current temperature, weather condition, precipitation, UV index, and day-or-night status.

Brno is the default, but the location can be changed when preparing the application.

Each request has a timeout of about 30 seconds. If the service does not respond or the device cannot process the returned information, the screen displays a connection problem instead of remaining blank. The board waits briefly and tries again.

## Step 4: Turn weather data into practical advice

Open-Meteo returns numbers and weather codes. Those values are useful to an application, but not when I am standing by the door trying to choose a coat.

The next step was translating the response into short sentences:

- The temperature selects the outfit recommendation.
- The weather code becomes a description such as *Clear sky*, *Overcast*, *Light rain*, *Snow*, or *Thunderstorm*.
- The weather code and precipitation determine whether the device recommends an umbrella, waterproof shoes, or extra caution.
- The UV index selects the sun protection advice.

Day and night do not change the clothing recommendation, but they do change the background. During the day, the display shows a bright sky. At night, it switches to a darker sky with a moon and stars.

Before testing the complete application on the board, I checked these rules on a computer with sample weather reports. Freezing temperatures, rainy weather, a hot afternoon, and an evening with low UV each had to produce the expected recommendation.

## Step 5: Design the screen like a small weather app

The 4.3-inch display has enough space for large text and visual elements. I wanted the layout to be readable at a glance.

At the top is a bar containing the title **WEATHER & OUTFIT ADVISOR** and the city name. The main panel shows:

- Current temperature and weather conditions
- Recent rain or snow
- An **Outfit** recommendation
- An orange hot-weather reminder to drink water and consider sun protection
- An **Alert** section with rain, snow, or ice advice—or *No rain now*
- A **UV** section with the current index and corresponding advice

{{< figure
    default=true
    src="img/weather-advisor-rain.webp"
    alt="ESP32-S31-Korvo-1 weather advisor displaying light rain in Brno, a temperature of 3.9 degrees Celsius, a warm-coat recommendation, and an umbrella alert"
    caption="The weather advisor showing light rain and recommending a warm coat and umbrella."
    >}}

I wanted the screen to be more engaging than a static list of values, so the background changes with the conditions. A clear sky shows the sun during the day and the moon and stars at night. Clouds, fog, rain, and snow have their own animations. Rain falls as moving streaks, snowflakes drift across the display, and thunderstorms occasionally produce a lightning flash.

The animations continue behind the information without making the text difficult to read. The screen also draws progressively in horizontal bands instead of appearing all at once.

If anything goes wrong, the same layout presents a simple error state:

> **Connection problem**
>
> A short explanation
>
> **Retrying…**

## Step 6: Keep everything updated automatically

I did not want the device to require interaction after it was switched on.

After retrieving the weather successfully, it waits 30 minutes before requesting another update. The background animations continue while it waits. If an update fails, it waits 30 seconds and tries again.

This process runs continuously. I can leave the device by the front door and it will keep checking conditions throughout the day.

It is still a snapshot of the latest online weather report rather than a local weather station, but a 30-minute update interval is more than enough for the everyday advice I wanted.

## Step 7: Load the application onto the board

Once the application was ready, I built it specifically for the ESP32-S31-Korvo-1. The setup includes the Wi-Fi credentials and, when needed, a city other than Brno.

I then transferred the compiled application over a USB cable connected to the board's programming port. A serial log can show details such as the Wi-Fi connection process and latest temperature reading, but it is optional—the screen works independently during normal use.

If uploading fails because of a temporary connection problem, retrying is often enough. If the board does not enter programming mode automatically:

1. Hold **Boot**.
2. Press and release **Reset**.
3. Release **Boot**.
4. Try uploading again.

I also created a separate screen test that displays a thunderstorm, the busiest animation in the application. This helps isolate problems:

- If the test does not appear, the likely cause is the display, power, or physical connection.
- If the test works but the weather advisor does not, the likely cause is Wi-Fi or the weather service.

## A morning with the weather advisor

{{< figure
    default=true
    src="img/weather-advisor-snow.webp"
    alt="ESP32-S31-Korvo-1 weather advisor displaying light snow in Brno, a temperature of 0.1 degrees Celsius, and a waterproof-shoes alert"
    caption="The weather advisor showing light snow and recommending a warm coat and waterproof shoes."
    >}}

Imagine walking past the device before leaving home.

The top bar says **Brno**. The background is gray, with rain streaks moving across the screen. The main panel reads **4 °C** and **Rain**. Under **Outfit**, it says **Warm coat**. Under **Alert**, it recommends taking an umbrella. The UV index is low because it is a rainy morning.

Now imagine a different day. The sky is bright, the temperature reads **27 °C**, and the condition is **Clear sky**. The outfit recommendation suggests light clothing, with an additional reminder to drink water and consider sun protection. The UV section recommends sunscreen.

If the Wi-Fi connection drops, the display does not silently leave an old report on screen. Instead, it shows **Connection problem** and **Retrying…**. When the connection returns and the next request succeeds, the weather information reappears.

## What I ended up with

The final device needs only an ESP32-S31-Korvo-1, its color display, a Wi-Fi connection, and a free weather service.

It checks the weather in Brno, translates the data into practical recommendations, displays an animated sky that matches the conditions, and refreshes everything every 30 minutes.

There is no need to open a weather app, inspect several values, and decide whether I should take an umbrella. A little weather advisor now sits by the door, ready to give me one last bit of advice before I head outside.
