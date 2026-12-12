# SkiSensor BLE Protocol
 
**Format version:** 2 · **Firmware version:** 2
 
This document is the contract between the sensor firmware (`firmware/`), the iOS app (`ios/`) and the Python tools (`tools/`). Any change here must be applied to all three sides and bumps `FORMAT_VERSION`.
 
---
 
## 1. Roles
 
| Device | BLE role (GAP) | Data role (GATT) |
|---|---|---|
| Sensor (ESP32-C3 + BNO055) | Peripheral – advertises | Server – holds the data table |
| iPhone app | Central – scans and connects | Client – writes commands, subscribes to data |
 
Each sensor accepts **one** connection at a time. The app connects to up to two sensors (left and right) in parallel.
 
**Byte order:** all multi-byte values are **little-endian** (Python `struct` prefix `<`).
 
---
 
## 2. Advertising
 
| Field | Value |
|---|---|
| Flags | `0x06` (LE General Discoverable, BR/EDR not supported) |
| Complete local name | `SkiSensor-L` or `SkiSensor-R` |
| Interval | 100 ms |
 
The service UUID is **not** included in the advertisement (flags + name + 128-bit UUID exceed the 31-byte limit). Clients must scan without a service filter and match on the name prefix `SkiSensor`.
 
The GAP device name is set to the same value as the advertised name.
 
---
 
## 3. GATT table
 
Base UUID: `c11e300X-28c5-4e60-af17-e3db1ceb992b`
 
| Name | UUID | Properties | Direction | Purpose |
|---|---|---|---|---|
| Service | `c11e3001-28c5-4e60-af17-e3db1ceb992b` | – | – | SkiSensor service |
| RX | `c11e3002-28c5-4e60-af17-e3db1ceb992b` | Write, Write Without Response | app → sensor | Commands |
| TX | `c11e3003-28c5-4e60-af17-e3db1ceb992b` | Notify | sensor → app | Sensor data packets |
| INFO | `c11e3004-28c5-4e60-af17-e3db1ceb992b` | Read | app ← sensor | Device metadata |
 
RX and TX are named from the **sensor's** point of view. RX buffer size: 32 bytes.
 
---
 
## 4. Commands (RX)
 
The first byte of a write is the opcode. Further bytes are reserved for command parameters.
 
| Opcode | Byte | Effect |
|---|---|---|
| `S` | `0x53` | Start run: resets `t_ms` to 0 and `seq` to 0, starts streaming |
| `X` | `0x58` | Stop run: stops streaming |
 
**Reserved (planned):**
 
| Opcode | Byte | Planned use |
|---|---|---|
| `T` | `0x54` | Time sync (phone time as parameter) |
| `A` | `0x41` | Acknowledge received packets up to a `seq` |
 
Unknown opcodes are ignored.
 
---
 
## 5. INFO characteristic
 
Read once after connecting. Written by the sensor before advertising starts.
 
**Format:** `<6s1sBBH` — **11 bytes**
 
| Offset | Size | Type | Field | Description |
|---|---|---|---|---|
| 0 | 6 | bytes | `device_id` | `machine.unique_id()`, unique per chip (MAC-derived) |
| 6 | 1 | ASCII | `side` | `L` (`0x4C`) or `R` (`0x52`) |
| 7 | 1 | uint8 | `firmware_version` | Firmware build version |
| 8 | 1 | uint8 | `format_version` | Version of this protocol (currently 2) |
| 9 | 2 | uint16 | `hz` | Sampling rate in Hz (currently 50) |
 
Example (left sensor): `xx xx xx xx xx xx 4C 02 02 32 00`
 
Use `device_id` (not the iOS peripheral identifier, which is assigned by iOS and differs per phone) to identify a sensor in stored data.
 
---
 
## 6. Data packets (TX notifications)
 
Each notification is one packet: a header followed by N complete rows.
 
```
[ seq: uint32 ][ row 0 ][ row 1 ] … [ row N-1 ]
   4 bytes       42 bytes each
```
 
**Header format:** `<I` — 4 bytes
 
| Field | Type | Description |
|---|---|---|
| `seq` | uint32 | Packet counter. Reset to 0 on `S`, incremented by 1 per packet |
 
**Rows per packet:** `N = (MTU − 3 − 4) // 42`
 
| MTU | Payload (MTU − 3) | Rows | Packet size |
|---|---|---|---|
| 23 (default) | 20 | 0 → sensor waits | – |
| 256 (typical iPhone) | 253 | 5 | 214 bytes |
 
The sensor does not send until the negotiated MTU fits at least one row (MTU ≥ 49).
 
**Loss detection:** a gap in `seq` means packets were lost. Within a packet, rows are contiguous.
 
---
 
## 7. Row format
 
**Format:** `<I19h` — **42 bytes**
 
All sensor values are transmitted as int16 using the BNO055's native resolution. **Divide by the scale factor** to get physical units.
 
| Offset | Size | Field | Components | Type | Scale (divide by) | Unit |
|---|---|---|---|---|---|---|
| 0 | 4 | `t_ms` | – | uint32 | – | ms since `S` |
| 4 | 6 | `accel` | x, y, z | int16 | 100 | m/s² |
| 10 | 6 | `lin_acc` | x, y, z | int16 | 100 | m/s² (gravity removed) |
| 16 | 6 | `gravity` | x, y, z | int16 | 100 | m/s² |
| 22 | 6 | `gyro` | x, y, z | int16 | 16 | °/s |
| 28 | 6 | `euler` | heading, roll, pitch | int16 | 16 | ° |
| 34 | 8 | `quat` | w, x, y, z | int16 | 16384 | unitless |
 
**Notes**
 
- `t_ms` is the sensor's monotonic clock relative to the last `S`, not wall-clock time. It drifts by up to ~1–2 s per 12 h between sensors.
- Rows are scheduled every `1000 / hz` ms. If a sensor read fails, that sample is skipped, which shows as a gap of `2 × period` (40 ms at 50 Hz) in `t_ms`.
- `euler` and `gravity` are redundant with `quat` and kept as reference values from the sensor's own fusion.
 
---
 
## 8. Decoding example (Python)
 
```python
import struct
 
HEADER = "<I"
ROW = "<I19h"
HEADER_SIZE = struct.calcsize(HEADER)   # 4
ROW_SIZE = struct.calcsize(ROW)         # 42
 
SCALES = [100] * 9 + [16] * 3 + [16] * 3 + [16384] * 4
 
def decode_packet(data: bytes):
    (seq,) = struct.unpack_from(HEADER, data, 0)
    rows = []
    for off in range(HEADER_SIZE, len(data) - ROW_SIZE + 1, ROW_SIZE):
        t_ms, *raw = struct.unpack_from(ROW, data, off)
        values = [v / s for v, s in zip(raw, SCALES)]
        rows.append({
            "t_ms": t_ms,
            "accel": values[0:3],
            "lin_acc": values[3:6],
            "gravity": values[6:9],
            "gyro": values[9:12],
            "euler": values[12:15],
            "quat": values[15:19],
        })
    return seq, rows
 
def decode_info(data: bytes):
    device_id, side, fw, fmt, hz = struct.unpack("<6s1sBBH", data)
    return {"device_id": device_id.hex(), "side": side.decode(),
            "firmware_version": fw, "format_version": fmt, "hz": hz}
```
 
---
 
## 9. Storage in App

File header (24 bytes, once):
  magic        "SKIR"     4 bytes
  file_version UInt8      1        = 1
  info         11 bytes            INFO exactly as received
  start_ms     UInt64     8        phone Unix time at Start (ms)

Then one record per packet:
  length       UInt16     2        packet length in bytes
  phone_rx_ms  UInt64     8        phone Unix time on receipt (ms)
  packet       …                   exactly as received (seq + rows)



## 9. Known limitations
 
- **No authentication:** any device in range can connect and send commands. Mitigation if needed: BLE pairing/bonding.
- **No acknowledgement / store-and-forward:** packets that fail to send are lost; the sensor does not buffer to flash yet.
- **Incomplete batch on stop:** rows collected but not yet sent when `X` arrives are dropped (< 5 rows).
- **No time sync:** `t_ms` of left and right sensors are not aligned to each other or to wall-clock time.
- **Stops on disconnect:** a dropped connection ends streaming until reconnect + `S`.
 
---
 
## 10. Changelog
 
| Version | Changes |
|---|---|
| 2 | Own UUID base `c11e300X-…`; INFO characteristic; packet header with `seq`; rows include `t_ms`; multiple rows per packet |
| 1 | Nordic UART Service UUIDs; one row per notification (`<19h`, 38 bytes, no timestamp) |
 