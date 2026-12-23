import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var appearanceObservation: NSKeyValueObservation?
    private var lastIconState: (isOn: Bool, isOnAC: Bool, appearance: NSAppearance.Name)?
    private var installScriptPath: String {
        Bundle.main.path(forResource: "install_sudoers", ofType: "sh")
            ?? "/Applications/LidKeep.app/Contents/Resources/install_sudoers.sh"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NotificationManager.shared.setup()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = nil
            button.removeAllToolTips()
            appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async {
                    self?.updateStatusIcon()
                }
            }
        }

        PowerManager.shared.onStateChanged = { [weak self] in
            self?.updateStatusIcon()
        }
        PowerManager.shared.startMonitoring()
        updateStatusIcon()
    }

    func applicationWillTerminate(_ notification: Notification) {
        let pm = PowerManager.shared
        if Preferences.shared.restoreOnQuit && pm.isSleepDisabled {
            pm.setSleepDisabledSync(false)
        }
        pm.stopMonitoring()
    }

    // MARK: - Status Item UI

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        let pm = PowerManager.shared
        let appearance = button.effectiveAppearance
        let currentState = (isOn: pm.isSleepDisabled, isOnAC: pm.isOnAC, appearance: appearance.name)
        if let last = lastIconState,
           last.isOn == currentState.isOn,
           last.isOnAC == currentState.isOnAC,
           last.appearance == currentState.appearance {
            return
        }
        lastIconState = currentState
        button.image = StatusIconRenderer.makeIcon(
            isOn: pm.isSleepDisabled,
            isOnAC: pm.isOnAC,
            appearance: appearance
        )
    }

    // MARK: - Click Handling

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggleSleepDisabled()
            return
        }

        if event.type == .rightMouseUp || event.modifierFlags.contains(.option) {
            showContextMenu()
        } else {
            toggleSleepDisabled()
        }
    }

    private func showContextMenu() {
        PowerManager.shared.refreshState(evaluateGuardrails: false)
        let menu = buildMenu()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        // Clear menu immediately so subsequent left-clicks trigger direct toggle again
        statusItem.menu = nil
    }

    // MARK: - Menu Construction

    private func buildMenu() -> NSMenu {
        let pm = PowerManager.shared
        let prefs = Preferences.shared
        let menu = NSMenu()
        menu.autoenablesItems = false

        // Header: Status
        let statusTitle: String
        if pm.isSleepDisabled {
            if let since = pm.enabledSince {
                let mins = max(0, Int(Date().timeIntervalSince(since) / 60))
                statusTitle = mins >= 60
                    ? "合盖防休眠：已开启（\(mins / 60) 小时 \(mins % 60) 分钟）"
                    : "合盖防休眠：已开启（已持续 \(mins) 分钟）"
            } else {
                statusTitle = "合盖防休眠：已开启"
            }
        } else {
            statusTitle = "合盖防休眠：已关闭"
        }
        let statusHeader = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusHeader.isEnabled = false
        menu.addItem(statusHeader)

        // Header: Power
        let powerSource = pm.isOnAC ? "已插电" : "电池"
        let batteryText = pm.batteryLevel.map { " · \($0)%" } ?? ""
        let lidText = pm.isLidClosed ? " · 已合盖" : ""
        let powerHeader = NSMenuItem(title: "电源：\(powerSource)\(batteryText)\(lidText)", action: nil, keyEquivalent: "")
        powerHeader.isEnabled = false
        menu.addItem(powerHeader)

        menu.addItem(.separator())

        // Primary Actions
        let toggleItem = NSMenuItem(
            title: pm.isSleepDisabled ? "关闭合盖防休眠" : "开启合盖防休眠",
            action: #selector(toggleSleepDisabled),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        let lockItem = NSMenuItem(
            title: "锁屏并息屏（适配外接 HDMI）",
            action: #selector(lockAndSleepDisplayAction),
            keyEquivalent: ""
        )
        lockItem.target = self
        menu.addItem(lockItem)

        menu.addItem(.separator())

        // Safety Guardrails
        let plugInItem = NSMenuItem(
            title: "接入电源时自动开启",
            action: #selector(toggleAutoEnableOnPlugIn),
            keyEquivalent: ""
        )
        plugInItem.target = self
        plugInItem.state = prefs.autoEnableOnPlugIn ? .on : .off
        menu.addItem(plugInItem)

        let unplugItem = NSMenuItem(
            title: "拔掉电源时自动关闭",
            action: #selector(toggleAutoDisableOnUnplug),
            keyEquivalent: ""
        )
        unplugItem.target = self
        unplugItem.state = prefs.autoDisableOnUnplug ? .on : .off
        menu.addItem(unplugItem)

        let lidSleepDisplayItem = NSMenuItem(
            title: "合盖时自动立即灭屏",
            action: #selector(toggleAutoSleepDisplayOnLidClose),
            keyEquivalent: ""
        )
        lidSleepDisplayItem.target = self
        lidSleepDisplayItem.state = prefs.autoSleepDisplayOnLidClose ? .on : .off
        menu.addItem(lidSleepDisplayItem)

        let lowBattItem = NSMenuItem(
            title: "电量低于 \(prefs.lowBatteryThreshold)% 自动保护",
            action: #selector(toggleAutoDisableOnLowBattery),
            keyEquivalent: ""
        )
        lowBattItem.target = self
        lowBattItem.state = prefs.autoDisableOnLowBattery ? .on : .off
        menu.addItem(lowBattItem)

        let restoreItem = NSMenuItem(
            title: "退出时恢复正常休眠",
            action: #selector(toggleRestoreOnQuit),
            keyEquivalent: ""
        )
        restoreItem.target = self
        restoreItem.state = prefs.restoreOnQuit ? .on : .off
        menu.addItem(restoreItem)

        menu.addItem(.separator())

        // Launch at Login
        let launchItem = NSMenuItem(
            title: "开机自动启动",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchItem.target = self
        launchItem.state = LaunchAtLoginManager.shared.isEnabled ? .on : .off
        menu.addItem(launchItem)

        if !pm.isSudoersRuleInstalled() {
            let setupItem = NSMenuItem(
                title: "配置免密权限规则…",
                action: #selector(showSudoersSetupAlert),
                keyEquivalent: ""
            )
            setupItem.target = self
            menu.addItem(setupItem)
        }

        let quitItem = NSMenuItem(
            title: "退出 LidKeep",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    // MARK: - Actions

    @objc private func toggleSleepDisabled() {
        let targetState = !PowerManager.shared.isSleepDisabled
        PowerManager.shared.setSleepDisabled(targetState) { [weak self] success, error in
            guard let self = self, !success else { return }
            self.handleCommandError(error)
        }
    }

    @objc private func lockAndSleepDisplayAction() {
        PowerManager.shared.lockAndSleepDisplay { [weak self] success, error in
            guard let self = self, !success else { return }
            self.handleCommandError(error)
        }
    }

    @objc private func toggleAutoEnableOnPlugIn() {
        Preferences.shared.autoEnableOnPlugIn.toggle()
    }

    @objc private func toggleAutoDisableOnUnplug() {
        Preferences.shared.autoDisableOnUnplug.toggle()
    }

    @objc private func toggleAutoSleepDisplayOnLidClose() {
        Preferences.shared.autoSleepDisplayOnLidClose.toggle()
    }

    @objc private func toggleAutoDisableOnLowBattery() {
        Preferences.shared.autoDisableOnLowBattery.toggle()
    }

    @objc private func toggleRestoreOnQuit() {
        Preferences.shared.restoreOnQuit.toggle()
    }

    @objc private func toggleLaunchAtLogin() {
        let next = !LaunchAtLoginManager.shared.isEnabled
        if !LaunchAtLoginManager.shared.setEnabled(next) {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "无法更新开机自启设置"
            alert.informativeText = "请检查 ~/Library/LaunchAgents 目录权限。"
            alert.runModal()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Error Handling & Setup Prompt

    private func handleCommandError(_ error: String?) {
        let err = error ?? "未知错误"
        if err.hasPrefix("LOW_BATTERY:") {
            let level = err.replacingOccurrences(of: "LOW_BATTERY:", with: "")
            NotificationManager.shared.send(
                title: "电量过低，未开启防休眠",
                body: "当前电池电量为 \(level)%，低于保护阈值 \(Preferences.shared.lowBatteryThreshold)%。请插电或关闭低电量保护后重试。"
            )
            return
        }

        if err.lowercased().contains("password") || !PowerManager.shared.isSudoersRuleInstalled() {
            showSudoersSetupAlert()
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "切换合盖防休眠失败"
        alert.informativeText = err
        alert.alertStyle = .warning
        alert.runModal()
    }

    @objc private func showSudoersSetupAlert() {
        let command = "bash \"\(installScriptPath)\""
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "需要配置免密权限规则"
        alert.informativeText = "LidKeep 需要安装一条精确白名单规则到 /etc/sudoers.d/lidkeep（仅放行 pmset -a disablesleep 0/1）。\n\n请在终端执行以下命令完成一次性授权：\n\n\(command)"
        alert.addButton(withTitle: "复制命令")
        alert.addButton(withTitle: "取消")

        if alert.runModal() == .alertFirstButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
        }
    }
}
