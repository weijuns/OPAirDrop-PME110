# OPAirDrop PME110

作者 / PME110 适配维护：**[weijuns](https://github.com/weijuns)**

为 OPPO PME110 / MT6993 整理的一体化 AirDrop 模块，连接系统互传与 Mac。
本项目基于 **TimelessU / Weverses 的 [OPAirDrop](https://github.com/Weverses/OPAirDrop)**，
保留上游 Git 历史、许可证及原作者声明。感谢原作者提供的桥接、收发界面和 WebUI。

## 一个互传模块

KernelSU 中统一显示 **OPAirDrop PME110**，模块 ID 为 `opairshare_pme110`。
它接管以下三个模块的互传相关功能：

| 旧模块 | 合并后的功能 |
| --- | --- |
| Unlock CN GMS (`com.fei_ke.unlockcngms`) | 国行 GMS feature 配置过滤 |
| vivo Mosey PME110 (`mosey_pme110`) | 校验本机 Mosey 系统应用层、权限与 VINTF，适配已安装的 27391 / 60715 |
| Mosey Stack PME110 (`mosey_stack_pme110`) | 原厂 MTK 服务、生命周期、设置及 WebUI |

同时随包管理 OShare / Mosey 的 LSPosed 桥接 APK、精确内核的 Wonder 绑定模块和发现保活脚本。
桥接仍会在 LSPosed 列表显示，这是框架的工作方式，不需要另行下载维护。
**Zygisk、LSPosed 和系统挂载工具仍是依赖，不属于这三个合并对象。**

## 当前验证范围

- PME110、MT6993、Android 17。
- **已支持 Mosey 版本**：`27391`、`60715`、`90343`（`v1.1.11+` 起内置版本校验与异常熔断，遇到未支持版本会自动停止守护进程并在 WebUI 首页报错）。
- 新内核会话已确认服务注册、双向发现与真实传输；1 MiB 与 128 MiB 文件双向校验通过，手机 → Mac 的 128 MiB 实测约 12.27 MB/s（Ch 149）。
- 60715 的本地 Binder 兼容由随包 `libmosey_local_service.so` 提供，27391 不加载该 shim。
- **重新开机后的完整自动安装与长期稳定性仍需在具备持久 root 的设备上验证**，不能把当前运行会话成功等同于冷启动验收。
- 测试版 WebUI 按相邻两次 mosey0 字节计数显示收发速率，含发现与协议流量。计数器重置或接口重建后重新采样，暂不记录文件传输历史。

### Mosey 与 Play 服务版本要求

| 组件 | 支持 / 要求版本 | 说明 |
| --- | --- | --- |
| **Mosey `27391`** | `1.0.927074190` | 对应旧内核 `6.12.69-android16-6-g242e1a07f878-ab15865446-4k` |
| **Mosey `60715`** | `1.0.980159239` | 对应新内核 `6.12.69-android16-6-gb1d12d482d76-ab16966461-4k`（兼容，早期完整包内置） |
| **Mosey `90343`** | `1.0.1019059359` | **当前完整包内置版本**（`v1.1.12+` 默认挂载锁定；`v1.1.11+` 起适配） |
| **Google Play 服务（GMS）** | 无硬编码版本限制（实测 `26.49.34` / `264934035`） | 模块不锁定特定 GMS 版本号，仅依赖国行 GMS feature 解锁（已随包内置过滤配置）；系统底包实测为 `26.45.31` / `264531035`。真正影响兼容性的是上方 `com.google.android.mosey` 的 `versionCode`。 |

> 完整包刷入时会自动将 Mosey 锁定为内置的 `90343`（若手机此前被 Play 商店自动升级到未支持版本，会先尝试执行 `pm uninstall-system-updates com.google.android.mosey` 回退再安装）。若运行期间 Play 商店再次升级到未支持版本，守护进程会自动停机并在 WebUI 显示错误，也可手动执行：
> ```sh
> pm uninstall-system-updates com.google.android.mosey
> ```

这是特定设备和已初始化 Mosey 环境的 **迁移版**，不是通用 MTK 模块或全新设备的一键安装器。
它不包含 root 提权工具；临时 root 在重启后会消失，安装器不会重启设备。

## 安装与升级

1. 确认已安装并启用 **Zygisk、LSPosed 与系统挂载元模块**（如 Hybrid Mount）。
2. 在 KernelSU 安装最新完整发布包 `OPAirDrop-PME110-v1.1.19.zip`（内置已验证的 Mosey `90343` 全套分包与 MTK 原厂运行时，Git 源码不含厂商二进制）。
3. 安装器会自动校验设备和内核、将 Mosey 锁定为 `90343`（若此前被 Play 商店自动升级到未支持版本，会先回退再安装），并准备权限白名单与 GMS 配置。
4. 三个旧模块与桥接 APK 会备份到 `/data/adb/opairshare_pme110/backups/`，路径记录在 `latest-backup`。
5. 完成后旧模块标记为停用并待移除，在下一次软重启/启动由 KernelSU 完成替换。
   当前会话的挂载、原厂服务和已加载驱动继续保留，不会被安装器中断。

首次安装会在刷入阶段直接预装随包的 OShare 桥接并写入 LSPosed 的 OShare、Mosey 两个作用域，只需重启/软重启一次即可加载生效；若安装阶段跳过或失败，开机后会自动重试。

**使用临时 root 时不要为这次安装立即重启。** 新模块的系统挂载和自动服务需要在后续具备
root 与模块加载条件的启动中生效。重新获取临时 root 属于你的 root 环境，不由本项目处理。
在新模块完成接管前，不能把安装成功等同于冷启动验证完成。

发布包不携带厂商 Mosey APK、daemon 或 FFI，安装时从自己的已有环境校验或导入。
缺少输入时停止安装并保留旧模块，不下载替代文件。

若要取消尚未生效的迁移，先在管理器移除新模块，并恢复三个旧模块的启用状态、取消待移除。
旧 Stack 的全局杀服务卸载脚本已改名为 `uninstall.sh.pre-unify`，原文件也完整保存在备份中。
不要在当前收发时执行这个旧卸载脚本；它会误杀新的原厂服务。需要恢复时以备份为准，
不要卸载活跃的 Wonder / WLAN 驱动。

## 设置与关于

从支持 KernelSU WebUI 的管理器打开模块，可查看服务、设置名称及接收位置、读取或导出日志。

测试版需配套更新桥接 APK 和 WebUI。设置中的「跟随 OPPO 互传接收范围」默认关闭。开启后，仅当系统互传选择「所有人（10 分钟）」时，OShare 桥接才接收新的 Apple 邀请。切回联系人、关闭或无法读取范围时，待确认邀请会失效，进行中的传输可继续。Quick Share 独立接收由其自身设置管理。此策略仅管理桥接接收，底层服务仍按 PME110 原有策略运行。

接收邀请有完整大小估计时显示总量。暂存文件与正式副本可能同时占用空间，容量不足时提示清理。分享排障信息可选「导出脱敏摘要」，仅写入模块版本、模式和服务状态。原始日志保留独立导出入口。
关于页显示 **作者：weijuns**，下面列出原作者致谢与来源。
设置通过桥接实际读取的 `Settings.Global` 保存，不再使用早期原型的独立文本文件。

## 速度与网络策略

AirDrop 的 AWDL 信道与手机自己的 Wi-Fi / 热点互相影响，本模块按下表自动选择信道。**手机端实测，不是理论值。**

| 手机当前状态 | AWDL 信道 | 实测/预期速度 | 说明 |
| --- | --- | --- | --- |
| Wi-Fi 关闭，无热点 | 5GHz Ch 149 | 约 10 MB/s（手机→Mac 32 MiB 实测 10.3 MB/s，Mac→手机约 5 MB/s） | 关闭 Wi-Fi 也能用，模块会绕过 Mosey 对 Wi-Fi 开关的等待 |
| 连 2.4GHz Wi-Fi | 5GHz Ch 149 | 同上 | 最佳组合，STA 与 AWDL 不同频段，互不干扰 |
| 连 5GHz Wi-Fi，策略为「传输期间暂停 5GHz Wi-Fi」（**默认**） | 5GHz Ch 149 | 同上 | 暂停手机连接路由器的 5GHz Wi-Fi，见下文 |
| 连 5GHz Wi-Fi，策略为「保持 5GHz Wi-Fi 连接」 | 2.4GHz Ch 6 | 约 0.3~1 MB/s | 不断网，但慢。慢的原因在 Mac 一侧，见下文 |
| 开 5GHz 热点 | 2.4GHz Ch 6 | 较慢 | 5GHz 热点与 5GHz AWDL 不能同时存在，AWDL 自动让出 |
| 开 2.4GHz 热点 | 5GHz Ch 149 | 同「Wi-Fi 关闭」 | 异频段，可共存 |

### 「传输期间暂停 5GHz Wi-Fi」是什么意思

设置位置：WebUI → 设置 → 5GHz Wi-Fi 传输策略。默认即为此项。

- **只影响手机自己去连路由器的 5GHz Wi-Fi**（手机作为客户端），通过 `cmd wifi start-restricting-auto-join-to-subscription-id` 暂停自动加入。
- **不影响手机热点**：热点开着、Mac 或手表已连到手机热点时，它们不会被断开。
- 手机连的是 2.4GHz Wi-Fi 时什么都不做。
- 开启 5GHz 热点、切回「保持 5GHz Wi-Fi 连接」或模块停止时，会自动恢复 Wi-Fi 自动连接。
- 该策略并非只在文件传输的几秒内生效：只要模块在运行且手机连着 5GHz Wi-Fi，就会暂停它，之后手机会连回 2.4GHz 或保持断开。不想断开 5GHz Wi-Fi 的话请选「保持 5GHz Wi-Fi 连接」，代价是速度明显下降。

### 为什么 2.4GHz Ch 6 会慢

MTK Wonder 在 Ch 6 上的物理速率并不低（HT20 2SS MCS11，约 78 Mbps）。慢的原因是 Mac 一侧：Mac 自己连着 5GHz Wi-Fi 时，只给 AWDL 的 Ch 6 分配 16 个时隙中的 1~3 个，而且时隙零散，导致 TCP 重传和长时间等待。这不是手机端能单独修好的。

### 已修复的问题

- **A-MSDU 丢包**：MTK Wonder 的 `wondertap0` 只支持 MTU 1500，Mosey 60715 默认开启 A-MSDU Jumbo 会导致大于 1500 字节的帧全部丢失。模块在 `StartMoseyConfig` 里固定 `daemon_amsdu=false`。
- **5GHz 热点看不见**：AWDL 占着 5GHz 信道时，`ap0` 会一直卡在 `REQING_CHANNEL`，不发 Beacon。现在检测到 5GHz 热点后 AWDL 自动切到 Ch 6，热点约 46 ms 内恢复。
- **开 5GHz 热点后发送一直「等待对方接收」**：Mosey 60715 的 `byo.a` 共存检查此前被错误的参数判断绕过。已按字节码修正，热点开着也能发送。
- **2.4GHz 热点连不上**：之前热点频率未读出时被误判为 5GHz，导致 AWDL 不让出信道。现在会读取 SoftAP 配置的频段再判断。
- **软重启后搜不到设备、手机卡顿**：软重启会清掉对 Mosey 的系统挂载，Mosey 降级为普通应用，缺少 `BLUETOOTH_PRIVILEGED`、`NETWORK_FACTORY` 等权限。安装时会从本机已安装的 Mosey 生成系统特权层（不下载、不随包携带厂商 APK），并随包提供权限白名单 XML。
- **重启 `mosey_server` 后速度异常**：`mosey0` 地址变化后会重建 NetworkAgent。
- **Mosey `90343` 适配与异常熔断（`v1.1.11`–`v1.1.12`）**：适配 Play 商店更新的 `90343`（`1.0.1019059359`），修复 `ProviderApi.nativeReceiveBusy()` / `receiveExists()` 字段映射，并在 `discovery-guard.sh` 内置版本校验与连续报错自动停机熔断（WebUI 首页显示错误详情）。
- **同一台苹果设备重复显示（`v1.1.13`）**：`OShareBridge` 新增物理设备去重（优先按 `deviceId`，兜底按 `name + model + type`），不顶替正在传输中的记录。
- **`send returned 13` 过期目标报错（`v1.1.14`）**：`Mosey` 返回 `13`（找不到对应活跃控制器）时自动从列表移除该失效目标并提示「设备状态已过期，请稍后重试」。
- **冷启动握手风暴与首次打开发现不稳定（`v1.1.17`–`v1.1.19`）**：`BridgeMessenger` 改为复用单例 `server` `Messenger` 并去重重复 `attach()`，每次打开互传强制下发 `discover_start`，通道启动后 `600ms` 防抖补发发现脉冲。`mosey` 就绪后打开分享面板约 `0.26~0.54s` 即可发现设备。

### 使用注意

- 请保持手机 **蓝牙开启**。Wi-Fi 可开可关。
- 刚软重启完前 **20~30 秒** `mosey` 正在做首次冷启动初始化，这期间打开互传可能暂时搜不到设备（不会报错）；等它就绪后再打开即可秒出。
- 底层 `mosey0` 存在或界面能发现 Mac，并不代表发送条件已经满足，请以实际收发为准。
- 附近有其他 Mac 时，它们可能成为 AWDL 主控并压缩 Ch 149 的时隙，起步几秒偶尔偏慢，传输开始后会恢复。
- 软重启（KernelSU）可以使用；**不要整机重启**，临时 root 会丢失。
- **尚未在冷启动（整机重启并重新获取 root）后做完整验收**，这一点仍需要在具备持久 root 的设备上验证。

Mac 的接收提示由 macOS 呈现。实测曾遇到状态栏软件影响提示，关闭该软件后接收弹窗恢复；
不应据此更换手机驱动。

## 构建

源码包含完整桥接 Java 工程、WebUI、安装脚本和 MTK 绑定源码，私钥与设备输入不入库。
需要 JDK 21、Android SDK Platform 36 / Build Tools 37.0.0、Node.js 与 npm。

```sh
cd webui
npm ci
npm run check
npm run build
cd ..
cp -R webui/dist/. module/webroot/

# 指向自己的私钥和密码文件，切勿提交私钥。
export OPAIR_KEYSTORE=/absolute/private/release.p12
export OPAIR_PASSWORD_FILE=/absolute/private/release.password
export OPAIR_LINEAGE="$PWD/tools/pme110/signing-lineage.bin"
python3 tools/pme110/build.py bridge
python3 tools/pme110/check_runtime.py module/companion/OShareAirDrop.apk
# 连接测试手机，实际执行不读取缓存的设备列表与接收界面解析：
python3 tools/pme110/smoke_android.py

# 按 kernel/mtk-pme110/README.md 构建精确内核绑定，分别放入
# module/kernel/15865446/ 与 module/kernel/16966461/。
python3 tests/pme110/test_migration.py
python3 tools/pme110/build.py package
```

依赖版本和 SHA256 固定在 `tools/pme110/build.py`。桥接从源码编译，不再替换已有 APK 的 DEX。
发布版使用 weijuns 的独立签名，公开证书链允许从早期实验签名升级；证书链不包含私钥。
其他维护者需要自己的签名，并清除 `OPAIR_LINEAGE` 或提供自己的合法轮换链；本仓库的证书链
只适用于 weijuns 的发布私钥。没有匹配的签名或合法轮换链时，不能直接覆盖本项目 APK。

旧 Qualcomm 代码和说明作为上游参考保留，不进入 PME110 迁移包。
原说明见 [UPSTREAM-README.md](docs/UPSTREAM-README.md)，本分支以本页及 `tools/pme110/` 为准。

## 致谢与许可

- **TimelessU / Weverses — [OPAirDrop](https://github.com/Weverses/OPAirDrop)**：原项目、OShare 桥接、接收界面和 WebUI。
- **34306 — [AirDropVivoCN](https://github.com/34306/AirDropVivoCN)**：早期研究、部署及 Wonder 运行时绑定思路。
- **fei-ke — [Unlock CN GMS](https://github.com/fei-ke/unlock-cn-gms)**：国行 GMS 解锁方案；本分支沿用 OPAirDrop 的 feature 过滤实现并注明来源。
- **thelok1s / mosey-extended、FeelLiao / mosey-bada** 及其他上游研究者：部署和服务接入参考。
- **libxposed / LSPosed、LuckyPray / DexKit、Vue、miuix-vue、KernelSU**：运行及构建依赖。

用户态适配和脚本按 GPL-3.0-only；内核绑定按 GPL-2.0-only；其他文件保留原许可。
厂商组件不因本项目开源而变为 GPL。详见 [LICENSE](LICENSE)、[LICENSING.md](LICENSING.md)、
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。本项目与 Apple、Google、OPPO / Oplus 无官方隶属或背书关系。
