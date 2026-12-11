import time
import bluetooth
import machine
import struct

from config import SDA_PIN, SCL_PIN, I2C_ADDR, I2C_FREQ, HZ, ROW_FORMAT, I2C_TIMEOUT, PACKET_HEADER
from bno055 import BNO055
from ble_peripheral import BLEPeripheral

ROW_SIZE = struct.calcsize(ROW_FORMAT)   # 42 bytes: I + 19h
PERIOD_MS = 1000 // HZ

class Session:
    def __init__(self):
        self.active = False
        self.start = 0
        self.seq = 0

    def handle_command(self, data):
        op = data[0:1]
        if op == b"S":
            self.start = time.ticks_ms()
            self.active = True
            self.seq = 0
        elif op == b"X":
            self.active = False


def build_notify_obj(imu, t_ms):

    datapoint = (
        # BNO values are scaled by a factor, we scale it back and send integers for smaller payload
        [round(x * 100) for x in imu.accel()] +          # 3 values, format: hhh
        [round(x * 100) for x in imu.lin_acc()] +        # 3 values, format: hhh
        [round(x * 100) for x in imu.gravity()] +        # 3 values, format: hhh
        [round(x * 16) for x in imu.gyro()] +            # 3 values, format: hhh
        [round(x * 16) for x in imu.euler()] +           # 3 values, format: hhh
        [round(x * 16384) for x in imu.quaternion()]     # 4 values, format: hhhh
    )   # datapoint has 19 values = 19 * 4 bytes (float = 4 bytes) = 76 bytes in size for 1 row -> move to int (h) -> 38 bytes + time = 42 bytes

    #print(*datapoint)
    # pass 1 big list for the byte format, otherwise it fails, use pointer to have just values
    data = struct.pack(ROW_FORMAT, t_ms, *datapoint)
    # print(struct.calcsize(BYTE_FORMAT))
    return data

if __name__ == "__main__":
    i2c = machine.SoftI2C(scl=machine.Pin(SCL_PIN), sda=machine.Pin(SDA_PIN), freq=I2C_FREQ, timeout=I2C_TIMEOUT)
    imu = BNO055(i2c, address=I2C_ADDR)

    while imu.quaternion()[0] == 0:        # wait for sensor fusion
        time.sleep_ms(10)

    session = Session()
    ble = BLEPeripheral(ble=bluetooth.BLE(), on_rx=session.handle_command) # with __init__ .advertise() we already start it

    print("BLE Peripheral started. Advertising as:", ble.name)

    batch = []
    nxt = None

    while True:
        HEADER_SIZE = struct.calcsize(PACKET_HEADER)
        rows_per_packet = (ble.max_payload() - HEADER_SIZE) // ROW_SIZE

        if not (session.active and ble.is_connected()) or rows_per_packet == 0:
            batch = []
            nxt = None # restart the schedule on the next run
            time.sleep_ms(20)
            continue

        if nxt is None:
            nxt = time.ticks_ms()

        
        t_ms = time.ticks_diff(time.ticks_ms(), session.start)
        batch.append(build_notify_obj(imu, t_ms))

        if len(batch) >= rows_per_packet:
            ble.send(struct.pack(PACKET_HEADER, session.seq) + b"".join(batch))
            session.seq += 1
            batch = []

        nxt = time.ticks_add(nxt, PERIOD_MS)
        delay = time.ticks_diff(nxt, time.ticks_ms())
        
        if delay > 0:
            time.sleep_ms(delay)
    

    


