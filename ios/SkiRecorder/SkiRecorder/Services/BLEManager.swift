//
//  BLEManager.swift
//  SkiRecorder
//
//  Created by Daniel Lutziger on 11.12.2026.
//
import CoreBluetooth
import Observation

@Observable
final class BLEManager: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    
    private var centralManager: CBCentralManager!
    var sensors: [DiscoveredSensor] = []
    private var peripheralsByID: [UUID: CBPeripheral] = [:] // we need this, otherwise preview is not working -> store by ID and then reference it later
    private(set) var links: [UUID: SensorLink] = [:] // connected, rx, tx
    
    var readyCount: Int { links.values.filter(\.isReady).count }
    
    var isScanning = false
    private var scanStopItem: DispatchWorkItem?
    
    let recorder = Recorder()
    
    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }
    
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String // take string otherwise nil
        guard let name, name.hasPrefix(SkiProtocol.namePrefix) else { return } // filter relevant peripherals only (the ones with advertisement name SkiSensor)
        guard !sensors.contains(where : { $0.id == peripheral.identifier}) else { return } // dont add a device twice
        sensors.append(DiscoveredSensor(
            id: peripheral.identifier,
            name: name,
            rssi: rssi.intValue
        ))
        peripheralsByID[peripheral.identifier] = peripheral
        //connect(peripheral) - no autoconnect
    }
    
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            startScan()
        } else {
            print("Bluetooth is not available or not turned on.")
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let currentDate = Date()
        if let services = peripheral.services {
            for service: CBService in services {
                debugPrint("\(currentDate) - peripheral is \(peripheral) and service is \(service)")
                peripheral.discoverCharacteristics([SkiProtocol.rxUUID, SkiProtocol.txUUID, SkiProtocol.infoUUID, SkiProtocol.syncUUID], for: service)
            }
        } else if let error = error {
            debugPrint("Error: \(currentDate) - error in didDiscoverServices: \(error.localizedDescription)")
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let characteristics = service.characteristics else { return }
        guard let link = links[peripheral.identifier] else { return }
        
        for characteristic in characteristics {
            if characteristic.uuid == SkiProtocol.rxUUID {
                link.rx = characteristic
            }
            else if characteristic.uuid == SkiProtocol.txUUID {
                link.tx = characteristic
                peripheral.setNotifyValue(true, for: characteristic)
            }
            else if characteristic.uuid == SkiProtocol.infoUUID {
               peripheral.readValue(for: characteristic)
           } else if characteristic.uuid == SkiProtocol.syncUUID {
                link.sync = characteristic
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let link = links[peripheral.identifier],
            let data = characteristic.value else { return }

        switch characteristic.uuid {
        case SkiProtocol.infoUUID:
            link.info = SensorInfo(data: data)
            link.infoBytes = data
            if let info = link.info, info.formatVersion != SkiProtocol.formatVersion {
                print("⚠️ format mismatch:", info.formatVersion)
            }

        case SkiProtocol.txUUID:
            recorder.append(data, type: .data, from: peripheral.identifier)   // raw first, always
            if .nowMs - link.lastSyncMs > SkiProtocol.syncIntervalMs { startSyncBurst(link) }

            guard let packet = RowDecoder.decodePacket(data) else { return }
            if let last = link.lastSeq, packet.seq > last + 1 {
                link.lostPackets += Int(packet.seq - last - 1)
            }
            link.lastSeq = packet.seq
            link.rowCount += packet.rows.count
            link.lastRow = packet.rows.last

        case SkiProtocol.syncUUID:
            recorder.append(data, type: .sync, from: peripheral.identifier)   // phone_rx_ms = t4
            link.syncCount += 1
            sendSyncPing(link)

        default:
            break
        }
    }
    
    func connect(_ id: UUID){
        guard links[id] == nil, let p = peripheralsByID[id] else { return } // not already connected/connecting, and actually found
        links[id] = SensorLink(peripheral: p)
        if links.count >= SkiProtocol.expectedSensors {
            stopScan()
        }
        centralManager.connect(p, options: nil)
    }
    
    func disconnect(_ id: UUID) {
        guard let link = links[id] else { return }
        send(SkiProtocol.cmdStop, to: link)
        centralManager.cancelPeripheralConnection(link.peripheral)
    }
    
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        print("connected to: ", peripheral.identifier)
        peripheral.delegate = self
        peripheral.discoverServices([SkiProtocol.serviceUUID])
    }
    
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        print("failed to connect: ", peripheral.identifier)
        print("error message: ", error?.localizedDescription ?? "unknown")
        links[peripheral.identifier] = nil
    }
    
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        print("Disconnected: ", error?.localizedDescription ?? "on purpose")
        links[peripheral.identifier] = nil
    }
    
    func send(_ data: Data, to link: SensorLink) {
        guard let rx = link.rx else { return }
        link.peripheral.writeValue(data, for: rx, type: .withoutResponse)
    }

    func startRun() {
        let ready = links.filter { $0.value.isReady }
        recorder.startRun(for: ready)
        for link in ready.values {
            link.lastSeq = nil
            link.lostPackets = 0
            link.rowCount = 0
            link.lastSyncMs = 0
            link.syncPingsLeft = 0
            link.syncCount = 0
            send(SkiProtocol.cmdStart, to: link)
        }
    }
    
    var isConnected: Bool { links.values.contains { $0.isReady } }
    
    func state(for id: UUID) -> LinkState {
        guard let link = links[id] else { return .disconnected }
        return link.isReady ? .connected : .connecting
    }
    
    func startScan(for seconds: Double = 10) {
        // only scan for 10 seconds since we do not want to train battery
        guard centralManager.state == .poweredOn else { return }

        // forget sensors that aren't connected, so they're found fresh (with current signal strength)
        sensors.removeAll { links[$0.id] == nil }
        peripheralsByID = peripheralsByID.filter { links[$0.key] != nil }

        centralManager.scanForPeripherals(withServices: nil)
        isScanning = true

        scanStopItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.stopScan() }
        scanStopItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    func stopScan() {
        scanStopItem?.cancel()
        centralManager.stopScan()
        isScanning = false
    }
 
    func startSyncBurst(_ link: SensorLink) {
        link.syncPingsLeft = SkiProtocol.syncBurst
        sendSyncPing(link)
    }

    private func sendSyncPing(_ link: SensorLink) {
        guard link.syncPingsLeft > 0 else { return }
        link.syncPingsLeft -= 1
        link.lastSyncMs = .nowMs
        send(SkiProtocol.cmdSync(phoneMs: .nowMs), to: link)
    }

    func stopRun() {
        links.values.forEach { startSyncBurst($0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.links.values.forEach { self.send(SkiProtocol.cmdStop, to: $0) }
            self.recorder.stopRun()
        }
    }
}
