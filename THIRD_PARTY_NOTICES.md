# Third-Party Notices

CoreLLM integrates or bundles the following third-party components. Refer to each upstream project for full license terms and source code.

| Component | License | Notes / Location |
|---|---|---|
| llama.cpp | MIT | Local GGUF inference and mtmd multimodal support; XCFramework in `Frameworks/build-apple/llama.xcframework` (trimmed to iOS arm64). Upstream: https://github.com/ggml-org/llama.cpp |
| a-Shell | Upstream project license | Embedded runtime used by the Developer edition; runtime assets are prepared separately with `scripts/prepare_ashell_runtime.sh`. Upstream: https://github.com/holzschu/a-shell |
| Appwright | AGPL-3.0 | In-process Swift toolchain integration; license, NOTICE and third-party license texts in `Licenses/Appwright/`. The Developer IPA embeds Appwright-derived code; comply with AGPL-3.0 when redistributing. Upstream: https://github.com/blackpaw-studio/appwright |
| Hotd0g | GPL-3.0 | Sandbox-escape research integration; see `CoreLLM/Exploits/LICENSE-hotd0g`. |
| worse_query | GPL-3.0 | Sandbox-escape research integration; see `CoreLLM/Exploits/LICENSE-worse_query`. |
| BariStore | MIT | Python pairing / RemotePairing / RSD implementation under `CoreLLM/Resources/bari_py/`; license in `CoreLLM/Resources/bari_py/BARISTORE_LICENSE.txt`. |
| libssh | LGPL-2.1 | Developer SSH/SFTP server; prebuilt dynamic library under `vendor/libssh/`. |
| OpenSSL | OpenSSL License / SSLeay License | libssh dependency; prebuilt framework under `vendor/openssl.framework/`. |
| MetricMeasurement | Upstream license | Non-jailbroken process-metrics reference; see `CoreLLM/SystemMetrics/README.md`. |

The Public and Developer IPAs in GitHub Releases are distributed unsigned and sanitized; no third-party proprietary content is claimed as original work.
