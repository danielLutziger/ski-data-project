import time
import bluetooth
import struct
import machine

from config import HZ, PACKET_HEADER, INFO_FORMAT, SIDE, FIRMWARE_VERSION, FORMAT_VERSION, NAME, SYNC_REPLY
from sensor import Sensor, ROW_SIZE
from ble_peripheral import BLEPeripheral

HEADER_SIZE = struct.calcsize(PACKET_HEADER)
PERIOD_MS = 1000 // HZ

class Session:
    def __init__(self):
        self.active = False
        self.start = 0
        self.seq = 0
        self.sync_request = None

    def handle_command(self, data):
        op = data[0:1]
        if op == b"S":
            self.start = time.ticks_ms()
            self.seq = 0
            self.sync_request = None
            self.active = True
        elif op == b"X":
            self.active = False
        elif op == b"T" and self.active and len(data) >= 9:
            t1 = struct.unpack_from("<Q", data, 1)[0]
            t2 = time.ticks_diff(time.ticks_ms(), self.start)    # receive time
            self.sync_request = (t1, t2)


def device_info():
    return struct.pack(INFO_FORMAT, machine.unique_id()[:6], SIDE.encode(), FIRMWARE_VERSION, FORMAT_VERSION, HZ)

def main():
    sensor = Sensor()
    session = Session()
    ble = BLEPeripheral(ble=bluetooth.BLE(), name=NAME, on_rx=session.handle_command, device_info=device_info()) # with __init__ .advertise() we already start it


    print("BLE Peripheral started. Advertising as:", ble.name)

    batch = []
    nxt = None
    errors = 0
    
    while True:
        rows_per_packet = (ble.max_payload() - HEADER_SIZE) // ROW_SIZE

        if not (session.active and ble.is_connected()) or rows_per_packet == 0:
            batch = []
            nxt = None # restart the schedule on the next run
            time.sleep_ms(20)
            continue

        if nxt is None:
            nxt = time.ticks_ms()

        if session.sync_request:
            t1, t2 = session.sync_request
            session.sync_request = None
            t3 = time.ticks_diff(time.ticks_ms(), session.start)         # send time
            ble.send(struct.pack(SYNC_REPLY, t1, t2, t3), ble.sync_handle)
        
        try:
            row = sensor.read_row(time.ticks_diff(time.ticks_ms(), session.start))
        except OSError:
            errors += 1          # skip this sample, keep the schedule
        else:
            batch.append(row)
            errors = 0
            if len(batch) >= rows_per_packet:
                ble.send(struct.pack(PACKET_HEADER, session.seq) + b"".join(batch))
                session.seq += 1
                batch = []

        nxt = time.ticks_add(nxt, PERIOD_MS)
        delay = time.ticks_diff(nxt, time.ticks_ms())
        
        if delay > 0:
            time.sleep_ms(delay)
    
if __name__ == "__main__":
    main()
