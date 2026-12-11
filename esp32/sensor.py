import time
import struct
import machine
from bno055 import BNO055
from config import SDA_PIN, SCL_PIN, I2C_ADDR, I2C_FREQ, I2C_TIMEOUT, ROW_FORMAT

ROW_SIZE = struct.calcsize(ROW_FORMAT)   # 42 bytes: t_ms + 19 values


class Sensor:
    def __init__(self):
        i2c = machine.SoftI2C(scl=machine.Pin(SCL_PIN), sda=machine.Pin(SDA_PIN),
                              freq=I2C_FREQ, timeout=I2C_TIMEOUT)
        self.imu = BNO055(i2c, address=I2C_ADDR)
        while self.imu.quaternion()[0] == 0:     # wait for sensor fusion
            time.sleep_ms(10)

    def read_row(self, t_ms):
        imu = self.imu
        # values scaled by the BNO's native factors -> int16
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
        return struct.pack(ROW_FORMAT, t_ms, *datapoint)