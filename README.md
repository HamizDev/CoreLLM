# CoreLLM — On-Device LLM & Developer Workspace for iPhone

**CoreLLM** 是一款面向 **iOS 27 / arm64 iPhone** 的端侧本地大模型与开发者工作区应用（基于开源项目 [PeakLLM](https://github.com/jbjfnb666/PeakLLM) 定制，针对 **iPhone 17 Pro Max · A19 Pro / 12GB 统一内存 / iOS 27.3** 深度调优）。

仓库同时维护 **Public（精简版）** 与 **Developer（完整开发者版）** 两个发行版本：

| 版本 | 产物 | 包含能力 |
| --- | --- | --- |
| **Public 版** | `CoreLLM-public.ipa`（约 15 MB） | Metal 本地 GGUF 推理（`llama.cpp` + `mtmd` 视觉）、多服务商云端 API、完整实时思考与工具执行过程、Agent 工作区（含预置插件调试与上架发布助手）、9 个内置查看器、存储与中间文件一键清理 |
| **Developer 版** | `CoreLLM-developer.ipa.part1` + `part2`（合并后约 3.5 GB） | 包含 Public 版全部功能 + 内嵌 a-Shell 2.4.0 运行时（Python 3.13 / Node / Perl / Vim / Clang 22 / FFmpeg / 81 个 `pkg` 预装包）、SSH/SFTP 服务、端侧 Swift 6.4.2 编译器 + iPhoneOS 27.0 SDK、`peakdebug` 本机调试 |

> **Release 下载说明**
> - **Public 版**：直接下载 `CoreLLM-public.ipa` 用自己的证书签名安装。
> - **Developer 版**：因 GitHub 单附件上限为 2GB，拆分为 `CoreLLM-developer.ipa.part1` 和 `CoreLLM-developer.ipa.part2`；下载两个分卷和合并脚本后运行 `./merge-developer-ipa.sh`（macOS/Linux）或双击 `merge-developer-ipa.bat`（Windows）校验 SHA-256 并合并为 `CoreLLM-developer.ipa`。
> - GitHub Release 中的 IPA 均为**未签名、已脱敏**包（不含个人证书、私钥或描述文件），安装到非越狱设备前请使用自己的 Apple Developer 证书 / 自签工具重签。

---

## CoreLLM 专项优化亮点（iPhone 17 Pro Max / iOS 27.3）

- **极简视觉识别**：全新纯深黑底色几何 `C` + 核心星标 App Icon 及 App 内统一 `BrandMark`，搭配发光渐变 `CoreLLM` 启动动画。
- **A19 Pro 推理调优**：自动识别 `iPhone18,1` / `iPhone18,2`（A19 Pro / 12GB），预填与多模态 `mtmd` 批处理提升至 `n_batch=1024 / n_ubatch=512`（自动回退保护），全 Metal 层卸载时解码收敛到 2 个性能核 / 批处理 4 线程，关闭冗余内部计时开销；12GB 机型 9B 模型在内存余量 ≥ 1.1GB 时解锁 16K 上下文。
- **完整实时思考与执行过程**：默认展开思考过程与工具调用明细，流式合批刷新（~30ms）并修复思考块 O(N²) 重扫开销，顶部实时显示当前正在执行的步骤（`正在深度思考…` / `正在执行 · terminal` 等），支持全文复制且不截断命令与结果。
- **专属内置 Agent 角色**（首次启动自动生成到 `Documents/Agents/`，可自由编辑）：
  - **iOS 插件与闪退调试专家**（默认只读安全模式，专注 `.ips` 崩溃日志、Hook/dylib 注入冲突与 Mach-O 分析）
  - **iOS 打包与上架发布助手**（`Info.plist`、隐私清单、签名核验与 App Store Connect 发布自检）
- **中间文件与缓存安全清理**：设置页提供「存储与中间文件清理」，支持扫描并一键清理 `/tmp`、下载残片与工作区编译中间产物（`build/`、`DerivedData/`、`*.o`、`__pycache__`），并默认在任务结束后自动清理临时文件；绝不误删已下载的 GGUF 模型、对话记录与 Keychain 密钥。
- **一键最佳配置 & 内存/热状态保护**：设置页顶部提供「一键应用 iPhone 17 Pro Max 最佳设置」，并监听系统内存告警（空闲低内存自动清理 KV 缓存）与热状态变化。

---

## 从源码构建双版本

### 环境要求
- macOS + **Xcode 27+**（推荐 Xcode 27.3 / iOS 27.3 SDK）
- 仅构建 **Public 版** 无需任何额外外部资源（`Frameworks/build-apple/llama.xcframework` 已内置）
- 构建 **Developer 版** 需提前将 a-Shell 2.4.0 及工具链运行时准备在项目根目录的 `AShellRuntime/`（已在 `.gitignore` 忽略）

### 1. 仅编译 Public 版
```bash
./scripts/build_variants.sh public
# 产物：dist/CoreLLM-public.ipa
```

### 2. 仅编译 Developer 版
```bash
./scripts/build_variants.sh developer
# 产物：dist/CoreLLM-developer.ipa
```

### 3. 同时编译双版本
```bash
./scripts/build_variants.sh
# 产物：dist/CoreLLM-public.ipa 与 dist/CoreLLM-developer.ipa
```

### 4. 使用自己的证书自动签名（含大内存权限与 5 个 App Groups）
```bash
xcodebuild -project PeakLLM.xcodeproj -scheme PeakLLM \
  -configuration ReleaseDev -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  -allowProvisioningUpdates \
  CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES \
  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM=<YOUR_TEAM_ID> \
  CODE_SIGN_IDENTITY="Apple Development" \
  CODE_SIGN_ENTITLEMENTS=PeakLLM/CoreLLM.entitlements build
```

---

## 许可与致谢

本项目基于开源项目 **PeakLLM** 演进，完整保留所有上游开源许可证与声明，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 与 `Licenses/` 目录（包括 llama.cpp MIT、a-Shell、Appwright AGPL-3.0、Hotd0g / worse_query GPL-3.0、BariStore MIT、libssh LGPL-2.1、OpenSSL 等）。
