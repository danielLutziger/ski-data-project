import machine
from config import SDA_PIN, SCL_PIN, I2C_FREQ
from bno055 import BNO055

i2c = machine.SoftI2C(scl=machine.Pin(SCL_PIN), sda=machine.Pin(SDA_PIN), freq=I2C_FREQ)
print([hex(a) for a in i2c.scan()])
bno = BNO055(i2c=i2c, address=0x29)
