# CoreLLM

**On-Device LLM & Developer Workspace for iPhone (iOS 27 / arm64)**

**CoreLLM** 是一款面向 **iOS 27 / arm64 iPhone** 的端侧本地大模型与开发者工作区应用，支持 Metal 本地 GGUF 推理、多服务商云端 API、实时可见的思考与工具调用、内置文件查看器、以及可选的完整端侧开发环境，并针对 **iPhone 17 Pro Max（A19 Pro / 12GB 统一内存 / iOS 27.3）** 等 12GB 旗舰机型做了专项调优。

---

## 双版本发行（Public & Developer）

仓库同时维护 **Public（精简版）** 与 **Developer（完整开发者版）** 两个版本：

| 版本 | Release 产物 | 体积 | 核心能力 |
| --- | --- | --- | --- |
| **Public** | `CoreLLM-public.ipa` | ~9 MB | Metal 本地 GGUF 推理（`llama.cpp` + `mtmd` 视觉）、多服务商云端 API、完整实时思考与工具执行过程、内置双工作流 Agent、9 个内置文件查看器、存储与中间文件一键清理 |
| **Developer** | `CoreLLM-developer.ipa.part1` + `part2` | ~3.5 GB（合并后） | 包含 Public 版全部功能 + 内嵌 a-Shell 2.4.0 运行时（Python 3.13 / Node / Perl / Vim / Clang 22 / FFmpeg / 81 个 `pkg` 预装包）、内置 SSH/SFTP 服务、端侧 Swift 6.4.2 编译器 + iPhoneOS 27.0 SDK、本机调试工具 |

> **Release 安装说明**
> - **Public 版**：直接下载 `CoreLLM-public.ipa`，用自己的 Apple 开发者证书或签名工具重签安装。
> - **Developer 版**：因 GitHub 单附件上限为 2 GB，拆分为 `CoreLLM-developer.ipa.part1` 和 `CoreLLM-developer.ipa.part2`。将两个分卷与合并脚本放到同一目录后执行：
>   - macOS / Linux：`./merge-developer-ipa.sh`
>   - Windows：双击 `merge-developer-ipa.bat`
>   脚本会先校验 SHA-256，再合并生成 `CoreLLM-developer.ipa`。
> - 所有 Release IPA 均为**未签名、已脱敏**包，不含任何个人证书、私钥或描述文件。

---

## 核心特性

- **本地与云端双引擎**：
  - **本地推理**：集成 `llama.cpp`（Metal + `mtmd` 视觉投影），支持 Qwen3.5 / Qwen3 / Llama / Gemma / DeepSeek 等 GGUF 模型、断点续传下载与文件导入。
  - **云端 API**：支持 OpenAI、Anthropic Claude、Gemini、DeepSeek、Qwen、OpenRouter、Groq、Mistral 等多协议与自定义端点，API Key 仅保存在系统 Keychain 中；回复下方实时统计输出速度（`t/s`）、输入/输出 Token 数、首字耗时与估算费用。
- **12GB 旗舰 / iPhone 17 Pro Max 专项调优**：
  - 自动识别 `iPhone18,1` / `iPhone18,2`（A19 Pro / 12GB），预填与视觉批处理提升至 `n_batch=1024 / n_ubatch=512`（自动回退保护），全 GPU 层卸载时解码收敛到 2P 性能核 / 批处理 4 线程；12GB 机型高余量下解锁 9B 模型 16K 上下文。
  - 设置页内置「一键应用本机最佳设置」、系统内存告警自动清理空闲 KV 缓存，以及热状态监控。
- **透明可见的思考与执行过程**：
  - 思考过程与工具调用明细默认完整实时展开，顶部状态条实时提示当前执行动作（如 `正在深度思考…` / `正在执行 · terminal`），命令与结果不截断并支持长按复制与一键复制思考全文。
- **工作区与内置 Agent**：
  - 首次启动自动预置实用 Agent 角色（存于 `Documents/Agents/`，可自由增删改）：**iOS 插件与闪退调试专家**（默认只读安全模式）与 **iOS 打包与上架发布助手**。
  - 支持 4 档工作区权限、9 种内置文件查看器（代码/文本、Hex、Plist、SQLite3、ZIP、图片、音视频、WebKit、Quick Look）与 PiP 画中画后台保活。
- **存储与中间文件安全清理**：
  - 设置页提供「存储与中间文件清理」，实时扫描并一键清理 `/tmp`、下载残片及工作区编译中间产物（`build/`、`DerivedData/`、`*.o`、`__pycache__`），并默认在任务结束后自动清理临时文件；绝不误删已下载的 GGUF 模型、聊天记录与 Keychain 凭据。

---

## 从源码构建

### 环境要求
- macOS + **Xcode 27+**（推荐 Xcode 27.3 / iOS 27.3 SDK）
- 构建 **Public 版** 开箱即用（`Frameworks/build-apple/llama.xcframework` 已随仓库提供）
- 构建 **Developer 版** 需先将 a-Shell 2.4.0 及工具链运行时准备好并置于仓库根目录的 `AShellRuntime/`（已被 `.gitignore` 忽略）

### 编译未签名 IPA
```bash
# 仅编译 Public 版 -> dist/CoreLLM-public.ipa
./scripts/build_variants.sh public

# 仅编译 Developer 版 -> dist/CoreLLM-developer.ipa
./scripts/build_variants.sh developer

# 同时编译 Public 与 Developer 双版本
./scripts/build_variants.sh
```

### 使用个人证书自动签名编译（含大内存权限与 App Groups）
在 `project.yml` / `CoreLLM.xcodeproj` 中将 Team ID 与 Bundle ID 改为你的账号配置，或通过命令行直接覆盖：
```bash
xcodebuild -project CoreLLM.xcodeproj -scheme CoreLLM \
  -configuration ReleaseDev -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  -allowProvisioningUpdates \
  CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES \
  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM=<YOUR_TEAM_ID> \
  CODE_SIGN_IDENTITY="Apple Development" \
  CODE_SIGN_ENTITLEMENTS=CoreLLM/CoreLLM.entitlements build
```

---

## 安全与开源许可

- 本仓库不包含任何证书、私钥、描述文件、设备 UDID 或 API Key，详见 [SECURITY.md](SECURITY.md)。
- 本项目采用 **GNU General Public License v3.0 (GPL-3.0)** 开源，详见 [LICENSE](LICENSE)。
- 集成的第三方组件及其各自开源协议见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 与 `Licenses/` 目录。
