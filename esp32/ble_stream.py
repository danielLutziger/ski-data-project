import bluetooth, struct, time
from machine import Pin, SoftI2C
from config import HZ, SDA_PIN, SCL_PIN, I2C_ADDR, I2C_FREQ
from micropython import const
from bno055 import BNO055


CONNECT, DISCONNECT, WRITE, MTU = const(1), const(2), const(3), const(21) # EVENT 1 = CONNECT, EVENT 2 = DISCONNECT, EVENT 3 = WRITE, EVENT 21 = MTU
# Nordic UART Service UUID, 00001 for service, 00002 for RX, 00003 for TX
# TOOD: swtich to 128-bit UUIDs after testing (then I have own protocol as well)
NUS = bluetooth.UUID("6E400001-B5A3-F393-E0A9-E50E24DCCA9E") 
RX = (bluetooth.UUID("6E400002-B5A3-F393-E0A9-E50E24DCCA9E"), bluetooth.FLAG_WRITE | bluetooth.FLAG_WRITE_NO_RESPONSE)
TX = (bluetooth.UUID("6E400003-B5A3-F393-E0A9-E50E24DCCA9E"), bluetooth.FLAG_NOTIFY)

NAME = b"SkiSensor"
ADV = bytes((2, 0x01, 0x06, len(NAME) + 1, 0x09)) + NAME

# bytes we send from ESP to iPhone
FMT = "<I4h3h3h3h"     # same format as in logger.py
ROW = struct.calcsize(FMT)

# --- Bluetooth ---
ble = bluetooth.BLE()
ble.active(True)
ble.config(mtu=247)     # largest mtu size, but iPhone typically uses 185
((rx_h, tx_h),) = ble.gatts_register_services(((NUS, (RX, TX)),)) # unpack services, WRITE and NOTIFY
ble.gatts_set_buffer(rx_h, 64)

conn, active, mtu = None, False, 23 # 23 is default MTU size for BLE, 247 is max, iPhone typical = 185


# make skisensor discoverable by advertising it to other devices
def advertise():
    ble.gap_advertise(100, ADV)

# function is called whenever something happens on the BLE connection, e.g. connect, disconnect, write, mtu change, notify
def irq(event, data):
    global conn, active, mtu
    if event == CONNECT:
        conn, _, _ = data # data[0] is the connection handle, required to know which connection
        active = True
        print("Connected")
    elif event == DISCONNECT:
        conn = None # resert everything
        active = False
        print("Disconnected")
        advertise()
    elif event == WRITE: # the phone wrote the value
        # later extensions (e.g. ACK) can be implemented with this check
        if data[1] == rx_h:
            cmd = ble.gatts_read(data[1])
            print("Write:", cmd)
    elif event == MTU:
        conn, mtu = data # negotiated MTU size for data transfer
        print("MTU:", mtu)
    elif event == NOTIFY:
        conn, value_handle = data
        print("Notify:", value_handle)


ble.irq(irq)

i2c = SoftI2C(sda=Pin(SDA_PIN), scl=Pin(SCL_PIN), freq=I2C_FREQ, timeout=100_000)
imu = BNO055(i2c, address=I2C_ADDR)

def sample(t):
    q, la, gy, g = imu.quaternion(), imu.lin_acc(), imu.gyro(), imu.gravity()
    v = ([int(round(x * 16384)) for x in q] + [int(round(x * 100)) for x in la] +
         [int(round(x * 16)) for x in gy] + [int(round(x * 100)) for x in g])
    return struct.pack(FMT, t, *v)


advertise()
print("Advertising as:", NAME.decode())
period = 1000 // HZ


while True:
    if not (active and conn is not None):
        print("Waiting for connection...")
        time.sleep_ms(100)
        continue
    print("Connected, sending data...")
    print("Streaming, MTU", mtu)
    start = nxt = time.ticks_ms()
    batch = b""
    
    while active and conn is not None:
        batch += sample(time.ticks_diff(time.ticks_ms(), start))
        if len(batch) + ROW > mtu - 3: 
            try:
                ble.gatts_notify(conn, tx_h, batch)
            except OSError:
                print("Notify failed, disconnecting...")
                #ble.gap_disconnect(conn)
                pass
            batch = b""
        nxt = time.ticks_add(nxt, period)
        d = time.ticks_diff(nxt, time.ticks_ms())
        if d > 0:
            time.sleep_ms(d)

print("stopped.")

    