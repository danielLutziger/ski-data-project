import time
import bluetooth
import machine
import struct

from config import SDA_PIN, SCL_PIN, I2C_ADDR, I2C_FREQ, HZ
from bno055 import BNO055
from ble_peripheral import BLEPeripheral

BYTE_FORMAT = "<19h" # start format with <, 19h from our values = h * 19

def handle_rx(data):
    """
    Modes: 0 = stop, 1 = start, 2 = acknowlegement
    """
    if data.decode() == 0: # stop
        print("Received stop command from client.")
    elif data.decode() == 1: # start
        print("Received start command from client.")
    elif data.decode() == 2: # acknowledgement
        print("Received acknowledgement from client.")
    print("Received data from client:", data.decode())

def build_notify_obj(imu):

    datapoint = (
        # timestamp: I (unix timestamp taht will be converted)
        # BNO values are scaled by a factor, we scale it back and send integers for smaller payload
        [round(x * 100) for x in imu.accel()] +          # 3 values, format: hhh
        [round(x * 100) for x in imu.lin_acc()] +        # 3 values, format: hhh
        [round(x * 100) for x in imu.gravity()] +        # 3 values, format: hhh
        [round(x * 16) for x in imu.gyro()] +            # 3 values, format: hhh
        [round(x * 16) for x in imu.euler()] +           # 3 values, format: hhh
        [round(x * 16384) for x in imu.quaternion()]     # 4 values, format: hhhh
    )   # datapoint has 19 values = 19 * 4 bytes (float = 4 bytes) = 76 bytes in size for 1 row -> move to int (h) -> 38 bytes

    #print(*datapoint)
    # pass 1 big list for the byte format, otherwise it fails, use pointer to have just values
    data = struct.pack(BYTE_FORMAT, *datapoint)
    # print(struct.calcsize(BYTE_FORMAT))
    return data

if __name__ == "__main__":
    i2c = machine.SoftI2C(scl=machine.Pin(SCL_PIN), sda=machine.Pin(SDA_PIN), freq=I2C_FREQ)
    imu = BNO055(i2c, address=I2C_ADDR)

    ble = BLEPeripheral(ble=bluetooth.BLE(), on_rx=handle_rx) # with __init__ .advertise() we already start it

    print("BLE Peripheral started. Advertising as:", ble.name)

    while True:
        # publish data HZ
        ble.send(build_notify_obj(imu))
        time.sleep(1 // HZ)
    

    


