import Foundation

enum ChatRole: String, Codable {
    case system
    case user
    case assistant
}

struct GenerationStats: Codable, Equatable {
    var promptTokens: Int = 0
    var outputTokens: Int = 0
    var promptTPS: Double = 0
    var decodeTPS: Double = 0
    var ttft: Double = 0
    var totalTime: Double = 0
    var costUSD: Double? = nil
    // Provider output usage can include invisible reasoning; keep it separate from live visible rate.
    var answerRateIsUnverified: Bool? = nil
}

struct ChatToolStep: Codable, Hashable {
    var eventID: UUID? = nil
    var kind: String
    var title: String
    var detail: String
}

/// 最终交付文件（用于在回答下方渲染带打开方式菜单的文件卡片）。
struct DeliverableFile: Codable, Hashable, Identifiable {
    var path: String
    var name: String
    var note: String? = nil
    var id: String { path }
}

struct LocalChatAttachment: Codable, Equatable, Sendable {
    var id: UUID = UUID()
    let name: String
    let byteCount: Int
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var role: ChatRole
    var content: String = ""
    var reasoning: String = ""
    var stats: GenerationStats?
    var createdAt: Date = Date()
    var isError: Bool = false
    var isStreaming: Bool = false
    var imageJPEG: Data? = nil
    var imageName: String? = nil
    var fileText: String? = nil
    var fileName: String? = nil
    var localAttachment: LocalChatAttachment? = nil
    var toolSteps: [ChatToolStep]? = nil
    var deliverables: [DeliverableFile]? = nil

    var hasImage: Bool { imageJPEG != nil }

    static func user(_ text: String) -> ChatMessage {
        ChatMessage(role: .user, content: text)
    }

    static func assistantStreaming() -> ChatMessage {
        ChatMessage(role: .assistant, isStreaming: true)
    }
}

struct LocalModel: Identifiable, Hashable {
    let id: String
    let displayName: String
    let shortName: String
    let repository: String
    let filename: String
    let bytes: Int64
    let paramsB: Double
    let quant: String
    let estimatedLoadedGB: Double
    let badge: String
    let summary: String
    let citation: String
    var family: String = "Qwen"
    var capabilities: [String] = ["文本"]
    var sizeHintBytes: Int64 = 0
    var downloadURLString: String? = nil

    var remoteURL: URL {
        if let downloadURLString, let url = URL(string: downloadURLString) {
            return url
        }
        return URL(string: "https://modelscope.cn/models/\(repository)/resolve/master/\(filename)")!
    }

    var expectedSizeBytes: Int64 {
        bytes > 0 ? bytes : sizeHintBytes
    }

    var isApproximateSize: Bool {
        bytes == 0 && sizeHintBytes > 0
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: expectedSizeBytes, countStyle: .file)
    }

    var capabilityText: String {
        capabilities.joined(separator: " · ")
    }
}

enum ModelFitLabel {
    case perfect
    case tight
    case over

    var text: String {
        switch self {
        case .perfect: return "完美适配"
        case .tight: return "内存紧张"
        case .over: return "超出上限"
        }
    }
}

enum ModelCatalog {
    static var recommendedID: String {
        recommended(forRAMGB: Hardware.physicalGB).id
    }

    static let core: [LocalModel] = [
        LocalModel(
            id: "qwen35-9b-iq4xs",
            displayName: "Qwen3.5 9B · IQ4_XS",
            shortName: "Qwen3.5 9B",
            repository: "unsloth/Qwen3.5-9B-GGUF",
            filename: "Qwen3.5-9B-IQ4_XS.gguf",
            bytes: 5_168_653_536,
            paramsB: 9.0,
            quant: "IQ4_XS",
            estimatedLoadedGB: 6.1,
            badge: "推荐",
            summary: "9B 旗舰密度，量化后约 5.2GB；保留 8K 上下文的余量，是这台 12GB 机器上质量与稳定性的最佳平衡。",
            citation: "Unsloth Dynamic 2.0 · Qwen3.5"
        ),
        LocalModel(
            id: "qwen35-9b-q4km",
            displayName: "Qwen3.5 9B · Q4_K_M",
            shortName: "Qwen3.5 9B 高画质",
            repository: "unsloth/Qwen3.5-9B-GGUF",
            filename: "Qwen3.5-9B-Q4_K_M.gguf",
            bytes: 5_680_522_464,
            paramsB: 9.0,
            quant: "Q4_K_M",
            estimatedLoadedGB: 6.6,
            badge: "画质",
            summary: "标准 Q4_K_M，比 IQ4_XS 略精细，但加载后接近 6.7GB；建议 4K 上下文，8K 有被系统回收的风险。",
            citation: "Unsloth · Qwen3.5"
        ),
        LocalModel(
            id: "qwen35-9b-q3km",
            displayName: "Qwen3.5 9B · Q3_K_M",
            shortName: "Qwen3.5 9B 长上下文",
            repository: "unsloth/Qwen3.5-9B-GGUF",
            filename: "Qwen3.5-9B-Q3_K_M.gguf",
            bytes: 4_673_643_744,
            paramsB: 9.0,
            quant: "Q3_K_M",
            estimatedLoadedGB: 5.6,
            badge: "长文",
            summary: "省出约 1GB 内存，可把上下文拉到 16K；适合长文档对话，代价是高密度推理略有损失。",
            citation: "Unsloth · Qwen3.5"
        ),
        LocalModel(
            id: "qwen35-4b-q5km",
            displayName: "Qwen3.5 4B · Q5_K_M",
            shortName: "Qwen3.5 4B",
            repository: "unsloth/Qwen3.5-4B-GGUF",
            filename: "Qwen3.5-4B-Q5_K_M.gguf",
            bytes: 3_143_656_608,
            paramsB: 4.0,
            quant: "Q5_K_M",
            estimatedLoadedGB: 4.0,
            badge: "轻快",
            summary: "4B 但量化更精细，响应明显更快；适合日常问答、改写和翻译，长链推理交给 9B。",
            citation: "Unsloth · Qwen3.5"
        ),
        LocalModel(
            id: "qwen35-08b-q4km",
            displayName: "Qwen3.5 0.8B · Q4_K_M",
            shortName: "Qwen3.5 0.8B",
            repository: "unsloth/Qwen3.5-0.8B-GGUF",
            filename: "Qwen3.5-0.8B-Q4_K_M.gguf",
            bytes: 532_517_120,
            paramsB: 0.8,
            quant: "Q4_K_M",
            estimatedLoadedGB: 1.1,
            badge: "极速",
            summary: "半 GB 的即开即用模型，用来验证链路、做草稿或离线小工具；让它写长文会力不从心。",
            citation: "Unsloth · Qwen3.5"
        )
    ]

    /// 社区常见 GGUF 模型。部分仓库/文件名为社区约定，若上游改名可在
    /// “文件”App 中直接导入 GGUF；大小是估算值，用于按 RAM 推荐和进度显示。
    static let extended: [LocalModel] = [
        approx("qwen35-4b-q4km", "Qwen3.5 4B · Q4_K_M", "Qwen3.5 4B 轻量",
               repo: "unsloth/Qwen3.5-4B-GGUF", file: "Qwen3.5-4B-Q4_K_M.gguf",
               sizeGB: 2.5, params: 4, quant: "Q4_K_M", loadGB: 3.1,
               badge: "6GB 推荐", family: "Qwen", caps: ["文本", "视觉"],
               summary: "4B Q4 是 6GB 机型（iPhone 12 Pro / M1 iPad 8GB 也可）最稳的起点，速度和质量平衡，支持视觉投影。",
               citation: "Unsloth · Qwen3.5"),
        approx("qwen3-8b-q4km", "Qwen3 8B · Q4_K_M", "Qwen3 8B",
               repo: "Qwen/Qwen3-8B-GGUF", file: "Qwen3-8B-Q4_K_M.gguf",
               sizeGB: 5.03, params: 8, quant: "Q4_K_M", loadGB: 5.6,
               badge: "8GB 推荐", family: "Qwen", caps: ["文本", "推理"],
               summary: "8B 通用模型，8GB RAM 设备（iPhone 15 Pro / M1 iPad 8GB）的主力选择；12GB 设备可跑但不如 9B 密度高。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen3-4b-q4km", "Qwen3 4B · Q4_K_M", "Qwen3 4B",
               repo: "Qwen/Qwen3-4B-GGUF", file: "Qwen3-4B-Q4_K_M.gguf",
               sizeGB: 2.5, params: 4, quant: "Q4_K_M", loadGB: 3.1,
               badge: "轻量", family: "Qwen", caps: ["文本", "推理"],
               summary: "通用 4B 推理模型，适合 6GB 设备和中低内存 iPad；响应快，适合日常问答和工具调用。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen3-1.7b-q4km", "Qwen3 1.7B · Q4_K_M", "Qwen3 1.7B",
               repo: "Qwen/Qwen3-1.7B-GGUF", file: "Qwen3-1.7B-Q4_K_M.gguf",
               sizeGB: 1.1, params: 1.7, quant: "Q4_K_M", loadGB: 1.5,
               badge: "低内存", family: "Qwen", caps: ["文本", "推理"],
               summary: "4GB RAM 设备也能运行的轻量模型，适合草稿、摘要和离线小工具。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen3-0.6b-q4km", "Qwen3 0.6B · Q4_K_M", "Qwen3 0.6B",
               repo: "Qwen/Qwen3-0.6B-GGUF", file: "Qwen3-0.6B-Q4_K_M.gguf",
               sizeGB: 0.4, params: 0.6, quant: "Q4_K_M", loadGB: 0.8,
               badge: "极速", family: "Qwen", caps: ["文本"],
               summary: "最低门槛的文本模型，用于验证链路和极速草稿；不适合复杂推理。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen25-14b-q4km", "Qwen2.5 14B · Q4_K_M", "Qwen2.5 14B",
               repo: "Qwen/Qwen2.5-14B-Instruct-GGUF", file: "qwen2.5-14b-instruct-q4_k_m.gguf",
               sizeGB: 9.0, params: 14, quant: "Q4_K_M", loadGB: 9.6,
               badge: "16GB 推荐", family: "Qwen", caps: ["文本", "长文"],
               summary: "14B 需要 16GB RAM 的 iPad / Mac 级设备；质量明显高于 9B，但 iPhone 12GB 不建议尝试。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen25-7b-q4km", "Qwen2.5 7B · Q4_K_M", "Qwen2.5 7B",
               repo: "Qwen/Qwen2.5-7B-Instruct-GGUF", file: "qwen2.5-7b-instruct-q4_k_m.gguf",
               sizeGB: 4.7, params: 7, quant: "Q4_K_M", loadGB: 5.3,
               badge: "通用", family: "Qwen", caps: ["文本", "中文"],
               summary: "成熟稳定的 7B 中文模型，8GB 设备可尝试 4K 上下文；适合写作、总结和翻译。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen25-3b-q4km", "Qwen2.5 3B · Q4_K_M", "Qwen2.5 3B",
               repo: "Qwen/Qwen2.5-3B-Instruct-GGUF", file: "qwen2.5-3b-instruct-q4_k_m.gguf",
               sizeGB: 2.0, params: 3, quant: "Q4_K_M", loadGB: 2.6,
               badge: "6GB 入门", family: "Qwen", caps: ["文本", "中文"],
               summary: "3B 中文模型，6GB 设备上比 4B 更宽裕；适合作为 iPhone 12 Pro 的保守选择。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen25-coder-7b-q4km", "Qwen2.5 Coder 7B · Q4_K_M", "Qwen2.5 Coder 7B",
               repo: "Qwen/Qwen2.5-Coder-7B-Instruct-GGUF", file: "qwen2.5-coder-7b-instruct-q4_k_m.gguf",
               sizeGB: 4.7, params: 7, quant: "Q4_K_M", loadGB: 5.3,
               badge: "代码", family: "Qwen", caps: ["代码", "文本"],
               summary: "代码补全、重构和解释的社区常用模型；8GB 以上设备可用，搭配工作区工具效果更好。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen25-coder-3b-q4km", "Qwen2.5 Coder 3B · Q4_K_M", "Qwen2.5 Coder 3B",
               repo: "Qwen/Qwen2.5-Coder-3B-Instruct-GGUF", file: "qwen2.5-coder-3b-instruct-q4_k_m.gguf",
               sizeGB: 2.0, params: 3, quant: "Q4_K_M", loadGB: 2.6,
               badge: "代码轻量", family: "Qwen", caps: ["代码", "文本"],
               summary: "6GB 设备可用的代码模型，适合小脚本、正则和单文件修改。",
               citation: "Qwen 官方 · ModelScope"),
        approx("llama31-8b-q4km", "Llama 3.1 8B · Q4_K_M", "Llama 3.1 8B",
               repo: "unsloth/Llama-3.1-8B-Instruct-GGUF", file: "Llama-3.1-8B-Instruct-Q4_K_M.gguf",
               sizeGB: 4.9, params: 8, quant: "Q4_K_M", loadGB: 5.5,
               badge: "英文", family: "Llama", caps: ["文本", "英文"],
               summary: "Meta 8B 通用模型，英文和多语言表现稳定；中文能力弱于 Qwen，适合英文对话。",
               citation: "Unsloth · Llama 3.1"),
        approx("llama32-3b-q4km", "Llama 3.2 3B · Q4_K_M", "Llama 3.2 3B",
               repo: "unsloth/Llama-3.2-3B-Instruct-GGUF", file: "Llama-3.2-3B-Instruct-Q4_K_M.gguf",
               sizeGB: 2.0, params: 3, quant: "Q4_K_M", loadGB: 2.6,
               badge: "英文轻量", family: "Llama", caps: ["文本", "英文"],
               summary: "轻量英文 3B，适合低内存设备和快速英文问答。",
               citation: "Unsloth · Llama 3.2"),
        approx("llama32-1b-q4km", "Llama 3.2 1B · Q4_K_M", "Llama 3.2 1B",
               repo: "unsloth/Llama-3.2-1B-Instruct-GGUF", file: "Llama-3.2-1B-Instruct-Q4_K_M.gguf",
               sizeGB: 0.8, params: 1, quant: "Q4_K_M", loadGB: 1.2,
               badge: "极速英文", family: "Llama", caps: ["文本", "英文"],
               summary: "1B 级英文模型，启动快，适合离线分类、改写和极低内存设备。",
               citation: "Unsloth · Llama 3.2"),
        approx("gemma3-12b-q4km", "Gemma 3 12B · Q4_K_M", "Gemma 3 12B",
               repo: "unsloth/gemma-3-12b-it-GGUF", file: "gemma-3-12b-it-Q4_K_M.gguf",
               sizeGB: 7.3, params: 12, quant: "Q4_K_M", loadGB: 8.0,
               badge: "16GB", family: "Gemma", caps: ["文本", "多语言"],
               summary: "Google Gemma 3 12B，多语言和长文能力强；需要 16GB RAM 设备，12GB iPhone 不推荐。",
               citation: "Unsloth · Gemma 3"),
        approx("gemma3-4b-q4km", "Gemma 3 4B · Q4_K_M", "Gemma 3 4B",
               repo: "unsloth/gemma-3-4b-it-GGUF", file: "gemma-3-4b-it-Q4_K_M.gguf",
               sizeGB: 2.5, params: 4, quant: "Q4_K_M", loadGB: 3.1,
               badge: "多语言", family: "Gemma", caps: ["文本", "多语言"],
               summary: "4B 多语言模型，适合 6-8GB 设备；中文表现取决于提示词，工具调用不如 Qwen 稳定。",
               citation: "Unsloth · Gemma 3"),
        approx("gemma3-1b-q4km", "Gemma 3 1B · Q4_K_M", "Gemma 3 1B",
               repo: "unsloth/gemma-3-1b-it-GGUF", file: "gemma-3-1b-it-Q4_K_M.gguf",
               sizeGB: 0.8, params: 1, quant: "Q4_K_M", loadGB: 1.2,
               badge: "极速", family: "Gemma", caps: ["文本", "多语言"],
               summary: "1B 级多语言模型，适合低内存设备和快速草稿。",
               citation: "Unsloth · Gemma 3"),
        approx("phi4-mini-q4km", "Phi-4 mini 3.8B · Q4_K_M", "Phi-4 mini",
               repo: "unsloth/Phi-4-mini-instruct-GGUF", file: "Phi-4-mini-instruct-Q4_K_M.gguf",
               sizeGB: 2.5, params: 3.8, quant: "Q4_K_M", loadGB: 3.1,
               badge: "推理轻量", family: "Phi", caps: ["文本", "推理"],
               summary: "微软 Phi-4 mini，数学和逻辑推理在 4B 级别较强；适合 6GB 设备做推理题。",
               citation: "Unsloth · Phi-4"),
        approx("deepseek-r1-7b-q4km", "DeepSeek R1 Distill 7B · Q4_K_M", "DeepSeek R1 7B",
               repo: "unsloth/DeepSeek-R1-Distill-Qwen-7B-GGUF", file: "DeepSeek-R1-Distill-Qwen-7B-Q4_K_M.gguf",
               sizeGB: 4.7, params: 7, quant: "Q4_K_M", loadGB: 5.3,
               badge: "推理", family: "DeepSeek", caps: ["推理", "文本"],
               summary: "R1 蒸馏 7B，擅长数学、代码和长链推理；8GB 以上设备可用，输出可能较长。",
               citation: "Unsloth · DeepSeek R1"),
        approx("deepseek-r1-1.5b-q4km", "DeepSeek R1 Distill 1.5B · Q4_K_M", "DeepSeek R1 1.5B",
               repo: "unsloth/DeepSeek-R1-Distill-Qwen-1.5B-GGUF", file: "DeepSeek-R1-Distill-Qwen-1.5B-Q4_K_M.gguf",
               sizeGB: 1.1, params: 1.5, quant: "Q4_K_M", loadGB: 1.5,
               badge: "推理轻量", family: "DeepSeek", caps: ["推理", "文本"],
               summary: "1.5B 推理模型，适合低内存设备做简单数学和逻辑题。",
               citation: "Unsloth · DeepSeek R1"),
        approx("mistral-7b-q4km", "Mistral 7B v0.3 · Q4_K_M", "Mistral 7B",
               repo: "unsloth/mistral-7b-instruct-v0.3-GGUF", file: "Mistral-7B-Instruct-v0.3-Q4_K_M.gguf",
               sizeGB: 4.4, params: 7, quant: "Q4_K_M", loadGB: 5.0,
               badge: "英文", family: "Mistral", caps: ["文本", "英文"],
               summary: "经典 7B 英文模型，风格简洁；中文和工具调用不如 Qwen。",
               citation: "Unsloth · Mistral"),
        approx("smollm3-3b-q4km", "SmolLM3 3B · Q4_K_M", "SmolLM3 3B",
               repo: "unsloth/SmolLM3-3B-GGUF", file: "SmolLM3-3B-Q4_K_M.gguf",
               sizeGB: 1.9, params: 3, quant: "Q4_K_M", loadGB: 2.5,
               badge: "低内存", family: "SmolLM", caps: ["文本", "推理"],
               summary: "Hugging Face 小型 3B 模型，低内存设备可用，适合英文和轻量推理。",
               citation: "Unsloth · SmolLM3")
    ]

    static let all: [LocalModel] = core + extended

    private static func approx(_ id: String,
                               _ displayName: String,
                               _ shortName: String,
                               repo: String,
                               file: String,
                               sizeGB: Double,
                               params: Double,
                               quant: String,
                               loadGB: Double,
                               badge: String,
                               family: String,
                               caps: [String],
                               summary: String,
                               citation: String) -> LocalModel {
        LocalModel(id: id,
                   displayName: displayName,
                   shortName: shortName,
                   repository: repo,
                   filename: file,
                   bytes: 0,
                   paramsB: params,
                   quant: quant,
                   estimatedLoadedGB: loadGB,
                   badge: badge,
                   summary: summary,
                   citation: citation,
                   family: family,
                   capabilities: caps,
                   sizeHintBytes: Int64(sizeGB * 1_000_000_000))
    }

    /// 使用 App 实际识别到的物理内存和当前进程可用内存计算推荐预算。
    static var currentBudgetGB: Double {
        min(Hardware.budgetGB, max(2.0, Hardware.physicalGB * 0.65))
    }

    static func recommended(forRAMGB ram: Double) -> LocalModel {
        let budget = min(Hardware.budgetGB, max(2.0, ram * 0.65))
        let safe = all.filter { $0.estimatedLoadedGB <= budget - 0.40 && !$0.capabilities.contains("代码") }
        let pool = safe.isEmpty ? all.filter { $0.estimatedLoadedGB <= budget + 0.2 } : safe
        return pool.max { lhs, rhs in
            if abs(lhs.paramsB - rhs.paramsB) > 0.05 {
                return lhs.paramsB < rhs.paramsB
            }
            return lhs.estimatedLoadedGB < rhs.estimatedLoadedGB
        } ?? all.min { $0.estimatedLoadedGB < $1.estimatedLoadedGB }!
    }

    static func fit(for model: LocalModel, ramGB: Double? = nil) -> ModelFitLabel {
        let budget = ramGB.map { min(Hardware.budgetGB, max(2.0, $0 * 0.65)) } ?? currentBudgetGB
        if model.estimatedLoadedGB <= budget - 0.40 { return .perfect }
        if model.estimatedLoadedGB <= budget + 0.1 { return .tight }
        return .over
    }

    static func context(for model: LocalModel, requested: Int) -> Int {
        let free = currentBudgetGB - model.estimatedLoadedGB
        if free < 0.25 { return min(requested, 2048) }
        if Hardware.physicalGB < 8 { return min(requested, 4096) }
        if Hardware.physicalGB < 11.0 { return min(requested, 8192) }
        if model.paramsB >= 8 {
            return free >= 1.1 ? min(requested, 16384) : min(requested, 8192)
        }
        return min(requested, 16384)
    }

    static func model(id: String) -> LocalModel? {
        all.first { $0.id == id }
    }
}

enum ProjectorCatalog {
    /// Qwen3.5 GGUF text weights need the matching mmproj vision projector.
    static func info(for model: LocalModel) -> (remoteName: String, bytes: Int64)? {
        switch model.repository {
        case "unsloth/Qwen3.5-9B-GGUF":
            return ("mmproj-F16.gguf", 918_166_080)
        case "unsloth/Qwen3.5-4B-GGUF":
            return ("mmproj-F16.gguf", 672_423_616)
        case "unsloth/Qwen3.5-0.8B-GGUF":
            return ("mmproj-F16.gguf", 204_987_232)
        default:
            return nil
        }
    }
}

extension LocalModel {
    var projectorInfo: (remoteName: String, bytes: Int64)? {
        ProjectorCatalog.info(for: self)
    }

    var hasProjector: Bool {
        projectorInfo != nil
    }

    var projectorLocalName: String {
        repository.replacingOccurrences(of: "/", with: "_") + "-mmproj-F16.gguf"
    }

    var projectorSizeText: String {
        guard let info = projectorInfo else { return "—" }
        return ByteCountFormatter.string(fromByteCount: info.bytes, countStyle: .file)
    }

    var projectorURL: URL? {
        guard hasProjector else { return nil }
        return ModelStore.projectorURL(for: self)
    }
}

enum SystemPromptMode: String, Codable {
    case auto
    case custom
}

struct AppSettings: Codable, Equatable {
    static let legacySystemPrompt = "你是 CoreLLM，一个完全运行在 iPhone 本地的助手。回答准确、直接、有条理；不确定时明确说明。默认使用简体中文。"

    var systemPrompt: String = AppSettings.legacySystemPrompt
    var systemPromptMode: String? = nil
    var contextSize: Int = 8192
    var kvType: String = "q8_0"
    var flashAttention: Bool = true
    var thinking: Bool = true
    var temperature: Double = 0.6
    var topP: Double = 0.9
    var topK: Int = 20
    var minP: Double = 0.05
    var repeatPenalty: Double = 1.05
    var maxTokens: Int = 4096
    var gpuLayers: Int = -1
    var threads: Int = 2
    var useSystemModel: Bool = false
    var keepScreenAwake: Bool = true
    var haptics: Bool = true
    var selectedModelID: String? = nil
    var webAccessEnabled: Bool = false
    var skillsInChat: Bool = false
    var agentAllowDelete: Bool = false
    /// 画中画悬浮窗后台运行（可选存储，兼容旧设置 JSON）。
    var backgroundPiPEnabled: Bool? = true
    /// 外观模式：auto（跟随系统）/ light（普通模式·白色背景）/ dark（暗黑模式·黑色背景）。
    var colorSchemeMode: String? = nil
    /// 默认完整展开思考过程与工具步骤（可选存储，兼容旧设置 JSON；默认 true）。
    var alwaysExpandThinking: Bool? = true
    /// Agent / 编译任务结束后自动清理 /tmp 中间缓存文件（默认 true）。
    var autoCleanTempFiles: Bool? = true

    static let contextChoices = [2048, 4096, 8192, 16384]
    static let kvChoices = ["f16", "q8_0", "q4_0"]

    var resolvedPromptMode: SystemPromptMode {
        if let raw = systemPromptMode, let mode = SystemPromptMode(rawValue: raw) {
            return mode
        }
        let trimmed = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || systemPrompt == Self.legacySystemPrompt {
            return .auto
        }
        return .custom
    }
}
