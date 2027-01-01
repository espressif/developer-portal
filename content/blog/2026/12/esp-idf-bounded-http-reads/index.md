---
title: "How to tell when an ESP-IDF HTTP response fits in 4 KiB"
date: "2026-12-29"
summary: "Read a complete response into a fixed buffer. Test exact fits, truncated transfers and oversized JSON with two public data samples and a repeatable boundary test."
authors:
  - "bitpont"
tags:
  - ESP-IDF
  - Networking
  - Testing
  - Community contribution
---

Your display has room for 4,096 bytes of JSON. The HTTP client hands you exactly 4,096 bytes. Can you draw the new screen?

You need one more piece of information. If the server used chunked transfer encoding, another byte of data might still arrive. Reserve one byte for that test. When the body fits, the same byte can hold the terminating zero.

This walkthrough uses the synchronous stream interface in [ESP-IDF v6.1.1](https://docs.espressif.com/projects/esp-idf/en/v6.1.1/esp32/api-reference/protocols/esp_http_client.html). You can test the size limit on a development computer before you connect a board.

## Measure two bodies

We maintain the API used here. The [Bitpont API reference](https://www.bitpont.com/developers/api-reference/) describes both read operations. One returns a short list of markets. The other returns a time series for a single market. Both are public GET requests. You can substitute your own small and large JSON files.

```sh
base=https://www.bitpont.com/api/v1/read
curl -fsS --max-time 15 "$base/gmx.markets" -o small.json
curl -fsS --max-time 15 "$base/gmx.chart?market=btc&interval=5m" -o large.json
wc -c small.json large.json
```

On December 29, 2026, we measured 1,312 and 25,403 bytes respectively. The chart contained 300 five-minute candles. These sizes can change. They measure body bytes, excluding headers, TLS buffers and any memory a JSON parser uses.

## Set a hard limit on the read

Use this for servers you know send a positive Content-Length or chunked transfer encoding. Keep the synchronous GET in its own polling task. Configure certificate verification, a finite network timeout and identity encoding on a fresh handle. After a successful `esp_http_client_open(client, 0)`, call the function below once. It fetches the headers itself. The caller owns the handle and the storage. Save this code as `read-body.h`. In your firmware, include `esp_http_client.h` before `read-body.h` so the client types and functions are visible.

```c
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum { BODY_CAP = 4096 };

struct body {
    char bytes[BODY_CAP + 1];
    size_t size;
};

enum result { BODY_OK, BODY_OVER_LIMIT, BODY_INCOMPLETE, BODY_REJECTED };

static enum result read_body(esp_http_client_handle_t client, struct body *out)
{
    out->size = 0;
    int64_t declared = esp_http_client_fetch_headers(client);
    if (declared < 0 || esp_http_client_get_status_code(client) != 200) {
        return BODY_REJECTED;
    }
    if (declared > BODY_CAP) {
        return BODY_OVER_LIMIT;
    }

    size_t used = 0;
    for (;;) {
        int room = (int)(sizeof(out->bytes) - used);
        int n = esp_http_client_read(client, out->bytes + used, room);
        if (n < 0) {
            return BODY_INCOMPLETE;
        }
        if (n == 0) {
            break;
        }
        used += (size_t)n;
        if (used > BODY_CAP) {
            return BODY_OVER_LIMIT;
        }
    }
    if (used == 0 || !esp_http_client_is_complete_data_received(client) ||
        (declared > 0 && used != (size_t)declared)) {
        return BODY_INCOMPLETE;
    }
    out->bytes[used] = '\0';
    out->size = used;
    return BODY_OK;
}
```

Here is why the order matters.

1. Check the status before using the payload. This reader expects HTTP 200 and a nonempty body. A zero from `esp_http_client_fetch_headers()` means the length is unknown or zero. In v6.1.1 the client can also set its chunked flag for any nonpositive length. If your server relies on closing the connection to mark the end, a dropped connection can look like success. Check the server’s framing separately.
2. Keep reading after a positive short read. Some body bytes can already be in the client's receive buffer when header processing finishes. Read them before checking completion.
3. At exactly 4,096 bytes, the next request has room for one byte. A positive read now proves the body exceeds the limit. A zero read still requires the completion check. A negative read aborts this attempt. A timeout after partial progress can yield a positive count, so continue reading. A per-read timeout places no overall bound on a series of successful reads.
4. Close and clean up the handle on every exit path. An oversized response may still have unread bytes. Start the next attempt with a new connection.

Keep the storage off a small task stack. For a single polling task, a file-scope `static struct body scratch;` works. Use separate storage for concurrent readers. Give the parser exactly `scratch.size` bytes only after `BODY_OK`. On error, ignore the contents of the array.

## Test the boundary without a board

Create three valid JSON documents with the same shape. Each differs from its neighbor by a single space.

```python
from pathlib import Path

for size in (4095, 4096, 4097):
    payload = b"{" + b" " * (size - 2) + b"}"
    Path(f"case-{size}.json").write_bytes(payload)
```

In an empty directory on your computer, save this test as `host-check.c` next to `read-body.h`. The fake returns the contents of a local file in small pieces. It can also stop a transfer without setting the completion flag.

```c
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

struct stream {
    const char *data;
    int length, offset, step;
    bool chunked, finished, timeout;
};
typedef struct stream *esp_http_client_handle_t;

static int64_t esp_http_client_fetch_headers(struct stream *s)
{
    return s->chunked ? 0 : s->length + (int)s->timeout;
}

static int esp_http_client_get_status_code(struct stream *s)
{
    (void)s;
    return 200;
}

static bool esp_http_client_is_complete_data_received(struct stream *s)
{
    return s->finished && s->offset == s->length;
}

static int esp_http_client_read(struct stream *s, char *out, int room)
{
    int n = s->length - s->offset;
    if (n == 0 && s->timeout) return -1;
    if (n > s->step) n = s->step;
    if (n > room) n = room;
    memcpy(out, s->data + s->offset, (size_t)n);
    s->offset += n;
    return n;
}

#include "read-body.h"

int main(int argc, char **argv)
{
    static char data[65536];
    struct body b;
    for (int i = 1; i < argc; ++i) {
        FILE *f = fopen(argv[i], "rb");
        if (!f) return 1;
        size_t n = fread(data, 1, sizeof(data), f);
        if (ferror(f) || !feof(f) || n == 0) return 1;
        fclose(f);
        for (int step = 1; step <= 73; step += 72) {
            for (int chunk = 0; chunk <= 1; ++chunk) {
                struct stream s = {data, (int)n, 0, step, chunk, true, false};
                enum result r = read_body(&s, &b);
                if (n <= BODY_CAP) {
                    assert(r == BODY_OK && b.size == n && b.bytes[n] == 0);
                    assert(memcmp(data, b.bytes, n) == 0);
                } else {
                    assert(r == BODY_OVER_LIMIT && b.size == 0);
                    assert(s.offset == (chunk ? BODY_CAP + 1 : 0));
                }
            }
        }
        printf("%s (%zu bytes) passed\n", argv[i], n);
    }
    struct stream missing = {data, BODY_CAP, 0, 73, true, false, false};
    struct stream timeout = {data, 1312, 0, 73, false, false, true};
    assert(read_body(&missing, &b) == BODY_INCOMPLETE && b.size == 0);
    assert(read_body(&timeout, &b) == BODY_INCOMPLETE && b.size == 0);
    return 0;
}
```

Compile with assertions enabled. The harness accepts nonempty files smaller than 64 KiB and uses one-byte and 73-byte reads.

```sh
cc -std=c11 -Wall -Wextra -Werror host-check.c -o host-check
./host-check case-*.json small.json large.json
```

| Input | Expected result |
| --- | --- |
| 4,095 bytes | `BODY_OK` with a zero at offset 4,095 |
| 4,096 bytes | `BODY_OK` with a zero at offset 4,096 |
| 4,097 bytes with a known length | `BODY_OVER_LIMIT` before the first body read |
| 4,097 bytes in chunks | `BODY_OVER_LIMIT` on the extra byte |
| 4,096 bytes with a missing final chunk marker | `BODY_INCOMPLETE` |
| 1,312 bytes followed by a timeout before the declared end | `BODY_INCOMPLETE` |

We ran the read loop on a computer with simulated client calls and the captured bodies. A host test covers the buffer logic. Test TLS, networking and memory use separately on your target.

## Decide when to update the display

Transport completion is the first check. Next, parse the entire document, check the operation's state and verify its observation time. For a chart, check that the latest interval has ended. We fetched the chart at 13:49 and 13:51 UTC. The high and close of the five-minute candle starting at 13:45 changed between requests. Both downloads succeeded.

If any check fails, keep the last valid display and show the time of its last successful update. A 4 KiB limit works for the smaller sample. To plot the full chart, use an incremental parser or a service that returns only the fields you need.
