import AppKit
import CoreWLAN
import IOBluetooth
import CoreBluetooth
import IOKit.pwr_mgt
import LedgerCore

private func readOutput(_ path: String, _ arguments: [String]) -> Data? {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return process.terminationStatus == 0 ? data : nil
}

struct EnvironmentRecord: Codable {
    let date: Date
    let apps: [String]
    let usb: [String]?
    let bluetooth: [String]?
    let checked: Date?

    static func applications() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0 != .current &&
            $0.bundleIdentifier != "com.apple.finder" && $0.localizedName != nil
        }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    static func connectedUSB() -> [String]? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var names = [String]()
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            if let name = IORegistryEntryCreateCFProperty(device, "USB Product Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
                names.append(name)
            }
        }
        return names.sorted()
    }

    static func connectedBluetooth() -> [String]? {
        guard let data = readOutput("/usr/sbin/system_profiler", ["-json","SPBluetoothDataType","-detailLevel","mini"]),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: [[String: Any]]],
              let controller = json["SPBluetoothDataType"]?.first,
              controller["controller_properties"] != nil else { return nil }
        let devices = controller["device_connected"] as? [[String: Any]] ?? []
        return devices.flatMap { $0.keys }.sorted()
    }
}

final class EnvironmentLog: ObservableObject {
    private let prefs = UserDefaults.standard
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey:"capture.enabled")
    @Published private(set) var records = [EnvironmentRecord]()
    @Published private(set) var refreshing = false
    @Published private(set) var bluetooth: [String]?
    @Published private(set) var checked: Date?
    private var captured = false

    init() {
        if let data = prefs.data(forKey:"capture.records"),
           let list = try? JSONDecoder().decode([EnvironmentRecord].self, from:data) { records = list }
    }

    func configure(_ on: Bool) {
        enabled = on
        prefs.set(on, forKey:"capture.enabled")
        if on { refresh() }
    }

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        DispatchQueue.global(qos:.utility).async {
            let devices = EnvironmentRecord.connectedBluetooth()
            DispatchQueue.main.async {
                self.bluetooth = devices
                self.checked = Date()
                self.refreshing = false
            }
        }
    }

    func opened() {
        captured = false
        if enabled && (checked.map { Date().timeIntervalSince($0) > 60 } ?? true) { refresh() }
    }

    func capture() {
        guard enabled, !captured else { return }
        captured = true
        let now = Date()
        let paired = CBManager.authorization == .allowedAlways ? IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] : nil
        let live = paired?.filter { $0.isConnected() }.compactMap { $0.name }.sorted()
        let fresh = checked.map { now.timeIntervalSince($0) < 900 } ?? false
        let record = EnvironmentRecord(date:now, apps:EnvironmentRecord.applications().compactMap(\.localizedName),
            usb:EnvironmentRecord.connectedUSB(), bluetooth:live ?? (fresh ? bluetooth : nil), checked:live != nil ? now : fresh ? checked : nil)
        save([record] + records.prefix(29))
    }

    func matching(_ id: Date) -> EnvironmentRecord? {
        records.min { abs($0.date.timeIntervalSince(id)) < abs($1.date.timeIntervalSince(id)) }
            .flatMap { abs($0.date.timeIntervalSince(id)) <= 60 ? $0 : nil }
    }

    func remove(_ id: Date? = nil) {
        if let id {
            if let record = matching(id) { save(records.filter { $0.date != record.date }) }
        } else { save([]) }
    }

    private func save(_ list: [EnvironmentRecord]) {
        records = list
        if let data = try? JSONEncoder().encode(list) { prefs.set(data, forKey:"capture.records") }
    }
}

final class WifiRule: ObservableObject {
    private let prefs = UserDefaults.standard
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey:"wifi.enabled")
    @Published private(set) var pending = UserDefaults.standard.string(forKey:"wifi.restore")
    @Published private(set) var log = UserDefaults.standard.stringArray(forKey:"wifi.log") ?? []

    private func note(_ message: String) {
        log = [stamp(Date(),"M/d HH:mm:ss") + "   " + message] + log.prefix(11)
        prefs.set(log, forKey:"wifi.log")
    }

    func configure(_ on: Bool) {
        prefs.set(on, forKey:"wifi.enabled")
        applyScene(on)
    }
    func applyScene(_ on:Bool) {
        enabled = on
        if !on { restore() }
        note(on ? "已开启，等待电池供电时合盖睡眠" : "已停用")
    }

    func sleep() {
        guard enabled, pending == nil else { return }
        guard let device = CWWiFiClient.shared().interface(), let name = device.interfaceName else {
            RuleHistory.shared.record(.wifi,.unknown)
            note("未找到 Wi-Fi 接口，已跳过"); return
        }
        guard WifiPolicy.shouldDisconnect(enabled:enabled, battery:Hardware.battery, closed:Hardware.closed,
                                         on:device.powerOn(), pending:pending != nil) else {
            RuleHistory.shared.record(.wifi,.skipped)
            note("Wi-Fi 已关闭或不满足合盖条件，未操作"); return
        }
        do {
            try device.setPower(false)
            pending = name
            prefs.set(name, forKey:"wifi.restore")
            let on=device.powerOn()
            RuleHistory.shared.record(.wifi,on ? .closeFailed:.closed)
            note(on ? "已请求关闭，状态尚未确认" : "已确认 Wi-Fi 关闭")
        } catch { RuleHistory.shared.record(.wifi,.closeFailed);note("关闭失败 · " + error.localizedDescription) }
    }

    func restore() {
        guard let pending, Hardware.closed == false else { return }
        guard let device = CWWiFiClient.shared().interface(withName:pending),
              WifiPolicy.shouldRestore(closed:Hardware.closed, pending:pending, interface:device.interfaceName)
        else { RuleHistory.shared.record(.wifi,.restoreFailed);note("找不到原接口，请检查 Wi-Fi"); return }
        do {
            let wasOn=device.powerOn()
            if !wasOn { try device.setPower(true) }
            guard device.powerOn() else { RuleHistory.shared.record(.wifi,.restoreFailed);note("暂未确认恢复，请重试"); return }
            RuleHistory.shared.record(.wifi,wasOn ? .alreadyOn:.restored)
            self.pending = nil
            prefs.removeObject(forKey:"wifi.restore")
            note("开盖后已确认 Wi-Fi 开启")
        } catch { RuleHistory.shared.record(.wifi,.restoreFailed);note("恢复失败 · " + error.localizedDescription) }
    }
}

final class BuildRule: ObservableObject {
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey:"build.enabled")
    @Published private(set) var status = "未开启"
    private var external = false, sleeping = false
    private var token: IOPMAssertionID?
    private var timer: Timer?
    private var generation = 0
    private var busy = false

    func configure(_ on: Bool) {
        UserDefaults.standard.set(on, forKey:"build.enabled")
        applyScene(on)
    }
    func applyScene(_ on:Bool) {
        enabled = on
        evaluate()
    }
    func power(_ external: Bool?) { self.external = external == true; evaluate() }
    func sleep(_ value: Bool) { sleeping = value; evaluate() }

    private func evaluate() {
        guard enabled && external && !sleeping else {
            generation += 1
            timer?.invalidate()
            timer = nil
            release()
            status = !enabled ? "未开启" : sleeping ? "睡眠中" : "等待接入电源"
            return
        }
        guard timer == nil else { return }
        status = "正在检查构建任务"
        scan()
        timer = Timer.scheduledTimer(withTimeInterval:15, repeats:true) { [weak self] _ in self?.scan() }
        timer?.tolerance = 2
    }

    private func scan() {
        guard !busy else { return }
        busy = true
        let current = generation
        DispatchQueue.global(qos:.utility).async {
            let result = readOutput("/bin/ps", ["-axo","comm="]).map { BuildTools.detected(in:String(decoding:$0, as:UTF8.self)) }
            DispatchQueue.main.async {
                self.busy = false
                guard self.generation == current else { return }
                guard let result, !result.isEmpty, BatteryReading.current()?.external == true, Hardware.closed == false else {
                    self.release()
                    self.status = result == nil ? "未能读取进程，已暂停" : "等待构建任务"
                    return
                }
                if self.token == nil {
                    var id = IOPMAssertionID(0)
                    let code = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                        UInt32(kIOPMAssertionLevelOn),"NightLedger build rule" as CFString,&id)
                    guard code == kIOReturnSuccess else { self.status = "系统拒绝了唤醒请求"; return }
                    self.token = id
                }
                self.status = "保持唤醒中 · " + result.joined(separator:"、")
            }
        }
    }

    private func release() {
        if let token { _ = IOPMAssertionRelease(token); self.token = nil }
    }
}
