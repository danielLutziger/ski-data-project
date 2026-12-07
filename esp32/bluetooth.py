import bluetooth
NAME = b"SkiSensor"
ADV = bytes((2, 0x01, 0x06, len(NAME) + 1, 0x09)) + NAME

ble = bluetooth.BLE()
ble.active(True)

def irq(event, data):
    print("event", event, data)

ble.irq(irq)
ble.gap_advertise(100_000, ADV)
print("advertising")