import asyncio, struct
from bleak import BleakScanner, BleakClient

RX = "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
TX = "6e400003-b5a3-f393-e0a9-e50e24dcca9e"
FMT, ROW = "<I4h3h3h3h", 30
rows = []

def on_data(_, data):
    for i in range(0, len(data) - ROW + 1, ROW):
        rows.append(struct.unpack_from(FMT, data, i))

async def main():
    dev = await BleakScanner.find_device_by_name("SkiSensor", timeout=10)
    if dev is None:
        raise SystemExit("SkiSensor not found")
    async with BleakClient(dev) as c:
        print("connected, MTU", c.mtu_size)
        await c.start_notify(TX, on_data)
        await c.write_gatt_char(RX, b"S")
        await asyncio.sleep(10)
        await c.write_gatt_char(RX, b"X")
    t = [r[0] for r in rows]
    print(len(rows), "rows, ~", round(len(rows) / 10), "Hz, first dt", t[1] - t[0])
    print("last row:", rows[-1])

asyncio.run(main())