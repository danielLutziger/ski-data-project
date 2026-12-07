import bluetooth
from micropython import const

_CONNECT, _DISCONNECT, _WRITE, _MTU = const(1), const(2), const(3), const(21)

NAME = b"SkiSensor"
ADV = bytes((2, 0x01, 0x06, len(NAME) + 1, 0x09)) + NAME

NUS = bluetooth.UUID("6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
RX = (bluetooth.UUID("6E400002-B5A3-F393-E0A9-E50E24DCCA9E"),
      bluetooth.FLAG_WRITE | bluetooth.FLAG_WRITE_NO_RESPONSE)
TX = (bluetooth.UUID("6E400003-B5A3-F393-E0A9-E50E24DCCA9E"),
      bluetooth.FLAG_NOTIFY)

ble = bluetooth.BLE()
ble.active(True)
((rx_h, tx_h),) = ble.gatts_register_services(((NUS, (RX, TX)),))
ble.gatts_set_buffer(rx_h, 64)

def advertise():
    ble.gap_advertise(100_000, ADV)

def irq(event, data):
    if event == _CONNECT:
        print("connected", data[0])
    elif event == _DISCONNECT:
        print("disconnected")
        advertise()
    elif event == _MTU:
        print("mtu", data[1])
    elif event == _WRITE:
        conn, attr = data
        if attr == rx_h:
            print("received:", ble.gatts_read(rx_h))

ble.irq(irq)
advertise()
print("advertising")