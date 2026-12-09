import bluetooth
from micropython import const

CONNECT, DISCONNECT, WRITE, MTU = const(1), const(2), const(3), const(21)

SERVICE_UUID = bluetooth.UUID("6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
TX = (bluetooth.UUID("6E400003-B5A3-F393-E0A9-E50E24DCCA9E"), bluetooth.FLAG_NOTIFY)
RX = (bluetooth.UUID("6E400002-B5A3-F393-E0A9-E50E24DCCA9E"), bluetooth.FLAG_WRITE | bluetooth.FLAG_WRITE_NO_RESPONSE)

SERVICE = (SERVICE_UUID, (TX, RX))

class BLEPeripheral:
    def __init__(self, ble, name="SkiSensor", on_rx=None):
        self.name = name
        self.ble = ble
        self.on_rx = on_rx
        self.ble.active(True)
        self.ble.irq(self.irq)
        ((self.tx_handle, self.rx_handle),) = self.ble.gatts_register_services((SERVICE,))
        self.ble.gatts_set_buffer(self.rx_handle, 32) # increase buffer size for receiving data
        self.connection = None
        self.mtu = 23 # we have a size of 42 bytes that we send (<I19h)
        
        # x02 = length of flags field, 0x01 = flags type, 0x06 = LE discoverable, 0x09 = complete local name type, name = device name
        self.advertising_bytes = b"\x02\x01\x06" + bytes((len(self.name) + 1, 0x09)) + self.name.encode()
        self.advertise()

    def max_payload(self):
        return self.mtu - 3

    def is_connected(self):
        return self.connection is not None

    def send(self, data):
        if not self.is_connected():
            return False
        if len(data) > self.max_payload():
            #print("Payload too big")
            return False
        try:
            self.ble.gatts_notify(self.connection, self.tx_handle, data)
            return True
        except OSError:
            return False

    def irq(self, event, data):
        if event == CONNECT:
            # on connection request time from device
            self.connection = data[0]
            print("Connected")
        elif event == DISCONNECT:
            self.connection = None
            self.mtu = 23
            self.advertise()
            print("Disconnected")
        elif event == WRITE:
            conn, value_handle = data
            if conn == self.connection and value_handle == self.rx_handle:
                cmd = self.ble.gatts_read(value_handle)
                # callback function for received data
                if self.on_rx:
                    self.on_rx(cmd)
        elif event == MTU:
            self.mtu = data[1]
            print("MTU:", data)
            print("MTU self:", self.mtu)

    def advertise(self, interval_us=100_000):
        # advertising small packets: length, type, data 
        self.ble.gap_advertise(interval_us, self.advertising_bytes)


