import AppKit
import Combine
import CoreBluetooth
import DaylineCore
import Foundation

// The desk display's Bluetooth link. The Mac is the central: it looks for
// the one service the firmware advertises, writes status lines to it and
// listens for command lines. The wire format lives in `DeviceLink.swift`.

/// What Settings shows next to the switch.
enum DeviceConnectionState: Equatable, Sendable {
    case off
    /// This build has no Bluetooth usage text, so macOS would end the app.
    case unavailable
    case bluetoothOff
    case notAllowed
    case searching
    case connecting(name: String)
    case connected(name: String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var label: String {
        switch self {
        case .off: return "Off"
        case .unavailable: return "Not available in this build"
        case .bluetoothOff: return "Bluetooth is off"
        case .notAllowed: return "Bluetooth is not allowed for Dayline"
        case .searching: return "Looking for the display…"
        case .connecting(let name): return "Connecting to \(name)…"
        case .connected(let name): return "Connected to \(name)"
        }
    }
}

/// Created, called and called back on the main thread only: the central
/// manager is given the main queue, so every delegate method lands there.
final class DeviceBridge: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    var onState: (@MainActor (DeviceConnectionState) -> Void)?
    var onCommand: (@MainActor (DeviceCommand) -> Void)?
    /// A display was found for the first time: its identifier and name.
    var onPaired: (@MainActor (String, String) -> Void)?

    private let serviceID = CBUUID(string: DeviceLink.serviceUUID)
    private let statusID = CBUUID(string: DeviceLink.statusUUID)
    private let commandID = CBUUID(string: DeviceLink.commandUUID)

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var statusCharacteristic: CBCharacteristic?
    private var enabled = false
    private var knownID: UUID?
    private var state: DeviceConnectionState = .off
    private var incoming = DeviceLineBuffer()
    /// The pieces of the line being written, and the newest line waiting
    /// behind it. Only the newest matters, so a slow link never queues up.
    private var outgoing: [Data] = []
    private var waiting: Data?

    /// macOS ends a process that touches Bluetooth without a usage string.
    /// The bare SwiftPM binary has no Info.plist, so it stays away.
    static var isAvailable: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil
    }

    var isConnected: Bool { state.isConnected }

    func setEnabled(_ on: Bool, knownID: String?) {
        self.knownID = knownID.flatMap(UUID.init(uuidString:))
        guard on != enabled else { return }
        enabled = on
        if on {
            guard Self.isAvailable else {
                publish(.unavailable)
                return
            }
            if let central {
                centralManagerDidUpdateState(central)
            } else {
                // Creating the manager is what makes macOS ask for Bluetooth.
                central = CBCentralManager(delegate: self, queue: .main)
            }
        } else {
            dropConnection()
            central?.stopScan()
            publish(.off)
        }
    }

    /// Lets go of the remembered display and looks for one again.
    func forget() {
        knownID = nil
        dropConnection()
        if enabled, let central, central.state == .poweredOn { search() }
    }

    /// Sends a status line, replacing any that has not gone out yet.
    func send(_ line: Data) {
        guard state.isConnected, statusCharacteristic != nil else { return }
        if outgoing.isEmpty {
            begin(line)
        } else {
            waiting = line
        }
    }

    // MARK: Connection

    private func publish(_ next: DeviceConnectionState) {
        guard next != state else { return }
        state = next
        let handler = onState
        MainActor.assumeIsolated { handler?(next) }
    }

    private func dropConnection() {
        if let peripheral, let central {
            central.cancelPeripheralConnection(peripheral)
        }
        clearLink()
    }

    private func clearLink() {
        peripheral?.delegate = nil
        peripheral = nil
        statusCharacteristic = nil
        outgoing = []
        waiting = nil
        incoming.reset()
    }

    private func search() {
        guard enabled, let central, central.state == .poweredOn, peripheral == nil else { return }
        if let knownID, let known = central.retrievePeripherals(withIdentifiers: [knownID]).first {
            // A connection request does not time out, so this is also how the
            // display comes back after it was out of range or switched off.
            connect(known)
            return
        }
        publish(.searching)
        central.scanForPeripherals(withServices: [serviceID], options: nil)
    }

    private func connect(_ target: CBPeripheral) {
        guard let central else { return }
        central.stopScan()
        peripheral = target
        target.delegate = self
        publish(.connecting(name: target.name ?? "Dayline display"))
        central.connect(target, options: nil)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard enabled else { return }
        switch central.state {
        case .poweredOn:
            search()
        case .unauthorized:
            clearLink()
            publish(.notAllowed)
        case .unsupported:
            clearLink()
            publish(.unavailable)
        case .poweredOff:
            clearLink()
            publish(.bluetoothOff)
        default:
            // Resetting or not known yet: another update follows.
            clearLink()
            publish(.searching)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard enabled, self.peripheral == nil else { return }
        // Once a display is remembered, no other one is ever connected to.
        if let knownID, peripheral.identifier != knownID { return }
        connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === self.peripheral else { return }
        peripheral.discoverServices([serviceID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        guard peripheral === self.peripheral else { return }
        clearLink()
        search()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        guard peripheral === self.peripheral else { return }
        clearLink()
        search()
    }

    // MARK: Service

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === self.peripheral else { return }
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceID }) else {
            dropConnection()
            search()
            return
        }
        peripheral.discoverCharacteristics([statusID, commandID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        guard peripheral === self.peripheral else { return }
        let found = service.characteristics ?? []
        guard let status = found.first(where: { $0.uuid == statusID }),
              let command = found.first(where: { $0.uuid == commandID }) else {
            dropConnection()
            search()
            return
        }
        statusCharacteristic = status
        peripheral.setNotifyValue(true, for: command)
        let name = peripheral.name ?? "Dayline display"
        if knownID == nil {
            knownID = peripheral.identifier
            let identifier = peripheral.identifier.uuidString
            let handler = onPaired
            MainActor.assumeIsolated { handler?(identifier, name) }
        }
        publish(.connected(name: name))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral === self.peripheral, characteristic.uuid == commandID,
              let data = characteristic.value else { return }
        let commands = incoming.append(data).compactMap { DeviceCommand(line: $0) }
        guard !commands.isEmpty else { return }
        let handler = onCommand
        MainActor.assumeIsolated {
            for command in commands { handler?(command) }
        }
    }

    // MARK: Writing

    private func begin(_ line: Data) {
        guard let peripheral else { return }
        let size = peripheral.maximumWriteValueLength(for: .withResponse)
        outgoing = DeviceLink.chunks(line, size: size)
        writeNext()
    }

    private func writeNext() {
        guard let peripheral, let statusCharacteristic, let piece = outgoing.first else { return }
        peripheral.writeValue(piece, for: statusCharacteristic, type: .withResponse)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral === self.peripheral, !outgoing.isEmpty else { return }
        if error != nil {
            // Half a line is useless to the display. A lone newline makes it
            // drop what it has, and the next status starts clean.
            outgoing = []
            waiting = waiting ?? Data([0x0A])
        } else {
            outgoing.removeFirst()
        }
        if outgoing.isEmpty, let next = waiting {
            waiting = nil
            begin(next)
        } else {
            writeNext()
        }
    }
}

// MARK: - Model

extension AppModel {
    /// Wires the bridge once at launch. Nothing touches Bluetooth unless the
    /// display is switched on in Settings.
    func startDeviceLink() {
        deviceBridge.onState = { [weak self] state in
            guard let self else { return }
            self.deviceConnection = state
            if state.isConnected {
                self.deviceLastStatus = nil
                self.syncDevice(force: true)
            }
        }
        deviceBridge.onCommand = { [weak self] command in
            self?.performDevice(command)
        }
        deviceBridge.onPaired = { [weak self] identifier, name in
            self?.updateSettings {
                $0.device.peripheralID = identifier
                $0.device.peripheralName = name
            }
        }
        applyDeviceSettings()
    }

    /// Called at launch and whenever the switch changes.
    func applyDeviceSettings() {
        let device = settings.device
        deviceBridge.setEnabled(device.enabled, knownID: device.peripheralID)
        if device.enabled {
            guard deviceObserver == nil else { return }
            // Any published change may alter what the display shows. The
            // status is rebuilt once per turn of the run loop and only sent
            // when it differs from the last one.
            deviceObserver = objectWillChange.sink { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleDeviceSync() }
            }
        } else {
            deviceObserver = nil
            deviceLastStatus = nil
        }
    }

    func setDeviceEnabled(_ on: Bool) {
        updateSettings { $0.device.enabled = on }
        applyDeviceSettings()
    }

    /// Forgets the remembered display, so the next one found is taken.
    func forgetDevice() {
        updateSettings {
            $0.device.peripheralID = nil
            $0.device.peripheralName = nil
        }
        deviceLastStatus = nil
        deviceBridge.forget()
    }

    private func scheduleDeviceSync() {
        guard !deviceSyncScheduled else { return }
        deviceSyncScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.deviceSyncScheduled = false
            self.syncDevice()
        }
    }

    func syncDevice(force: Bool = false) {
        guard settings.device.enabled, deviceBridge.isConnected else { return }
        let status = deviceStatus
        let moment = Date()
        guard force || status != deviceLastStatus
                || moment.timeIntervalSince(deviceLastSentAt) >= DeviceLink.heartbeatSeconds else { return }
        deviceLastStatus = status
        deviceLastSentAt = moment
        deviceBridge.send(status.encoded(now: moment,
                                         utcOffsetSeconds: TimeZone.current.secondsFromGMT(for: moment)))
    }

    /// The status card, reduced to what a 1.75-inch screen can show.
    var deviceStatus: DeviceStatus {
        let decision = self.decision
        let moment = Date()
        let snoozed = decision.snoozedUntil.map { $0 > moment } ?? false
        let mode = DeviceStatus.Mode.pick(
            isOff: today?.isOff == true || decision.phase == .dayOff,
            hasPendingConfirmation: pendingConfirmation != nil,
            hasSession: session != nil,
            dayNotStarted: decision.phase == .notStarted || decision.phase == .beforeHours,
            dayEnded: decision.phase == .ended || decision.phase == .afterHours,
            isDue: decision.isDue,
            focusActive: isFocusActive,
            pausedByMedia: decision.isPausedByMedia,
            snoozed: snoozed)

        let breakName = decision.exercise?.displayTitle ?? headsUp?.exerciseTitle ?? "Break"
        var status = DeviceStatus(mode: mode, title: "", overdue: decision.isDue && decision.step == .overlay,
                                  snoozesLeft: decision.snoozesLeft,
                                  breaksDone: todayMetrics.breaksTaken,
                                  breaksGoal: decision.dayTargets.breaks)
        switch mode {
        case .off:
            status.title = "Day off"
        case .confirm:
            status.title = pendingConfirmation?.title ?? "Break"
            status.detail = pendingConfirmation?.amountText.map { "\($0). Log it?" }
                ?? "\(pendingConfirmation?.minutes ?? 0) min. Count it?"
        case .session:
            status.title = session?.exercise.displayTitle ?? "Break"
        case .notStarted:
            status.title = "Day not started"
        case .ended:
            status.title = "Day closed"
        case .due:
            // The top card only: its name, its session and the first of
            // its two facts. Lunch keeps its own line.
            if decision.kind != .lunch, let best = decision.menu?.best, best.id == decision.exercise?.id {
                status.title = best.activity.name
                let fact = best.why.components(separatedBy: " · ").first ?? best.why
                status.detail = "\(best.activity.dose.replacingOccurrences(of: "×", with: "x")). \(fact)."
            } else {
                status.title = breakName
                status.detail = decision.why
            }
        case .focus:
            status.title = "Focus"
        case .waiting:
            status.title = "Waiting"
            status.detail = decision.why
        case .snoozed:
            status.title = "Snoozed"
        case .idle:
            status.title = decision.dueAt == nil ? "No break planned" : breakName
        }

        let dayRunning = mode != .off && mode != .notStarted && mode != .ended
        if dayRunning, let due = decision.dueAt {
            status.nextBreak = .init(at: due, name: breakName,
                                     isBreathing: decision.exercise?.kind == .boxBreathing)
        }
        if mode != .off, let plan = todayPlan,
           let meeting = plan.currentMeeting(at: moment) ?? plan.nextMeeting(after: moment) {
            status.meeting = .init(start: meeting.start, end: meeting.end,
                                   title: settings.device.showMeetingTitles ? meeting.title : "Meeting")
        }
        if let active = session {
            let total = Int(active.endsAt.timeIntervalSince(active.startedAt).rounded())
            var breath: [Int]?
            if active.exercise.guidance == .breathingSquare {
                let pattern = active.exercise.breath ?? .box
                breath = [pattern.inhale, pattern.hold, pattern.exhale, pattern.holdAfterExhale]
            }
            status.session = .init(name: active.exercise.displayTitle, totalSeconds: total,
                                   endsAt: active.isPaused ? nil : active.effectiveEnd,
                                   pausedRemaining: active.isPaused ? active.secondsRemaining(at: moment) : nil,
                                   breath: breath)
        }
        if isFocusActive { status.focusUntil = decision.focusUntil }
        return status
    }

    /// A tap on the display. Each case calls what the matching button on the
    /// Mac calls, so the same guards and messages apply.
    func performDevice(_ command: DeviceCommand) {
        switch command {
        case .hello:
            break
        case .startBreak:
            perform(DaylineCommand.startBreak(kind: nil, minutes: nil))
        case .snooze:
            snoozeUpcomingBreak()
        case .skip:
            // "Not now" on the display. Lunch is skipped as before.
            if decision.kind == .lunch { skipBreak(reason: .busy) } else { notNow() }
        case .pause:
            pauseSession()
        case .resume:
            resumeSession()
        case .done:
            endSession()
        case .extend:
            extendSession()
        case .confirm:
            if pendingConfirmation != nil { confirmPending(done: true) }
        case .discard:
            if pendingConfirmation != nil { confirmPending(done: false) }
        case .breathe:
            perform(DaylineCommand.startBreak(kind: .boxBreathing, minutes: nil))
        case .focus(let minutes):
            setFocus(minutes: minutes)
        case .endFocus:
            clearFocus()
        case .startDay:
            perform(DaylineCommand.startDay)
        }
        // Answer every tap at once, even one that changed nothing, so the
        // display never sits on a screen the Mac has moved on from.
        syncDevice(force: true)
    }
}
