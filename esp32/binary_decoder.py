import numpy as np
dt = np.dtype([("t_ms","<u4"),("q","<i2",4),("la","<i2",3),("gy","<i2",3),("g","<i2",3)])
with open("log1.bin","rb") as f:
    assert f.read(4) == b"SKI1"
    hz = int.from_bytes(f.read(2), "little")
    d = np.fromfile(f, dtype=dt)
q = d["q"] / 16384; la = d["la"] / 100; gy = d["gy"] / 16; g = d["g"] / 100