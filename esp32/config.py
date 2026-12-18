from device import SIDE, SDA_PIN, SCL_PIN
NAME = "SkiSensor-" + SIDE

I2C_ADDR = 0x29
I2C_FREQ = 100_000
I2C_TIMEOUT = 100_000

HZ = 50
FORMAT_VERSION = 3
ROW_FORMAT = "<I19h" # start format with <, 19h from our values = h * 19
SYNC_REPLY = "<QII"
PACKET_HEADER = "<I"                 # seq
FIRMWARE_VERSION = 2
INFO_FORMAT = "<6s1sBBH"              # device_id, side, fw, format, hz = 11 bytes