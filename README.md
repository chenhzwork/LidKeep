# LidKeep

**LidKeep** 是一个轻量级原生 Swift macOS 菜单栏小工具（无 Dock 图标），专为 **MacBook 合盖灭屏但不断网不休眠** 而设计。

## 解决什么痛点？

在 Apple Silicon（M 系列）MacBook 上，如果不接外接显示器直接合盖，Amphetamine 或 `caffeinate` 的常规防休眠断言拦不住底层的硬件合盖休眠——往往几十秒内就会彻底断网睡眠，导致 iPad 远程连电脑、挂后台服务、下载或跑长任务中断。

LidKeep 把底层全局开关 `pmset -a disablesleep 1/0` 做成了类似 Amphetamine 手感的顶栏小组件：点一下即可开启/关闭，自带防忘视觉提示与多项自动安全保护。

## 适用场景

- **合盖远程使用 Mac**：比如合上 MacBook，在 iPad / 手机上持续连接使用
- **后台不断网任务**：合盖挂下载、编译、同步、本地服务
- **公司外接 HDMI 锁屏离席**：一键开启防休眠 + 锁屏 + 熄灭含 HDMI 在内的所有屏幕，且合盖后不会重新点亮外接显示器

## 核心特性

- **左键秒切 / 右键菜单**：左键单击顶栏图标直接开关；右键（或 `Option + 左键`）打开状态与设置菜单
- **一眼防忘的图标状态**（自适应浅/深色菜单栏）：
  - **关闭**：柔和半透明笔记本轮廓
  - **开启（已插电）**：实心笔记本 + **绿色**状态点
  - **开启（电池供电）**：实心笔记本 + **琥珀橙色**提醒点
- **一键「锁屏并息屏（适配外接 HDMI）」**：自动开启防休眠 → 立即锁屏 → 熄灭所有显示器；若点击时盖子尚未合上，会在随后 20 秒内监听合盖动作并在合盖后再补发一次息屏，防止合盖瞬间把外接屏重新点亮
- **电源联动与自动安全保护**（默认全开，右键菜单随时切换）：
  - 接入电源时自动开启（仅在 **电池 → 插电** 切换瞬间触发，不干扰插电下手动关闭；适配多口充电头拔插其他设备时的 PD 重新握手恢复，并内置竞态保护）
  - 拔掉电源时自动关闭（仅在 **插电 → 电池** 切换瞬间触发，不拦截纯电池下手动开启）
  - 合盖时自动立即灭屏（通过 IOKit 实时监听合盖事件并立即执行 `pmset displaysleepnow`，无需等待系统灭屏超时）
  - 电量低于 20% 自动恢复休眠
  - 退出 App 时自动恢复正常休眠
  - 触发自动开关保护时发送 macOS 系统通知
- **实时双向同步**：每 3 秒直接通过 IOKit 读取 `IOPMrootDomain` 的 `SleepDisabled` 属性，并监听电源回调与唤醒事件；在终端执行 `pmset -a disablesleep 1/0`（或自定义别名）时顶栏图标会自动刷新
- **开机自启**：右键菜单一键勾选即可（写入 `~/Library/LaunchAgents/com.lidkeep.app.plist`）

## 安装方式

### 方式一：下载安装包（推荐）

1. 前往 GitHub Releases 下载最新 `LidKeep-*-macOS-arm64.dmg`（或 `.zip`）
2. 打开 `.dmg`，将 `LidKeep.app` 拖入 `/Applications`
3. 首次打开若 macOS 提示“无法验证开发者”（Ad-hoc 签名），可执行一次：
   ```bash
   xattr -dr com.apple.quarantine /Applications/LidKeep.app
   ```
4. 运行一次免密白名单脚本，之后点击开关即可秒切、无需输密码：
   ```bash
   bash "/Applications/LidKeep.app/Contents/Resources/install_sudoers.sh"
   ```

### 方式二：从源码编译

环境要求：macOS 13+，已安装 Xcode Command Line Tools。

```bash
git clone https://github.com/chenhzwork/LidKeep.git
cd LidKeep
bash Scripts/build_app.sh
bash Scripts/install_sudoers.sh
open /Applications/LidKeep.app
```

打包 Release（生成 `.dmg` 与 `.zip`）：

```bash
bash Scripts/package_release.sh
```

## 安全说明

`install_sudoers.sh` 会先通过 `visudo -cf` 校验语法，再将规则以 `0440 root:wheel` 写入 `/etc/sudoers.d/lidkeep`，**仅放行以下两条精确命令免密执行**：

- `/usr/bin/pmset -a disablesleep 0`
- `/usr/bin/pmset -a disablesleep 1`

> 提示：启用防休眠期间若拔电装包，请务必确认已关闭（或保持开启“拔掉电源时自动关闭”），避免发热耗电。

## 卸载

```bash
pkill -x LidKeep || true
sudo pmset -a disablesleep 0
rm -rf /Applications/LidKeep.app
rm -f ~/Library/LaunchAgents/com.lidkeep.app.plist
sudo rm -f /etc/sudoers.d/lidkeep
```

## License

[MIT](LICENSE)
