import CoreBluetooth
import LWPCodec

/// Translates between CoreBluetooth and `BluetoothEvent`. Keep logic out of here: it runs only with real hardware.
final class CoreBluetoothDriver: NSObject, BluetoothDriver {
    /// LWP 3, LEGO Specific GATT Service
    private let serviceUUID = CBUUID(string: "00001623-1212-EFDE-1623-785FEABCD123")
    private let characteristicUUID = CBUUID(string: "00001624-1212-EFDE-1623-785FEABCD123")

    private let onEvent: @Sendable (BluetoothEvent) -> Void
    private var manager: CBCentralManager!
    /// CoreBluetooth does not keep discovered peripherals alive.
    private var discovered: [UUID: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var characteristic: CBCharacteristic?
    private var hasWritten = false

    init(queue: DispatchSerialQueue, onEvent: @escaping @Sendable (BluetoothEvent) -> Void) {
        self.onEvent = onEvent
        super.init()
        manager = CBCentralManager(
            delegate: self, queue: queue, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func startScanning() {
        // Duplicates are needed because manufacturer data can arrive later than the first advertisement.
        manager.scanForPeripherals(
            withServices: [serviceUUID], options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    func stopScanning() {
        // CoreBluetooth logs an API misuse if it is not powered on.
        if manager.state == .poweredOn { manager.stopScan() }
    }

    func connect(to id: UUID) {
        guard let peripheral = discovered[id] else {
            onEvent(.disconnected(reason: "Unknown peripheral"))
            return
        }
        self.peripheral = peripheral
        // After a reconnect the characteristic has to be found and subscribed to again.
        characteristic = nil
        hasWritten = false
        peripheral.delegate = self
        manager.connect(peripheral)
    }

    func cancelConnection() {
        if let peripheral, manager.state == .poweredOn { manager.cancelPeripheralConnection(peripheral) }
    }

    /// `canSendWriteWithoutResponse` has been reported to stay false until something is written, without a later
    /// callback, so the first write goes ahead regardless.
    var canWrite: Bool {
        guard let peripheral, characteristic != nil else { return false }
        return peripheral.canSendWriteWithoutResponse || !hasWritten
    }

    func write(_ data: Data) {
        guard let peripheral, let characteristic else { return }
        hasWritten = true
        peripheral.writeValue(data, for: characteristic, type: .withoutResponse)
    }

    private func failSetup(_ reason: String) {
        cancelConnection()
        onEvent(.disconnected(reason: reason))
    }
}

extension CoreBluetoothDriver: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: onEvent(.available)
        case .poweredOff: onEvent(.unavailable(.poweredOff))
        case .unauthorized: onEvent(.unavailable(.unauthorized))
        case .unsupported: onEvent(.unavailable(.unsupported))
        case .unknown, .resetting: break  // Temporary; another update follows.
        @unknown default: break
        }
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any],
        rssi: NSNumber
    ) {
        discovered[peripheral.identifier] = peripheral
        let manufacturerData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        onEvent(
            .discovered(
                DiscoveredHub(
                    id: peripheral.identifier,
                    name: advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name,
                    advertisement: manufacturerData.flatMap { Advertisement(manufacturerData: $0) },
                    rssi: rssi.intValue)))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([serviceUUID])
    }

    func centralManager(
        _ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?
    ) {
        onEvent(.disconnected(reason: error?.localizedDescription))
    }

    func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?
    ) {
        onEvent(.disconnected(reason: error?.localizedDescription))
    }
}

extension CoreBluetoothDriver: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            failSetup(error?.localizedDescription ?? "LEGO Hub Service not found")
            return
        }
        peripheral.discoverCharacteristics([characteristicUUID], for: service)
    }

    func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?
    ) {
        guard let characteristic = service.characteristics?.first(where: { $0.uuid == characteristicUUID })
        else {
            failSetup(error?.localizedDescription ?? "LEGO Hub Characteristic not found")
            return
        }
        self.characteristic = characteristic
        peripheral.setNotifyValue(true, for: characteristic)
    }

    func peripheral(
        _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: (any Error)?
    ) {
        guard characteristic.isNotifying else {
            failSetup(error?.localizedDescription ?? "Notifications are off")
            return
        }
        onEvent(.ready(maxWriteLength: peripheral.maximumWriteValueLength(for: .withoutResponse)))
    }

    func peripheral(
        _ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?
    ) {
        if let value = characteristic.value { onEvent(.received(value)) }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        onEvent(.canWriteAgain)
    }
}
