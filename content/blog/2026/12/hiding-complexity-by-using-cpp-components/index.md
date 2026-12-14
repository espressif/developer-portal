---
title: "Hiding Complexity by Using C++ Components"
date: "2026-12-10"
showAuthor: false
summary: "This article shows, how the complexity of accessing a satellite receiver from an ESP32 SoC can be hidden inside an ESP-IDF C++ component. First the experiment is described: an ESP32 SoC gets position fixes from an LC76G GNSS receiver and prints it on the log. Then it is shown, what goes on inside the components."
authors:
    - "christoph-oberle"
tags:
  - ESP-IDF
  - Beginner
  - C++
  - Component
---

## The Experiment
In this experiment we want to use global satellite positioning data on our ESP32 device. 

We do this by connecting an M5ATOM Lite IoT Development Kit with an LC76G GNSS receiver module. GNSS stands for Global Navigation Satellite System.

The GNSS data is read from the LC76G GNSS receiver every second.

It is written to the log every 10 seconds.

### Hardware

![Hardware](./img/m5atom-with-lc76g.webp)
For this example I have used an [M5ATOM Lite ESP32 IoT Development Kit](https://shop.m5stack.com/products/atom-lite-esp32-development-kit) and a [Waveshare LG76G GNSS receiver](https://www.waveshare.com/wiki/LC76G_GNSS_Module).

The GNSS receiver is connected to the ESP32 system through the Grove port:

| Grove port       | GNSS receiver |
|:-----------------|:--------------|
| GND (black)      | GND (brown)   |
| VCC (red)        | VCC (grey)    |
| UART Tx (white)  | Rx  (yellow)  |
| UART Rx (yellow) | Tx  (blue)    |

It is not necessary to use an M5ATOM Lite for this experiment, you can use any ESP32 SoC with two free GPIO pins.

### Software
We only need this C++ program (with less than 50 lines of code) 
* to configure the LC76G GNSS receiver,
* to sample the GNSS data every second and 
* to report the data on the log every 10 seconds.

```C++
/*
 * Example program to use lc76g_receiver functionality with elrebo-de/esp_lc76g_receiver
 * with 1 Hz refresh rate on an M5ATOM Lite
 */

#include "esp_log.h"
#include "lc76g_receiver.hpp"

static const char *tag = "Lc76gReceiver Test";

extern "C" void app_main(void)
{
    // short delay to reconnect logging
    vTaskDelay(pdMS_TO_TICKS(500)); // delay 0.5 seconds

    // enable the next statement to see DEBUG messages from class Lc76gReceiver in the LOG
    //esp_log_level_set("Lc76gReceiver", ESP_LOG_DEBUG);

    ESP_LOGI(tag, "Example Program");

    // get a pointer to the Lc76gReceiver instance
    Lc76gReceiver* lc76gReceiver = &Lc76gReceiver::getInstance();

    ESP_LOGI(tag, "Initialize Lc76gReceiver");
    lc76gReceiver->setUartNum(UART_NUM_2); // use UART_NUM_2
    lc76gReceiver->setUartBufferSize(2048); // buffer size 2048
    lc76gReceiver->setUartTxPin(26); // GPIO pin to transmit data
    lc76gReceiver->setUartRxPin(32); // GPIO pin to receive data
    lc76gReceiver->setGnssDataRefreshRate(1000); // refresh data with 1 Hz (every second)
    lc76gReceiver->initialize(); // initialize LC76G

    // lookup LC76gReceiver data every 10 seconds
    while(true) {
        ESP_LOGI(tag, "-------------------- ----------------");
        ESP_LOGI(tag, "Validity:            %s", lc76gReceiver->getValidity().c_str());
        ESP_LOGI(tag, "Date:                %s", lc76gReceiver->getDate().c_str());
        ESP_LOGI(tag, "Time:                %s", lc76gReceiver->getTime().c_str());
        ESP_LOGI(tag, "LatitudeDegMinSec:   %s", lc76gReceiver->getLatitudeDegMinSec().c_str());
        ESP_LOGI(tag, "LongitudeDegMinSec:  %s", lc76gReceiver->getLongitudeDegMinSec().c_str());
        ESP_LOGI(tag, "Altitude:            %d", lc76gReceiver->getAltitude());
        ESP_LOGI(tag, "Speed:               %d", lc76gReceiver->getSpeed());
        ESP_LOGI(tag, "DirectionOfMovement: %d", lc76gReceiver->getAngle());

        vTaskDelay(pdMS_TO_TICKS(10000)); // delay 10 seconds
    }
}
```
We are using only two components in this program:
* `esp_log` - the logging component of ESP-IDF, which supplies the `ESP_LOGI()` macro to write information to the log and
* `lc76g_receiver` - the C++ component to access an LC76G GNSS receiver, which supplies the Lc76gReceiver class to communicate with the LC76G GNSS receiver.

To deploy this program to the ESP32 device we are using ESP-IDF, the Integrated Development Framework for ESP32.

### Output
In the terminal we can see, what is going on in the program:

* First `app_main` is called by the `main_task`, 
* then, the program `Lc76gReceiver Test` starts and 
* initializes class `Lc76gReceiver`: 

```terminaloutput
I (349) main_task: Calling app_main()
I (849) Lc76gReceiver Test: Example Program
I (849) Lc76gReceiver Test: Initialize Lc76gReceiver
```
The `Lc76gReceiver` class does some logging too:
```terminaloutput
I (849) Lc76gReceiver: setUartNum: 2
I (849) Lc76gReceiver: setUartBufferSize: 2048
I (849) Lc76gReceiver: setUartTxPin: 26
I (849) Lc76gReceiver: setUartRxPin: 32
I (859) Lc76gReceiver: setGnssRefreshRate: 1000
I (859) Lc76gReceiver: initialize: Configure GenericUart gnssUart
```
Then there are messages from the underlying functionality, which is hidden inside the `Lc76gReceiver` class:
```terminaloutput
I (869) gnssUart: constructor with readCb, internal rx_task_for_pattern_detection and pattern detection
I (879) uart: queue free spaces: 20
I (879) gnssUart: Starting RX task for pattern detection ...
I (889) gnssUart: Tag: gnssUart
I (889) gnssUart: UartNum: 2
I (889) gnssUart: UartBufferSize: 2048
I (889) gnssUart: Command written: $PAIR004*3E

I (1149) gnssUart: Command written: $PAIR062,0,1*3F

I (1249) gnssUart: Command written: $PAIR062,4,1*3B

I (1349) gnssUart: Command written: $PAIR062,5,1*3A

I (1449) gnssUart: Command written: $PAIR062,1,0*3F

I (1549) gnssUart: Command written: $PAIR062,2,0*3C

I (1649) gnssUart: Command written: $PAIR062,3,0*3D

I (1749) gnssUart: Command written: $PAIR050,1000*12

```
And here we are back in the main program `Lc76gReceiver Test` again, where the GNSS data is written to the log every 10 seconds:
```terminaloutput
I (1849) Lc76gReceiver Test: -------------------- ----------------
I (1849) Lc76gReceiver Test: Validity:            V
I (1849) Lc76gReceiver Test: Date:                11.12.26
I (1849) Lc76gReceiver Test: Time:                16:13:57
I (1849) Lc76gReceiver Test: LatitudeDegMinSec:   
I (1859) Lc76gReceiver Test: LongitudeDegMinSec:  
I (1859) Lc76gReceiver Test: Altitude:            0
I (1869) Lc76gReceiver Test: Speed:               0
I (1869) Lc76gReceiver Test: DirectionOfMovement: 0
I (11879) Lc76gReceiver Test: -------------------- ----------------
I (11879) Lc76gReceiver Test: Validity:            V
I (11879) Lc76gReceiver Test: Date:                11.12.26
I (11879) Lc76gReceiver Test: Time:                16:14:07
I (11889) Lc76gReceiver Test: LatitudeDegMinSec:   
I (11889) Lc76gReceiver Test: LongitudeDegMinSec:  
I (11889) Lc76gReceiver Test: Altitude:            0
I (11899) Lc76gReceiver Test: Speed:               0
I (11899) Lc76gReceiver Test: DirectionOfMovement: 0
I (21909) Lc76gReceiver Test: -------------------- ----------------
I (21909) Lc76gReceiver Test: Validity:            V
I (21909) Lc76gReceiver Test: Date:                11.12.26
I (21909) Lc76gReceiver Test: Time:                16:14:17
I (21919) Lc76gReceiver Test: LatitudeDegMinSec:   
I (21919) Lc76gReceiver Test: LongitudeDegMinSec:  
I (21919) Lc76gReceiver Test: Altitude:            0
I (21929) Lc76gReceiver Test: Speed:               0
I (21929) Lc76gReceiver Test: DirectionOfMovement: 0
```
Until this time (about 22 seconds after boot) no positioning data is available from the GNSS receiver, only date and time are received.

But now, about 32 seconds after boot, Validity has changed to `A` and GNSS positioning data is available: 
```terminaloutput
I (31939) Lc76gReceiver Test: -------------------- ----------------
I (31939) Lc76gReceiver Test: Validity:            A
I (31939) Lc76gReceiver Test: Date:                11.12.26
I (31939) Lc76gReceiver Test: Time:                16:14:27
I (31949) Lc76gReceiver Test: LatitudeDegMinSec:   49°28'12.1256"N
I (31949) Lc76gReceiver Test: LongitudeDegMinSec:  008°45'21.2785"E
I (31959) Lc76gReceiver Test: Altitude:            394
I (31959) Lc76gReceiver Test: Speed:               0
I (31969) Lc76gReceiver Test: DirectionOfMovement: 318
I (41969) Lc76gReceiver Test: -------------------- ----------------
I (41969) Lc76gReceiver Test: Validity:            A
I (41969) Lc76gReceiver Test: Date:                11.12.26
I (41969) Lc76gReceiver Test: Time:                16:14:37
I (41979) Lc76gReceiver Test: LatitudeDegMinSec:   49°28'12.1004"N
I (41979) Lc76gReceiver Test: LongitudeDegMinSec:  008°45'21.3645"E
I (41989) Lc76gReceiver Test: Altitude:            394
I (41989) Lc76gReceiver Test: Speed:               0
I (41999) Lc76gReceiver Test: DirectionOfMovement: 318
I (51999) Lc76gReceiver Test: -------------------- ----------------
I (51999) Lc76gReceiver Test: Validity:            A
I (51999) Lc76gReceiver Test: Date:                11.12.26
I (51999) Lc76gReceiver Test: Time:                16:14:47
I (52009) Lc76gReceiver Test: LatitudeDegMinSec:   49°28'12.1087"N
I (52009) Lc76gReceiver Test: LongitudeDegMinSec:  008°45'21.4901"E
I (52019) Lc76gReceiver Test: Altitude:            394
I (52019) Lc76gReceiver Test: Speed:               0
I (52029) Lc76gReceiver Test: DirectionOfMovement: 17
I (62029) Lc76gReceiver Test: -------------------- ----------------
I (62029) Lc76gReceiver Test: Validity:            A
I (62029) Lc76gReceiver Test: Date:                11.12.26
I (62029) Lc76gReceiver Test: Time:                16:14:57
I (62039) Lc76gReceiver Test: LatitudeDegMinSec:   49°28'12.1065"N
I (62039) Lc76gReceiver Test: LongitudeDegMinSec:  008°45'21.4981"E
I (62049) Lc76gReceiver Test: Altitude:            394
I (62049) Lc76gReceiver Test: Speed:               0
I (62059) Lc76gReceiver Test: DirectionOfMovement: 17
```

... and so on ...

### Summary
We have shown, that we only need a program with less than 50 lines of code to access a GNSS satellite receiver from an ESP32 SoC. The current satellite data are available in our program without polling the GNSS receiver and can be accessed easily by getter methods.

## Looking into class Lc76gReceiver
Now we are looking inside the `Lc76gReceiver` class, which is defined in component `lc76g_receiver`, to find out how it does its work.

### Lc76gReceiver is a Highlander: There can be only one!

`Lc76gReceiver` is implemented as a Singleton class. There can be only one instance of this class in the program. To get a pointer to the one and only instance, we use this code in the program:
```C++
    // get a pointer to the Lc76gReceiver instance
    Lc76gReceiver* lc76gReceiver = &Lc76gReceiver::getInstance();
```
### Initializing Lc76gReceiver
From our program we now, what methods we have called to configure and initialize class `Lc76gReceiver`:
```C++
    ESP_LOGI(tag, "Initialize Lc76gReceiver");
    lc76gReceiver->setUartNum(UART_NUM_2); // use UART_NUM_2
    lc76gReceiver->setUartBufferSize(2048); // buffer size 2048
    lc76gReceiver->setUartTxPin(26); // GPIO pin to transmit data
    lc76gReceiver->setUartRxPin(32); // GPIO pin to receive data
    lc76gReceiver->setGnssDataRefreshRate(1000); // refresh data with 1 Hz (every second)
    lc76gReceiver->initialize(); // initialize LC76G

```
and in the log we see what these methods do:
```terminaloutput
I (849) Lc76gReceiver: setUartNum: 2
I (849) Lc76gReceiver: setUartBufferSize: 2048
I (849) Lc76gReceiver: setUartTxPin: 26
I (849) Lc76gReceiver: setUartRxPin: 32
I (859) Lc76gReceiver: setGnssRefreshRate: 1000
I (859) Lc76gReceiver: initialize: Configure GenericUart gnssUart
```
The first four calls set the UART configuration, so that we can communicate with the LC76G, the fifth call sets the GNSS refresh rate to 1 Hz (1000 ms).

Then `initialize()` is called, which does the actual configuration of the LC76G module over the UART connection.

When we look into the `initialize()` method of `Lc76gReceiver`, we find this code:
```C++
void Lc76gReceiver::initialize() {
    ESP_LOGI(tag_.c_str(), "initialize: Configure GenericUart gnssUart");

    uartConfig_ = {
        .baud_rate = 115200,
        .data_bits = UART_DATA_8_BITS,
        .parity = UART_PARITY_DISABLE,
        .stop_bits = UART_STOP_BITS_1,
        .flow_ctrl = UART_HW_FLOWCTRL_DISABLE,
        .rx_flow_ctrl_thresh = 0,
#if ESP_IDF_VERSION_MAJOR == 6
        .rx_glitch_filt_thresh = 0,
#endif
        .source_clk = UART_SCLK_DEFAULT,
        .flags = {
           .allow_pd = 0,
           .backup_before_sleep = 0,
        },
    };

    gnssUart_ = new GenericUart(
                 "gnssUart",
                 uartNum_,
                 &uartConfig_,
                 uartTxPin_,
                 uartRxPin_,
                 uartBufferSize_,
                 gnssDataCb,
                 "\n");

    // 1. send PAIR command cold start (using all available data)
    //gnssUart_->writeString("$PAIR006*3C\r\n");
    //vTaskDelay(250 / portTICK_PERIOD_MS); // delay 250 ms

    // 1. alternative: send PAIR command hot start (using all available data)
    gnssUart_->writeString("$PAIR004*3E\r\n");
    vTaskDelay(250 / portTICK_PERIOD_MS); // delay 250 ms

    // 2.a. send PAIR command to enable GAA records
    gnssUart_->writeString("$PAIR062,0,1*3F\r\n");
    vTaskDelay(100 / portTICK_PERIOD_MS); // delay 10 ms

    // 2.b. send PAIR command to enable RMC records
    gnssUart_->writeString("$PAIR062,4,1*3B\r\n");
    vTaskDelay(100 / portTICK_PERIOD_MS); // delay 10 ms

    // 2.c. send PAIR command to enable VTG records
    gnssUart_->writeString("$PAIR062,5,1*3A\r\n");
    vTaskDelay(100 / portTICK_PERIOD_MS); // delay 10 ms

    // 3.a send PAIR command to disable GLL records
    gnssUart_->writeString("$PAIR062,1,0*3F\r\n");
    vTaskDelay(100 / portTICK_PERIOD_MS); // delay 10 ms

    // 3.b. send PAIR command to disable GSA records
    gnssUart_->writeString("$PAIR062,2,0*3C\r\n");
    vTaskDelay(100 / portTICK_PERIOD_MS); // delay 10 ms

    // 3.c. send PAIR command to disable GSV records
    gnssUart_->writeString("$PAIR062,3,0*3D\r\n");
    vTaskDelay(100 / portTICK_PERIOD_MS); // delay 10 ms

    // 4. send PAIR command to set update rate
    switch(gnssDataRefreshRate_) {
        case 100:
            gnssUart_->writeString("$PAIR050,100*22\r\n");
            break;
        case 200:
            gnssUart_->writeString("$PAIR050,200*21\r\n");
            break;
        case 500:
            gnssUart_->writeString("$PAIR050,500*26\r\n");
            break;
        case 1000:
            gnssUart_->writeString("$PAIR050,1000*12\r\n");
            break;
    }
    vTaskDelay(100 / portTICK_PERIOD_MS); // delay 10 ms

    initialized_ = true;
}
```
First, a structure called `uartConfig_` is populated. 
The structure has changed with ESP-IDF version 6, so it is populated differently for version 5 and version 6.

Then, an instance of class `GenericUart` is created and finally eight commands are sent to the LC76G device through this `GenericUart` instance. They do a hot start, configure, which NMEA sentences have to be reported and set the GNSS data refresh rate.

### How the GNSS Data gets refreshed in Lc76gReceiver
In our program we have accessed the GNSS data from the LC76G module with getter methods of class `Lc76gReceiver`, like e.g.`getLongitudeDegMinSec()`. 

To find out, how those GNSS data values are refreshed in `Lc76gReceiver`, we look at the constructor of the `GenericUart` instance in method `Lc76gReceiver::initialize()`:
```C++
    gnssUart_ = new GenericUart(
                 "gnssUart",
                 uartNum_,
                 &uartConfig_,
                 uartTxPin_,
                 uartRxPin_,
                 uartBufferSize_,
                 gnssDataCb,
                 "\n");
```

The constructor of class `GenericUart`, which is used here, has this declaration:
```C++
	GenericUart(
	    std::string tag,
	    uart_port_t uart_num,
	    uart_config_t *uart_config,
	    int uart_tx_pin,
	    int uart_rx_pin,
        uint32_t uart_buffer_size,
        std::function<void(std::string)> readCb,
        std::string pattern
	);
```
The first parameter `tag` sets the tag, which is used to write to the log: `gnssUart`.

The following parameters `uart_num`, `uart_config`, `uart_tx_pin`, `uart_rx_pin` and `uart_buffer_size` are used to configure the UART to communicate with the LC76G module.

The last two parameters `readCb` and `pattern` define
* a callback function, that is called, when data is available from the LC76G device: `gnssDataCb` and
* a pattern, which triggers the callback function: `\n`.

The callback function in `Lc76gReceiver` looks like this:
```C++
extern "C" void gnssDataCb(std::string data) {
    Lc76gReceiver *lc76gReceiver = &Lc76gReceiver::getInstance(); // get pointer to class instance
    lc76gReceiver->refreshData(data); // call refreshData()
}
```
It is called, whenever a new NMEA sentence is received from the LC76G module, and it hands over the received data to method `refreshData()` of class `Lc76gReceiver`.

The `refreshData()` method interprets the `\$GNGGA`, `\$GNRMC` and `\$GNVTG` NMEA sentences and stores some of the values in the private data of class `Lc76gReceiver`, so that they can be retrieved by the getter methods:
```C++
void Lc76gReceiver::refreshData(std::string data) {
    int i = 0;
    // interpret the NMEA sentences and store current data in private data
    if(data.substr(0, 6) == "$GNGGA") {
        //allMessages.gngga = data;
        std::stringstream gngga(data);

        std::string segment;
        std::vector<std::string> seglist;

        i = 0;
        while(std::getline(gngga, segment, ','))
        {
           i++;
           seglist.push_back(segment);

           if(i>11) break;
        }

        //std::string time(seglist[1]);
        //std::string latitude(seglist[2].append(",").append(seglist[3]));
        //std::string longitude(seglist[4].append(",").append(seglist[5]));
        //std::string quality(seglist[6]);
        std::string numberOfSatellites(seglist[7]);
        //std::string hdop(seglist[8]);
        std::string orthometricHeight(seglist[9]);
        //std::string geoidSeparation(seglist[11]);

        // use orthometricHeight as altitude_
        if(orthometricHeight.length() > 0) {
            altitude_ = std::stoi(orthometricHeight);
        }
        // use nrOfSatellites as nrOfSats_
        if(numberOfSatellites.length() > 0) {
            nrOfSats_ = std::stoi(numberOfSatellites);
        }
        ESP_LOGD(tag_.c_str(), "GNGGA: alt: %d, nrOfSats: %d", altitude_, nrOfSats_);
    }
    else if(data.substr(0, 6) == "$GNRMC") {
        //allMessages.gnrmc = data;
        std::stringstream gnrmc(data);

        std::string segment;
        std::vector<std::string> seglist;

        i = 0;
        while(std::getline(gnrmc, segment, ','))
        {
            i++;
            seglist.push_back(segment);

            if(i>11) break;
        }

        std::string time(seglist[1]);
        validity_ = seglist[2];
        std::string latitude(seglist[3].append(",").append(seglist[4]));
        std::string longitude(seglist[5].append(",").append(seglist[6]));
        //std::string speedOverGroundKnots(seglist[7]);
        //std::string trueTrackAngle(seglist[8]);
        std::string date(seglist[9]);
        //std::string variation(seglist[10].append(",").append(seglist[11]));

        // format is: ddmm.ffffff,{N|S}
        if(latitude.length() >= 13) {
            latitudeDegMin_ = latitude.substr(0,2).append("°").append(latitude.substr(2,9)).append("'").append(latitude.substr(12,1));
            float floatDeg = std::stof(latitude.substr(0,2)) + std::stof(latitude.substr(2,9)) / 60;
            char deg[20];
            sprintf(deg, "%011.8f", floatDeg);
            if(0 == latitude.substr(12,1).compare("S")) strcpy(deg, std::string("-").append(deg).c_str());
            latitudeDeg_ = std::string(deg);
            float sec = std::stof(latitude.substr(4,7)) * 60;
            char degMinSec[20];
            sprintf(degMinSec, "%s°%s'%7.4f\"%s", latitude.substr(0,2).c_str(), latitude.substr(2,2).c_str(), sec, latitude.substr(12,1).c_str());
            latitudeDegMinSec_ = std::string(degMinSec);
            //ESP_LOGD(tag.c_str(), "Deg: %s, Min: %s, Sec: %7.4f, LatitudeDegMinSec: %s, LatitudeDegMin: %s, LatitudeDeg: %s", latitude.substr(0,2).c_str(), latitude.substr(2,2).c_str(), sec, gnssData.latitudeDegMinSec.c_str(), gnssData.latitudeDegMin.c_str(), gnssData.latitudeDeg.c_str());
        }

        // format is: dddmm.ffffff,{W|E}
        if(longitude.length() >= 14) {
            longitudeDegMin_ = longitude.substr(0,3).append("°").append(longitude.substr(3,9)).append("'").append(longitude.substr(13,1));
            float floatDeg = std::stof(longitude.substr(0,3)) + std::stof(longitude.substr(3,9)) / 60;
            char deg[20];
            sprintf(deg, "%012.8f", floatDeg);
            if(0 == longitude.substr(13,1).compare("W")) strcpy(deg, std::string("-").append(deg).c_str());
            longitudeDeg_ = std::string(deg);
            float sec = std::stof(longitude.substr(5,7)) * 60;
            char degMinSec[20];
            sprintf(degMinSec,"%s°%s'%7.4f\"%s", longitude.substr(0,3).c_str(), longitude.substr(3,2).c_str(), sec, longitude.substr(13,1).c_str());
            longitudeDegMinSec_ = std::string(degMinSec);
            //ESP_LOGD(tag.c_str(), "Deg: %s, Min: %s, Sec: %7.4f, LongitudeDegMinSec: %s, LongitudeDegMin: %s, LongitudeDeg: %s", longitude.substr(0,3).c_str(), longitude.substr(3,2).c_str(), sec, gnssData.longitudeDegMinSec.c_str(), gnssData.longitudeDegMin.c_str(), gnssData.longitudeDeg.c_str());
        }

        if(time.length() >= 6) {
            time_ = time.substr(0,2).append(":").append(time.substr(2,2)).append(":").append(time.substr(4,2));
        }

        if(date.length() >= 6) {
            date_ = date.substr(0,2).append(".").append(date.substr(2,2)).append(".").append(date.substr(4,2));
        }

        ESP_LOGD(tag_.c_str(), "GNRMC: latDegMinSec: %s, latDeg: %s, lonDegMinSec: %s, lonDeg: %s, date: %s, time: %s", latitudeDegMinSec_.c_str(), latitudeDeg_.c_str(), longitudeDegMinSec_.c_str(), longitudeDeg_.c_str(), date_.c_str(), time_.c_str());
    }
    else if(data.substr(0, 6) == "$GNVTG") {
        //allMessages.gnvtg = data;
        std::stringstream gnvtg(data);

        std::string segment;
        std::vector<std::string> seglist;

        i = 0;
        while(std::getline(gnvtg, segment, ','))
        {
           i++;
           seglist.push_back(segment);

           if(i>7) break;
        }

        std::string trueTrackAngle(seglist[1]);
        //std::string magneticTrackAngle(seglist[3]);
        //std::string speedOverGroundKnots(seglist[5]);
        std::string speedOverGroundKilometers(seglist[7]);

        // verwende trueTrackAngle im scale widget (Compass)
        if(trueTrackAngle.length() > 0) {
            angle_ = std::stoi(trueTrackAngle);

        }
        // verwende speedOverGroundKilometers im label widget (tacho)
        if(speedOverGroundKilometers.length() > 0) {
            speed_ = std::stoi(speedOverGroundKilometers);
        }
        ESP_LOGD(tag_.c_str(), "GNVTG: speed: %d, angle: %d", speed_, angle_);
    }
    else ESP_LOGD(tag_.c_str(), "gnssDataCb: unhandled NMEA sentence: %s", data.substr(0, data.find_first_of("\r\n")).c_str());
}
```

Now, when the `Lc76gReceiver` class is initialized, we can start to retrieve the data by using the getter methods:
```C++
        ESP_LOGI(tag, "-------------------- ----------------");
        ESP_LOGI(tag, "Validity:            %s", lc76gReceiver->getValidity().c_str());
        ESP_LOGI(tag, "Date:                %s", lc76gReceiver->getDate().c_str());
        ESP_LOGI(tag, "Time:                %s", lc76gReceiver->getTime().c_str());
        ESP_LOGI(tag, "LatitudeDegMinSec:   %s", lc76gReceiver->getLatitudeDegMinSec().c_str());
        ESP_LOGI(tag, "LongitudeDegMinSec:  %s", lc76gReceiver->getLongitudeDegMinSec().c_str());
        ESP_LOGI(tag, "Altitude:            %d", lc76gReceiver->getAltitude());
        ESP_LOGI(tag, "Speed:               %d", lc76gReceiver->getSpeed());
        ESP_LOGI(tag, "DirectionOfMovement: %d", lc76gReceiver->getAngle());
```
### Summary
Class `Lc76gReceiver` hides all the complexity of accessing the LC76G GNSS receiver module from the user.

It also hides the complexity of analysing the NMEA sentences, which are sent from the LC76G GNSS receiver module to the caller.

And it hides differences in structure `uart_config_t` between ESP-IDF version 5 and version 6.

And last but not least it hides the complexity of using a callback function to refresh the positioning data every second.

## Looking into class GenericUart
We already know, that the communication of our program with the LC76G GNSS receiver module is done over UART communication. The complexity of this communication protocol is hidden inside class `Lc76gReceiver`. But even class `Lc76gReceiver` does not implement the UART communication itself, but again uses an other component `generic_uart` which hides the complexity of UART communication from class `Lc76gReceiver`.

So let us look into class `GenericUart`, which is defined in component `generic_uart`.

We already have got some hints, how `GenericUart` is working, in the terminal output of our program: 
```terminaloutput
I (869) gnssUart: constructor with readCb, internal rx_task_for_pattern_detection and pattern detection
I (879) uart: queue free spaces: 20
I (879) gnssUart: Starting RX task for pattern detection ...
```
In the log message at 869 ms, the class `GenericUart` tells us, that it uses the constructor with readCb, internal rx_task_for_pattern_detection and pattern detection. 

And at 879 ms we get the info "uart: queue free spaces: 20". This means, that the internal uart functionality of our ESP32 SoC has created an event queue with 20 slots.

Also at 879 ms class `GenericUart` tells us, that it is starting an RX task for pattern detection.

In the description of `Lc76gReceiver` we have already talked about the readCb callback function `gnssDataCb` of `GenericUart` and about the pattern `\n`, that is used to detect line ends. 

### The constructor used
Let us now open up the class `GenericUart` and look into the constructor, that is used in class `Lc76gReceiver`:
```C++
GenericUart::GenericUart( std::string tag,
                          uart_port_t uart_num,
                          uart_config_t *uart_config,
                          int uart_tx_pin,
                          int uart_rx_pin,
                          uint32_t uart_buffer_size,
                          std::function<void(std::string)> readCb,
                          std::string pattern
                        ) : tag(tag),
                            uart_num(uart_num),
                            uart_buffer_size(uart_buffer_size),
                            uart_config(uart_config),
                            uart_tx_pin(uart_tx_pin),
                            uart_rx_pin(uart_rx_pin),
                            rx_task(NULL),
                            pattern(pattern),
                            readCb(std::move(readCb)),
                            rx_task_handle(NULL),
                            uart_initialized(false),
                            data(NULL) {

    ESP_LOGI(this->tag.c_str(), "constructor with readCb, internal rx_task_for_pattern_detection and pattern detection");
    //ESP_LOGI(this->tag.c_str(), "UART_HW_FIFO_LEN(%i): %i", uart_num, UART_HW_FIFO_LEN(uart_num));
    this->uart_initialized = this->initialize();
}
```

As we see, the constructor sets the internal data from the parameters.

Then it writes this to the log:
```terminaloutput
I (869) gnssUart: constructor with readCb, internal rx_task_for_pattern_detection and pattern detection
```

Then it calls method `initialize()`:

### The method initialize()
```C++
bool GenericUart::initialize() {
    esp_err_t ret;

    // initialization of data buffer
    if(!this->data) {
        this->data = (uint8_t *)malloc(this->uart_buffer_size);
        if(!this->data) {
            ESP_LOGE(this->tag.c_str(), "Failed to allocate RX buffer");
            return false;
        }
    }

    // Install UART driver
    if(this->rx_task || this->readCb) {
        // if an rx_task function is defined, then install driver with an event queue
        ret = uart_driver_install(this->uart_num, this->uart_buffer_size * 2, this->uart_buffer_size * 2, 20, &this->uart_queue, 0 /*ESP_INTR_FLAG_IRAM*/);
    }
    else {
        // if no rx_task function is defined, then install driver without an event queue
        ret = uart_driver_install(this->uart_num, this->uart_buffer_size * 2, this->uart_buffer_size * 2, 0, NULL, 0);
    }

    if (ret != ESP_OK) {
        ESP_LOGE(tag.c_str(), "Failed to install UART driver");
        return false;
    }

    // Configure UART parameters
    ret = uart_param_config(this->uart_num, this->uart_config);
    if (ret != ESP_OK) {
        ESP_LOGE(tag.c_str(), "Failed to configure UART parameters");
        uart_driver_delete(this->uart_num);
        return false;
    }

    // Set UART pins(TX, RX, RTS, CTS, DTR, DSR)
    #if ESP_IDF_VERSION_MAJOR == 6
        ret = uart_set_pin(this->uart_num, this->uart_tx_pin, this->uart_rx_pin, UART_PIN_NO_CHANGE, UART_PIN_NO_CHANGE, UART_PIN_NO_CHANGE, UART_PIN_NO_CHANGE);
    #elif ESP_IDF_VERSION_MAJOR < 6
        ret = uart_set_pin(this->uart_num, this->uart_tx_pin, this->uart_rx_pin, UART_PIN_NO_CHANGE, UART_PIN_NO_CHANGE);
    #endif
    if (ret != ESP_OK) {
        ESP_LOGE(tag.c_str(), "Failed to set UART pins");
        uart_driver_delete(this->uart_num);
        return false;
    }

    // configure rx_timeout, so that UART_DATA event is triggered after every byte stream,
    // even when FIFO buffer is full
    // this feature does not work with pattern detection
    if(this->pattern.length() == 0) uart_set_always_rx_timeout(this->uart_num, true);

    // Create RX task, if function given
    if(rx_task != NULL) {
        ESP_LOGI(tag.c_str(), "Starting RX task...");
        xTaskCreate(rx_task, "uart_rx_task", 4096, (void *) this, 10, &this->rx_task_handle);
    }
    else if(this->readCb != NULL && this->pattern.length() == 0) {
        ESP_LOGI(tag.c_str(), "Starting RX task for read until timeout ...");
        xTaskCreate(rx_task_for_read_until_timeout, "uart_rx_task_for_read_until_timeout", 4096, (void *) this, 10, &this->rx_task_handle);
    }
    else if(this->readCb != NULL && this->pattern.length() > 0) {
        ESP_LOGI(tag.c_str(), "Starting RX task for pattern detection ...");
        xTaskCreate(rx_task_for_pattern_detection, "uart_rx_task_for_pattern_detection", 4096, (void *) this, 10, &this->rx_task_handle);
        // activate pattern detection
        ESP_ERROR_CHECK(uart_enable_pattern_det_baud_intr(this->uart_num, *pattern.c_str(), pattern.length(), 9, 0, 0));
        // stores up to 50 found pattern positions in an internal queue
        ESP_ERROR_CHECK(uart_pattern_queue_reset(this->uart_num, 50));
    }

    return true;
}
```
Because we have set `this->readCb` and `this->pattern`
* the uart driver is installed with an event queue
* `uart_set_always_rx_timeout()` is not called
* task `rx_task_for_pattern_detection()` is created
* `uart_enable_pattern_det_baud_intr()` is called for the given pattern
* `uart_pattern_queue_reset()` is called with an internal pattern queue for up to 50 patterns.

The call to function `uart_driver_install` writes this to the log:
```terminaloutput
I (879) uart: queue free spaces: 20
```
and the `initialize()` method writes to the log, which rx_task it is starting:
```terminaloutput
I (879) gnssUart: Starting RX task for pattern detection ...
```

The UART is now listening for GNSS data from the LC76G device and triggering events in an event queue that is read in task `rx_task_for_pattern_detection`.

### The task rx_task_for_pattern_detection()
So let's look into this task:
```C++
extern "C" void rx_task_for_pattern_detection(void *arg)
{
    GenericUart* uart = (GenericUart *) arg;
    uart_event_t event;

    if (uart->getData() == NULL) {
        ESP_LOGE(uart->getTag().c_str(), "no memory for RX buffer!");
        vTaskDelete(NULL);
    }

    ESP_LOGI(uart->getTag().c_str(), "Tag: %s", uart->getTag().c_str());
    ESP_LOGI(uart->getTag().c_str(), "UartNum: %d", uart->getUartNum());
    ESP_LOGI(uart->getTag().c_str(), "UartBufferSize: %d", uart->getUartBufferSize());

    while (1) {
        // Wait for UART events with timeout to allow task yielding
        if (xQueueReceive(uart->getUartQueue(), (void *)&event, pdMS_TO_TICKS(100))) {
            switch (event.type) {
                case UART_PATTERN_DET: {
                    int pos;
                    // fetch all valid positions from the pattern queue
                    // if there is an event in the queue which has no corresponding pattern position
                    // in the pattern queue. pos == -1 and is ignored silently (no log, no flush!)
                    while ((pos = uart_pattern_get_pos(uart->getUartNum())) != -1) {
                        pos = uart_pattern_pop_pos(uart->getUartNum());
                        if (pos >= uart->getUartBufferSize() - 1) {
                            ESP_LOGW(uart->getTag().c_str(), "record too long (%d Bytes) for uart_buffer_size, it is discarded", pos + 1);
                            uart_flush_input(uart->getUartNum());
                            ESP_ERROR_CHECK(uart_pattern_queue_reset(uart->getUartNum(), 50));
                            break;
                        }

                        uint8_t* data = uart->getData();
                        int read_len = uart_read_bytes(uart->getUartNum(), data, pos + 1, pdMS_TO_TICKS(100));
                        if (read_len >= 0) {
                            data[read_len] = '\0';
                            char *nmea_start = strchr((char *)data, '$');
                            if (nmea_start != NULL) {
                                if(uart->getReadCb()) uart->getReadCb()(std::string(nmea_start));
                            }
                        }
                        else {
                            ESP_LOGI(uart->getTag().c_str(), "uart_read_bytes read_len=%d", read_len);
                        }
                    }
                    break;
                }

                case UART_DATA:
                {
                    break;
                }

                case UART_FIFO_OVF:
                    ESP_LOGW(uart->getTag().c_str(), "UART FIFO overflow");
                    uart_flush_input(uart->getUartNum());
                    ESP_ERROR_CHECK(uart_pattern_queue_reset(uart->getUartNum(), 50));
                    xQueueReset(uart->getUartQueue());
                    break;

                case UART_BUFFER_FULL:
                    ESP_LOGW(uart->getTag().c_str(), "UART ring buffer full");
                    uart_flush_input(uart->getUartNum());
                    ESP_ERROR_CHECK(uart_pattern_queue_reset(uart->getUartNum(), 50));
                    xQueueReset(uart->getUartQueue());
                    break;

                default:
                    break;
            }
        }
        // Yield to other tasks periodically
        taskYIELD();
    }
    vTaskDelete(NULL);
}
```
When this task is started, it writes this to the log:
```terminaloutput
I (889) gnssUart: Tag: gnssUart
I (889) gnssUart: UartNum: 2
I (889) gnssUart: UartBufferSize: 2048
```
Then it stays quiet and listens to the event queue.

Every time a `UART_PATTERN_DET` event is detected, it finds the NMEA sentences and calls the callback function `this->readCb((std::string(nmea_start))` for every NMEA sentence.

The rest is housekeeping.

### Summary
Once again we see, how much complexity is hidden from the calling class `Lc76gReceiver`. That complexity stays in the called class `GenericUart`:

* the initialization of the UART driver with an event queue
* the creation of a task, which listens to the event queue
* the logic inside the task, which interprets the given pattern

## Final comments
This solution is not perfect!

I can think of many issues, that could be improved.

But what is clear already now, is the answer to these questions: 
* Is it a problem of the program itself?
* Is ist a problem of class `Lc76gReceiver`?
* Is it a problem of class `GenericUart`?

So improvements of the solution are already structured.

I hope that I was able to show, how using C++ components is a great way to hide the complexity of such features from the user.

You can find this solution on the [ESP Component Registry](https://components.espressif.com/components/elrebo-de/lc76g_receiver) or in my GitHub repository [elrebo-de/esp_lc76g_receiver](https://github.com/elrebo-de/esp_lc76g_receiver)

The example used here is taken from `examples/01.read_with_1hz_on_M5ATOM_Lite`.
