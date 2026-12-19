import AppKit
import Foundation
import IOKit
import IOKit.ps

final class PowerManager {
    static let shared = PowerManager()

    private static let sudoPath = "/usr/bin/sudo"
    private static let pmsetPath = "/usr/bin/pmset"
    static let sudoersPath = "/etc/sudoers.d/lidkeep"

    private(set) var isSleepDisabled: Bool = false
    private(set) var isOnAC: Bool = true
    private(set) var batteryLevel: Int?
    private(set) var isLidClosed: Bool = false
    private(set) var enabledSince: Date?

    var onStateChanged: (() -> Void)?

    private var wasOnAC: Bool?
    private var wasLidClosed: Bool?
    private var powerSourceRunLoopSource: CFRunLoopSource?
    private var rootDomainNotifyPort: IONotificationPortRef?
    private var rootDomainNotifier: io_object_t = IO_OBJECT_NULL
    private var pollTimer: Timer?
    private var lidCloseWatchTimer: Timer?
    private var lidCloseWatchDeadline: Date?
    private var wakeObserver: NSObjectProtocol?
    private var isToggling: Bool = false
    private var isAutoTransitioning: Bool = false
    private let commandQueue = DispatchQueue(label: "com.lidkeep.app.command", qos: .userInitiated)

    private init() {
        refreshState(evaluateGuardrails: false)
    }

    func startMonitoring() {
        registerPowerSourceNotifications()
        registerRootDomainNotifications()
        startPollingTimer()
        registerWakeNotification()
        refreshState(evaluateGuardrails: false)
    }

    func stopMonitoring() {
        if let source = powerSourceRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            powerSourceRunLoopSource = nil
        }
        if rootDomainNotifier != IO_OBJECT_NULL {
            IOObjectRelease(rootDomainNotifier)
            rootDomainNotifier = IO_OBJECT_NULL
        }
        if let notifyPort = rootDomainNotifyPort {
            if let source = IONotificationPortGetRunLoopSource(notifyPort)?.takeUnretainedValue() {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
            IONotificationPortDestroy(notifyPort)
            rootDomainNotifyPort = nil
        }
        pollTimer?.invalidate()
        pollTimer = nil
        cancelLidCloseWatcher()
        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            wakeObserver = nil
        }
    }

    func isSudoersRuleInstalled() -> Bool {
        FileManager.default.fileExists(atPath: Self.sudoersPath)
    }

    // MARK: - Monitoring Setup

    private func registerPowerSourceNotifications() {
        guard powerSourceRunLoopSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let unmanagedSource = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx = ctx else { return }
            let manager = Unmanaged<PowerManager>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async {
                manager.refreshState(evaluateGuardrails: true)
            }
        }, context) {
            let source = unmanagedSource.takeRetainedValue()
            powerSourceRunLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    private func registerRootDomainNotifications() {
        guard rootDomainNotifyPort == nil else { return }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != IO_OBJECT_NULL else { return }
        defer { IOObjectRelease(service) }

        guard let notifyPort = IONotificationPortCreate(kIOMainPortDefault) else { return }
        if let runLoopSource = IONotificationPortGetRunLoopSource(notifyPort)?.takeUnretainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }

        let context = Unmanaged.passUnretained(self).toOpaque()
        var notifier: io_object_t = IO_OBJECT_NULL
        let kr = IOServiceAddInterestNotification(
            notifyPort,
            service,
            kIOGeneralInterest,
            { ctx, _, _, _ in
                guard let ctx = ctx else { return }
                let manager = Unmanaged<PowerManager>.fromOpaque(ctx).takeUnretainedValue()
                DispatchQueue.main.async {
                    manager.refreshState(evaluateGuardrails: true)
                }
            },
            context,
            &notifier
        )

        if kr == KERN_SUCCESS {
            rootDomainNotifyPort = notifyPort
            rootDomainNotifier = notifier
        } else {
            if let runLoopSource = IONotificationPortGetRunLoopSource(notifyPort)?.takeUnretainedValue() {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            }
            IONotificationPortDestroy(notifyPort)
        }
    }

    private func startPollingTimer() {
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.refreshState(evaluateGuardrails: true)
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func registerWakeNotification() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshState(evaluateGuardrails: true)
        }
    }

    // MARK: - IOKit Readers

    func readRootDomainBool(key: String) -> Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        guard let cfValue = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }

        if CFGetTypeID(cfValue) == CFBooleanGetTypeID() {
            return CFBooleanGetValue((cfValue as! CFBoolean))
        }
        if let number = cfValue as? NSNumber {
            return number.boolValue
        }
        return nil
    }

    private func readPowerInfo() -> (onAC: Bool, batteryPercent: Int?) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return (true, nil)
        }

        var onAC = true
        if let type = IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String? {
            onAC = (type == kIOPSACPowerValue)
        }

        var batteryPercent: Int?
        if let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else {
                    continue
                }
                let psType = desc[kIOPSTypeKey] as? String
                if psType == kIOPSInternalBatteryType {
                    if let current = desc[kIOPSCurrentCapacityKey] as? Int,
                       let max = desc[kIOPSMaxCapacityKey] as? Int,
                       max > 0 {
                        batteryPercent = Int((Double(current) / Double(max) * 100.0).rounded())
                    }
                    break
                }
            }
        }

        return (onAC, batteryPercent)
    }

    // MARK: - State Refresh & Guardrails

    func refreshState(evaluateGuardrails: Bool = true) {
        let prevSleepDisabled = isSleepDisabled
        let prevOnAC = isOnAC
        let prevBattery = batteryLevel
        let prevLidClosed = isLidClosed

        let newSleepDisabled = readRootDomainBool(key: "SleepDisabled") ?? false
        let newLidClosed = readRootDomainBool(key: "AppleClamshellState") ?? false
        let power = readPowerInfo()

        let previousTrackedAC = wasOnAC
        let previousTrackedLidClosed = wasLidClosed
        isSleepDisabled = newSleepDisabled
        isLidClosed = newLidClosed
        isOnAC = power.onAC
        batteryLevel = power.batteryPercent
        wasOnAC = power.onAC
        wasLidClosed = newLidClosed

        if isSleepDisabled && enabledSince == nil {
            enabledSince = Date()
        } else if !isSleepDisabled {
            enabledSince = nil
        }

        let changed = (prevSleepDisabled != isSleepDisabled)
            || (prevOnAC != isOnAC)
            || (prevBattery != batteryLevel)
            || (prevLidClosed != isLidClosed)

        if changed {
            onStateChanged?()
        }

        // Immediately turn off the display when the lid transitions from open to closed
        if evaluateGuardrails,
           Preferences.shared.autoSleepDisplayOnLidClose,
           previousTrackedLidClosed == false,
           isLidClosed,
           isSleepDisabled,
           lidCloseWatchTimer == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self = self,
                      self.isLidClosed,
                      self.isSleepDisabled,
                      Preferences.shared.autoSleepDisplayOnLidClose else { return }
                self.sleepDisplayNow()
            }
        }

        guard evaluateGuardrails, !isAutoTransitioning, !isToggling else {
            return
        }

        // Case A: Auto-enable on Battery -> AC transition (recovers cleanly after multi-port charger PD renegotiation)
        if Preferences.shared.autoEnableOnPlugIn,
           previousTrackedAC == false,
           isOnAC,
           !isSleepDisabled {
            isAutoTransitioning = true
            setSleepDisabled(true) { [weak self] success, _ in
                self?.isAutoTransitioning = false
                if success {
                    NotificationManager.shared.send(
                        title: "已自动开启合盖防休眠",
                        body: "检测到已接入电源，已自动开启合盖灭屏不断网。"
                    )
                }
            }
            return
        }

        guard isSleepDisabled else {
            return
        }

        // Case B: Auto-disable on AC -> Battery transition only (does not block manual battery-mode enable)
        if Preferences.shared.autoDisableOnUnplug,
           previousTrackedAC == true,
           !isOnAC {
            isAutoTransitioning = true
            setSleepDisabled(false) { [weak self] success, _ in
                guard let self = self else { return }
                let recheckAC = self.readPowerInfo().onAC
                self.isOnAC = recheckAC
                self.wasOnAC = recheckAC

                // PD handshake race guard: if AC came right back during pmset call, immediately re-enable
                if recheckAC, Preferences.shared.autoEnableOnPlugIn, !self.isSleepDisabled {
                    self.setSleepDisabled(true) { [weak self] reenableSuccess, _ in
                        self?.isAutoTransitioning = false
                        if reenableSuccess {
                            NotificationManager.shared.send(
                                title: "已自动开启合盖防休眠",
                                body: "检测到电源重新接入，已恢复合盖灭屏不断网。"
                            )
                        }
                    }
                    return
                }

                self.isAutoTransitioning = false
                if success {
                    NotificationManager.shared.send(
                        title: "已自动恢复合盖休眠",
                        body: "检测到已拔掉电源，已自动关闭合盖防休眠以防装包发热耗电。"
                    )
                }
            }
            return
        }

        // Case C: Low-battery guardrail
        let threshold = Preferences.shared.lowBatteryThreshold
        if Preferences.shared.autoDisableOnLowBattery,
           !isOnAC,
           let level = batteryLevel,
           level <= threshold {
            isAutoTransitioning = true
            setSleepDisabled(false) { [weak self] success, _ in
                self?.isAutoTransitioning = false
                if success {
                    NotificationManager.shared.send(
                        title: "低电量自动保护",
                        body: "电池电量已降至 \(level)%，已自动恢复正常休眠。"
                    )
                }
            }
        }
    }

    // MARK: - Privileged Toggle Commands

    func setSleepDisabled(_ enable: Bool, completion: ((Bool, String?) -> Void)? = nil) {
        if enable,
           Preferences.shared.autoDisableOnLowBattery,
           !isOnAC,
           let level = batteryLevel,
           level <= Preferences.shared.lowBatteryThreshold {
            completion?(false, "LOW_BATTERY:\(level)")
            return
        }

        isToggling = true
        let flag = enable ? "1" : "0"

        commandQueue.async { [weak self] in
            let result = Self.runProcess(
                executablePath: Self.sudoPath,
                arguments: ["-n", Self.pmsetPath, "-a", "disablesleep", flag]
            )

            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isToggling = false

                if result.status == 0 {
                    if enable {
                        self.enabledSince = Date()
                    } else {
                        self.enabledSince = nil
                    }
                    self.refreshState(evaluateGuardrails: false)
                    self.onStateChanged?()
                    completion?(true, nil)
                } else {
                    self.refreshState(evaluateGuardrails: false)
                    let message = result.stderr.isEmpty ? result.stdout : result.stderr
                    completion?(false, message.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
        }
    }

    func setSleepDisabledSync(_ enable: Bool) {
        let flag = enable ? "1" : "0"
        _ = Self.runProcess(
            executablePath: Self.sudoPath,
            arguments: ["-n", Self.pmsetPath, "-a", "disablesleep", flag]
        )
    }

    // MARK: - Lock & Display Sleep (Office HDMI Friendly)

    func lockAndSleepDisplay(completion: @escaping (Bool, String?) -> Void) {
        let proceed: () -> Void = { [weak self] in
            guard let self = self else { return }
            let lidWasOpen = !(self.readRootDomainBool(key: "AppleClamshellState") ?? false)

            Self.lockScreenImmediate()

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self.sleepDisplayNow()
            }

            if lidWasOpen {
                self.startLidCloseWatcher()
            }

            completion(true, nil)
        }

        if isSleepDisabled {
            proceed()
        } else {
            setSleepDisabled(true) { success, error in
                if success {
                    proceed()
                } else {
                    completion(false, error)
                }
            }
        }
    }

    private func sleepDisplayNow() {
        commandQueue.async {
            _ = Self.runProcess(executablePath: Self.pmsetPath, arguments: ["displaysleepnow"])
        }
    }

    private func startLidCloseWatcher() {
        cancelLidCloseWatcher()
        lidCloseWatchDeadline = Date().addingTimeInterval(20.0)

        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if let deadline = self.lidCloseWatchDeadline, Date() > deadline {
                self.cancelLidCloseWatcher()
                return
            }
            if self.readRootDomainBool(key: "AppleClamshellState") == true {
                self.cancelLidCloseWatcher()
                // Wait briefly for macOS to finish migrating desktop to external HDMI display, then sleep it again
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    self.sleepDisplayNow()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        lidCloseWatchTimer = timer
    }

    private func cancelLidCloseWatcher() {
        lidCloseWatchTimer?.invalidate()
        lidCloseWatchTimer = nil
        lidCloseWatchDeadline = nil
    }

    private static func lockScreenImmediate() {
        typealias LockFunc = @convention(c) () -> Void
        guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let sym = dlsym(handle, "SACLockScreenImmediate") else {
            return
        }
        let lockFn = unsafeBitCast(sym, to: LockFunc.self)
        lockFn()
    }

    private static func runProcess(executablePath: String, arguments: [String]) -> (status: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        let outStr = String(data: outData, encoding: .utf8) ?? ""
        let errStr = String(data: errData, encoding: .utf8) ?? ""
        return (process.terminationStatus, outStr, errStr)
    }
}
