from machine import Pin, SoftI2C
import time
from bno055 import BNO055
from config import SDA_PIN, SCL_PIN, I2C_ADDR, I2C_FREQ, HZ
import struct


i2c = SoftI2C(sda=Pin(SDA_PIN), scl=Pin(SCL_PIN), freq=I2C_FREQ, timeout=100_000)
imu = BNO055(i2c, address=I2C_ADDR)

FMT = "<I4h3h3h3h"     # < little-endian (fixed byte order), I = uint32 time, h = int16
# 4 + 13*2 = 30 bytes per row

def i16(v, s):
    return int(round(v * s))



FILE = "log1.bin"
SECONDS = 20
n = 0

with open("log1.bin", "wb") as f: # open binary file for writing
    f.write(b"SKI1" + struct.pack("<H", HZ))

    while imu.quaternion()[0] == 0:      # wait for fusion to start otehrwise all readings will be zero
        time.sleep_ms(10)

    period = 1000 // HZ
    
    start = time.ticks_ms()
    nxt = start

    # 
    while time.ticks_diff(time.ticks_ms(), start) < SECONDS * 1000:
        w, x, y, z = imu.quaternion()
        la, gy, g = imu.lin_acc(), imu.gyro(), imu.gravity()
        n += 1
        t = time.ticks_diff(time.ticks_ms(), start) / 1000
        f.write(struct.pack(FMT, int(t * 1000), i16(w, 16384), i16(x, 16384), i16(y, 16384), i16(z, 16384), i16(la[0], 100), i16(la[1], 100), i16(la[2], 100), i16(gy[0], 16), i16(gy[1], 16), i16(gy[2], 16), i16(g[0], 100), i16(g[1], 100), i16(g[2], 100)))

        nxt = time.ticks_add(nxt, period)
        d = time.ticks_diff(nxt, time.ticks_ms())
        if d > 0:
            time.sleep_ms(d)
