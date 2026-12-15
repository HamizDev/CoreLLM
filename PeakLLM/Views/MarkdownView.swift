import SwiftUI
import Foundation
import UIKit

// MARK: - Public entry

struct MarkdownText: View {
    let text: String
    private let blocks: [MarkdownBlock]

    init(text: String) {
        self.text = text
        self.blocks = MarkdownParser.parseCached(text)
    }

    var body: some View {
        MarkdownBlocksView(blocks: blocks)
    }
}

/// 整段回答的选择复制视图：单个 UITextView 支持跨段落/跨列表任意选择片段，
/// 长按或双击选择后使用系统菜单「拷贝」，不会像块级 Markdown 那样只能逐块选择。
struct SelectableAnswerTextView: UIViewRepresentable {
    let text: String
    var color: Color = Theme.textPrimary

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        view.textContainer.lineFragmentPadding = 0
        view.font = UIFont.systemFont(ofSize: 15, weight: .regular)
        view.textColor = UIColor(color)
        view.tintColor = UIColor(Theme.mint)
        view.adjustsFontForContentSizeCategory = true
        view.dataDetectorTypes = []
        view.setContentCompressionResistancePriority(.required, for: .vertical)
        view.text = text
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.text != text {
            view.text = text
        }
        view.textColor = UIColor(color)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? max(200, UIScreen.main.bounds.width - 48)
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(44, ceil(size.height)))
    }
}

extension MarkdownText {
    /// 转为适合「选择复制」的纯文本：保留段落/列表/表格/代码结构，去掉 Markdown 标记。
    static func plainText(_ source: String) -> String {
        plainBlocks(MarkdownParser.parse(source)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripInline(_ text: String) -> String {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        if let attributed = try? AttributedString(markdown: text, options: options) {
            return String(attributed.characters)
        }
        return text
    }

    private static func plainBlocks(_ blocks: [MarkdownBlock]) -> String {
        var lines: [String] = []
        for block in blocks {
            switch block {
            case .heading(_, let text):
                lines.append(stripInline(text))
            case .paragraph(let text):
                lines.append(stripInline(text))
            case .code(_, let body):
                lines.append(body)
            case .quote(let inner):
                let text = plainBlocks(inner)
                if !text.isEmpty {
                    lines.append(text.components(separatedBy: "\n").map { "  " + $0 }.joined(separator: "\n"))
                }
            case .list(let items):
                var itemLines: [String] = []
                for item in items {
                    let indent = String(repeating: "  ", count: max(0, item.level))
                    let marker: String
                    if let checked = item.checked {
                        marker = checked ? "[x] " : "[ ] "
                    } else if item.ordered {
                        marker = item.marker + " "
                    } else {
                        marker = "• "
                    }
                    itemLines.append(indent + marker + stripInline(item.text))
                }
                lines.append(itemLines.joined(separator: "\n"))
            case .table(let table):
                var tableLines: [String] = [table.headers.map(stripInline).joined(separator: "  |  ")]
                for row in table.rows {
                    tableLines.append(row.map(stripInline).joined(separator: "  |  "))
                }
                lines.append(tableLines.joined(separator: "\n"))
            case .divider:
                lines.append("────────")
            case .image(let alt, let url):
                let text = stripInline(alt)
                if !text.isEmpty {
                    lines.append(text + "（" + url.absoluteString + "）")
                } else {
                    lines.append(url.absoluteString)
                }
            }
        }
        return lines.joined(separator: "\n\n")
    }
}

// MARK: - Blocks

private indirect enum MarkdownBlock {
    case heading(level: Int, text: String)
    case paragraph(String)
    case code(language: String, body: String)
    case quote([MarkdownBlock])
    case list([MarkdownListItem])
    case table(MarkdownTable)
    case divider
    case image(alt: String, url: URL)
}

private struct MarkdownListItem {
    var level: Int
    var marker: String
    var ordered: Bool
    var checked: Bool?
    var text: String
}

private enum MarkdownAlignment {
    case leading, center, trailing

    var alignment: Alignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var textAlignment: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

private struct MarkdownTable {
    var headers: [String]
    var alignments: [MarkdownAlignment]
    var rows: [[String]]
}

// MARK: - Parse / Highlight caches（避免历史消息重复解析与着色）

private final class MarkdownBlocksBox {
    let blocks: [MarkdownBlock]
    init(_ blocks: [MarkdownBlock]) { self.blocks = blocks }
}

private let markdownBlocksCache: NSCache<NSString, MarkdownBlocksBox> = {
    let cache = NSCache<NSString, MarkdownBlocksBox>()
    cache.countLimit = 256
    return cache
}()

private extension MarkdownParser {
    static func parseCached(_ text: String) -> [MarkdownBlock] {
        let key = text as NSString
        if let hit = markdownBlocksCache.object(forKey: key) { return hit.blocks }
        let blocks = parse(text)
        markdownBlocksCache.setObject(MarkdownBlocksBox(blocks), forKey: key)
        return blocks
    }
}

private final class HighlightBox {
    let value: AttributedString
    init(_ value: AttributedString) { self.value = value }
}

private let syntaxHighlightCache: NSCache<NSString, HighlightBox> = {
    let cache = NSCache<NSString, HighlightBox>()
    cache.countLimit = 128
    return cache
}()

private extension SyntaxHighlighter {
    static func highlightCached(_ code: String, language: String) -> AttributedString {
        let key = (language + "|" + String(code.hashValue) + "|" + String(code.count)) as NSString
        // 使用完整文本避免 hash 碰撞
        let exactKey = (language + "\u{1F}" + code) as NSString
        if let hit = syntaxHighlightCache.object(forKey: exactKey) { return hit.value }
        let value = highlight(code, language: language)
        syntaxHighlightCache.setObject(HighlightBox(value), forKey: exactKey)
        _ = key
        return value
    }
}

// MARK: - Rendering

private struct MarkdownBlocksView: View {
    let blocks: [MarkdownBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                MarkdownBlockView(block: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .heading(let level, let text):
            InlineMarkdownText(text: text,
                               size: headingSize(level),
                               weight: level <= 2 ? .bold : .semibold,
                               color: level <= 2 ? Theme.textPrimary : Theme.textPrimary)
                .padding(.top, level <= 2 ? 6 : 2)

        case .paragraph(let text):
            InlineMarkdownText(text: text)

        case .code(let language, let body):
            CodeBlockView(language: language, code: body)

        case .quote(let blocks):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Theme.mint.opacity(0.55))
                    .frame(width: 3)
                MarkdownBlocksView(blocks: blocks)
                    .padding(.vertical, 2)
            }
            .padding(.leading, 2)

        case .list(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 7) {
                        listMarker(item)
                            .frame(width: 18, alignment: .trailing)
                            .padding(.top, item.checked == nil ? (item.ordered ? 1 : 6) : 2)
                        InlineMarkdownText(text: item.text, size: 15)
                    }
                    .padding(.leading, CGFloat(item.level) * 16)
                }
            }

        case .table(let table):
            MarkdownTableView(table: table)

        case .divider:
            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)
                .padding(.vertical, 3)

        case .image(let alt, let url):
            MarkdownImageView(alt: alt, url: url)
        }
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 22
        case 2: return 19
        case 3: return 17
        case 4: return 15.5
        default: return 14.5
        }
    }

    @ViewBuilder
    private func listMarker(_ item: MarkdownListItem) -> some View {
        if let checked = item.checked {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(checked ? Theme.mint : Theme.textTertiary)
        } else if item.ordered {
            Text(item.marker)
                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.textTertiary)
        } else {
            Circle()
                .fill(Theme.mint.opacity(item.level == 0 ? 0.85 : 0.55))
                .frame(width: item.level == 0 ? 4.5 : 3.5,
                       height: item.level == 0 ? 4.5 : 3.5)
        }
    }
}

private struct InlineMarkdownText: View {
    let text: String
    var size: CGFloat = 15.5
    var weight: Font.Weight = .regular
    var color: Color = Theme.textPrimary

    var body: some View {
        Text(MarkdownInline.attributed(text, size: size, weight: weight, color: color))
            .lineSpacing(4)
            .foregroundStyle(color)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private final class InlineAttributedBox {
    let value: AttributedString
    init(_ value: AttributedString) { self.value = value }
}

private let inlineMarkdownCache: NSCache<NSString, InlineAttributedBox> = {
    let cache = NSCache<NSString, InlineAttributedBox>()
    cache.countLimit = 512
    return cache
}()

private enum MarkdownInline {
    static func attributed(_ source: String,
                           size: CGFloat,
                           weight: Font.Weight = .regular,
                           color: Color = Theme.textPrimary) -> AttributedString {
        let weightKey: String
        switch weight {
        case .semibold: weightKey = "semi"
        case .bold: weightKey = "bold"
        case .medium: weightKey = "med"
        default: weightKey = "reg"
        }
        let colorKey = String(describing: color)
        let cacheKey = "\(size)|\(weightKey)|\(colorKey)|" + source
        if let hit = inlineMarkdownCache.object(forKey: cacheKey as NSString) { return hit.value }
        let value = build(source, size: size, weight: weight, color: color)
        inlineMarkdownCache.setObject(InlineAttributedBox(value), forKey: cacheKey as NSString)
        return value
    }

    private static func build(_ source: String,
                              size: CGFloat,
                              weight: Font.Weight,
                              color: Color) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        var attributed = (try? AttributedString(markdown: source, options: options))
            ?? AttributedString(source)

        attributed.font = .system(size: size, weight: weight)
        attributed.foregroundColor = color

        for run in attributed.runs {
            let range = run.range
            let intent = run.inlinePresentationIntent ?? []
            var runFont = Font.system(size: size, weight: weight)
            var runColor = color
            var background: Color?

            if intent.contains(.code) {
                runFont = .system(size: max(11.5, size - 2), weight: .regular, design: .monospaced)
                runColor = Theme.amber
                background = Theme.dynamicWhite(0.075)
            } else {
                if intent.contains(.stronglyEmphasized) {
                    runFont = runFont.weight(.semibold)
                }
                if intent.contains(.emphasized) {
                    runFont = runFont.italic()
                }
            }

            if let link = run.link, !link.absoluteString.isEmpty {
                runColor = Theme.cyan
            }

            attributed[range].font = runFont
            attributed[range].foregroundColor = runColor
            if let background {
                attributed[range].backgroundColor = background
            }
        }
        return attributed
    }
}

// MARK: - Table

private struct MarkdownTableView: View {
    let table: MarkdownTable
    private let widths: [CGFloat]

    init(table: MarkdownTable) {
        self.table = table
        var widths: [CGFloat] = []
        for column in table.headers.indices {
            var maxLength = table.headers[column].count
            for row in table.rows where column < row.count {
                maxLength = max(maxLength, row[column].count)
            }
            widths.append(min(210, max(76, CGFloat(maxLength) * 7.0 + 18)))
        }
        self.widths = widths
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                row(table.headers, header: true, index: -1)
                ForEach(Array(table.rows.enumerated()), id: \.offset) { index, values in
                    row(values, header: false, index: index)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
        }
    }

    private func row(_ values: [String], header: Bool, index: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(table.headers.indices, id: \.self) { column in
                let value = column < values.count ? values[column] : ""
                let alignment = column < table.alignments.count ? table.alignments[column] : .leading
                Text(MarkdownInline.attributed(value,
                                               size: 12.5,
                                               weight: header ? .semibold : .regular,
                                               color: header ? Theme.mint : Theme.textPrimary))
                    .textSelection(.enabled)
                    .multilineTextAlignment(alignment.textAlignment)
                    .frame(width: column < widths.count ? widths[column] : 100,
                           alignment: alignment.alignment)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .overlay(alignment: .trailing) {
                        if column < table.headers.count - 1 {
                            Rectangle().fill(Theme.hairline).frame(width: 1)
                        }
                    }
            }
        }
        .background(header ? Theme.mint.opacity(0.07)
                    : (index.isMultiple(of: 2) ? Theme.dynamicWhite(0.018) : Color.clear))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
    }
}

// MARK: - Image

private struct MarkdownImageView: View {
    let alt: String
    let url: URL
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .empty:
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.dynamicWhite(0.04))
                        .frame(height: 150)
                        .overlay(ProgressView().tint(Theme.mint))
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 320)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Theme.hairline, lineWidth: 1)
                        )
                case .failure:
                    HStack(spacing: 7) {
                        Image(systemName: "photo.badge.exclamationmark")
                        Text(url.absoluteString).lineLimit(2)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicWhite(0.03)))
                @unknown default:
                    EmptyView()
                }
            }
            if !alt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(alt)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { openURL(url) }
    }
}

// MARK: - Code block

private struct CodeBlockView: View {
    let language: String
    let code: String
    private let highlighted: AttributedString
    @State private var copied = false
    @State private var wrap = false

    init(language: String, code: String) {
        self.language = language
        self.code = code
        self.highlighted = SyntaxHighlighter.highlightCached(code, language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle().fill(Theme.cyan.opacity(0.75)).frame(width: 5, height: 5)
                    Text(language.isEmpty ? "code" : language.lowercased())
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Button {
                    wrap.toggle()
                } label: {
                    Image(systemName: wrap ? "arrow.left.and.right" : "text.alignleft")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(wrap ? Theme.mint : Theme.textTertiary)
                }
                .buttonStyle(.plain)
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                    Task {
                        try? await Task.sleep(nanoseconds: 1_300_000_000)
                        copied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        Text(L10n.t(copied ? "已复制" : "复制"))
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(copied ? Theme.mint : Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Theme.dynamicWhite(0.025))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }

            if wrap {
                Text(highlighted)
                    .font(.system(size: 12.5, design: .monospaced))
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(highlighted)
                        .font(.system(size: 12.5, design: .monospaced))
                        .lineSpacing(2)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(12)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Theme.dynamicBlack(0.34))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(Theme.hairline, lineWidth: 1))
        )
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

// MARK: - Parser

private enum MarkdownParser {
    static func parse(_ source: String) -> [MarkdownBlock] {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: #"(?i)</?(answer|final_answer)>"#, with: "", options: .regularExpression)
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var index = 0

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                index += 1
                continue
            }

            if index + 1 < lines.count, let level = setextLevel(lines[index + 1]) {
                blocks.append(.heading(level: level, text: trimmed))
                index += 2
                continue
            }

            if let fence = fenceInfo(trimmed) {
                var body: [String] = []
                index += 1
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    if isClosingFence(candidate, marker: fence.marker) {
                        index += 1
                        break
                    }
                    body.append(lines[index])
                    index += 1
                }
                let bodyText = body.joined(separator: "\n")
                let transparentLanguages: Set<String> = ["answer", "final", "final_answer", "response", "reply"]
                if transparentLanguages.contains(fence.language.lowercased()) {
                    blocks.append(contentsOf: parse(bodyText))
                } else {
                    blocks.append(.code(language: fence.language, body: bodyText))
                }
                continue
            }

            if let heading = headingInfo(trimmed) {
                blocks.append(.heading(level: heading.level,
                                       text: heading.text))
                index += 1
                continue
            }

            if isDivider(trimmed) {
                blocks.append(.divider)
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    var content = candidate.dropFirst()
                    if content.first == " " { content = content.dropFirst() }
                    quoteLines.append(String(content))
                    index += 1
                }
                blocks.append(.quote(parse(quoteLines.joined(separator: "\n"))))
                continue
            }

            if let image = imageInfo(trimmed) {
                blocks.append(.image(alt: image.alt, url: image.url))
                index += 1
                continue
            }

            if index + 1 < lines.count,
               let alignments = tableDelimiter(lines[index + 1]),
               trimmed.contains("|") {
                let headers = splitTableRow(trimmed)
                if headers.count == alignments.count {
                    var rows: [[String]] = []
                    index += 2
                    while index < lines.count {
                        let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                        if candidate.isEmpty || !candidate.contains("|") { break }
                        var cells = splitTableRow(candidate)
                        if cells.count < headers.count {
                            cells.append(contentsOf: Array(repeating: "", count: headers.count - cells.count))
                        } else if cells.count > headers.count {
                            cells = Array(cells.prefix(headers.count))
                        }
                        rows.append(cells)
                        index += 1
                    }
                    blocks.append(.table(MarkdownTable(headers: headers,
                                                       alignments: alignments,
                                                       rows: rows)))
                    continue
                }
            }

            if listMatch(line) != nil {
                var items: [MarkdownListItem] = []
                while index < lines.count {
                    let candidate = lines[index]
                    if candidate.trimmingCharacters(in: .whitespaces).isEmpty { break }
                    if let item = listMatch(candidate) {
                        items.append(MarkdownListItem(level: min(4, item.indent / 2),
                                                      marker: item.marker,
                                                      ordered: item.ordered,
                                                      checked: item.checked,
                                                      text: item.content))
                        index += 1
                        continue
                    }

                    let leading = leadingWidth(candidate)
                    if leading > 0, var last = items.popLast() {
                        let continuation = candidate.trimmingCharacters(in: .whitespaces)
                        last.text += last.text.isEmpty ? continuation : "\n" + continuation
                        items.append(last)
                        index += 1
                        continue
                    }
                    break
                }
                if !items.isEmpty {
                    blocks.append(.list(items))
                }
                continue
            }

            var paragraphLines: [String] = []
            while index < lines.count {
                let candidate = lines[index]
                let candidateTrimmed = candidate.trimmingCharacters(in: .whitespaces)
                if candidateTrimmed.isEmpty { break }
                if !paragraphLines.isEmpty, isBlockStart(lines, at: index) { break }
                paragraphLines.append(candidate)
                index += 1
            }
            let paragraph = joinParagraph(paragraphLines)
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph))
            }
            if paragraphLines.isEmpty {
                index += 1
            }
        }

        return blocks
    }

    private static func paragraphLines(_ lines: [String], from index: Int) -> ([String], Int) {
        var result: [String] = []
        var cursor = index
        while cursor < lines.count {
            let candidate = lines[cursor]
            if candidate.trimmingCharacters(in: .whitespaces).isEmpty { break }
            if !result.isEmpty, isBlockStart(lines, at: cursor) { break }
            result.append(candidate)
            cursor += 1
        }
        return (result, cursor)
    }

    private static func joinParagraph(_ lines: [String]) -> String {
        guard !lines.isEmpty else { return "" }
        var result = lines[0].trimmingCharacters(in: .whitespaces)
        for index in 1..<lines.count {
            let previous = lines[index - 1]
            let value = lines[index].trimmingCharacters(in: .whitespaces)
            if previous.hasSuffix("  ") || previous.hasSuffix("\\") {
                result += "\n" + value
            } else {
                result += " " + value
            }
        }
        return result
    }

    private static func isBlockStart(_ lines: [String], at index: Int) -> Bool {
        let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return true }
        if fenceInfo(trimmed) != nil { return true }
        if headingInfo(trimmed) != nil { return true }
        if isDivider(trimmed) { return true }
        if trimmed.hasPrefix(">") { return true }
        if imageInfo(trimmed) != nil { return true }
        if listMatch(lines[index]) != nil { return true }
        if index + 1 < lines.count,
           trimmed.contains("|"),
           tableDelimiter(lines[index + 1]) != nil { return true }
        return false
    }

    // MARK: Fences

    private static func fenceInfo(_ line: String) -> (marker: String, language: String)? {
        guard let first = line.first, first == "`" || first == "~" else { return nil }
        var count = 0
        for character in line {
            if character == first { count += 1 } else { break }
        }
        guard count >= 3 else { return nil }
        let rest = String(line.dropFirst(count)).trimmingCharacters(in: .whitespaces)
        let language = rest.split(whereSeparator: { $0 == " " || $0 == "\t" })
            .first.map(String.init) ?? ""
        return (String(repeating: String(first), count: count), language)
    }

    private static func isClosingFence(_ line: String, marker: String) -> Bool {
        guard let first = marker.first else { return false }
        var count = 0
        for character in line {
            if character == first { count += 1 } else { break }
        }
        return count >= marker.count
    }

    // MARK: Headings / dividers

    private static func headingInfo(_ line: String) -> (level: Int, text: String)? {
        var level = 0
        for character in line {
            if character == "#" { level += 1 } else { break }
        }
        guard level >= 1, level <= 6 else { return nil }
        let remainder = line.dropFirst(level)
        guard remainder.isEmpty || remainder.first == " " || remainder.first == "\t" else {
            return nil
        }
        var text = remainder.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("#") {
            text = String(text.dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return (level, text)
    }

    private static func setextLevel(_ line: String) -> Int? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else { return nil }
        if trimmed.allSatisfy({ $0 == "=" }) { return 1 }
        if trimmed.allSatisfy({ $0 == "-" }) { return 2 }
        return nil
    }

    private static func isDivider(_ line: String) -> Bool {
        let compact = line.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else {
            return false
        }
        return compact.allSatisfy { $0 == first }
    }

    private static func imageInfo(_ line: String) -> (alt: String, url: URL)? {
        guard line.hasPrefix("!["),
              let closingBracket = line.firstIndex(of: "]"),
              line.index(after: closingBracket) < line.endIndex,
              line[line.index(after: closingBracket)] == "(",
              line.hasSuffix(")") else { return nil }
        let alt = String(line[line.index(line.startIndex, offsetBy: 2)..<closingBracket])
        let urlStart = line.index(closingBracket, offsetBy: 2)
        var raw = String(line[urlStart..<line.index(before: line.endIndex)])
        raw = raw.trimmingCharacters(in: .whitespaces)
        if let titleStart = raw.firstIndex(of: " ") {
            raw = String(raw[..<titleStart])
        }
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return (alt, url)
    }

    // MARK: Lists

    private struct ListMatch {
        var indent: Int
        var marker: String
        var ordered: Bool
        var content: String
        var checked: Bool?
    }

    private static func listMatch(_ line: String) -> ListMatch? {
        let indent = leadingWidth(line)
        var rest = line.dropFirst(indent)
        guard !rest.isEmpty else { return nil }

        var ordered = false
        var marker = ""
        var content = ""

        if let first = rest.first, "-*+".contains(first) {
            marker = String(first)
            rest = rest.dropFirst()
        } else {
            var digits = ""
            while let first = rest.first, first.isNumber {
                digits.append(first)
                rest = rest.dropFirst()
            }
            guard !digits.isEmpty, let separator = rest.first,
                  separator == "." || separator == ")" else { return nil }
            marker = digits + String(separator)
            ordered = true
            rest = rest.dropFirst()
        }

        guard rest.first == " " || rest.first == "\t" else { return nil }
        content = rest.dropFirst().trimmingCharacters(in: .whitespaces)

        var checked: Bool?
        if content.hasPrefix("[ ] ") {
            checked = false
            content = String(content.dropFirst(4))
        } else if content.hasPrefix("[x] ") || content.hasPrefix("[X] ") {
            checked = true
            content = String(content.dropFirst(4))
        }

        return ListMatch(indent: indent,
                         marker: marker,
                         ordered: ordered,
                         content: content,
                         checked: checked)
    }

    private static func leadingWidth(_ line: String) -> Int {
        var width = 0
        for character in line {
            if character == " " { width += 1 }
            else if character == "\t" { width += 2 }
            else { break }
        }
        return width
    }

    // MARK: Tables

    private static func tableDelimiter(_ line: String) -> [MarkdownAlignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }
        let cells = splitTableRow(trimmed)
        guard !cells.isEmpty else { return nil }
        var alignments: [MarkdownAlignment] = []
        for cell in cells {
            let value = cell.replacingOccurrences(of: " ", with: "")
            guard !value.isEmpty,
                  value.allSatisfy({ $0 == "-" || $0 == ":" }),
                  value.filter({ $0 == "-" }).count >= 3 else { return nil }
            let left = value.hasPrefix(":")
            let right = value.hasSuffix(":")
            alignments.append(left && right ? .center : right ? .trailing : .leading)
        }
        return alignments
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var value = line.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("|") { value.removeFirst() }
        if value.hasSuffix("|") { value.removeLast() }

        var result: [String] = []
        var current = ""
        var inCode = false
        var escaped = false
        for character in value {
            if escaped {
                current.append(character)
                escaped = false
                continue
            }
            if character == "\\" {
                escaped = true
                continue
            }
            if character == "`" {
                inCode.toggle()
                current.append(character)
                continue
            }
            if character == "|" && !inCode {
                result.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                continue
            }
            current.append(character)
        }
        result.append(current.trimmingCharacters(in: .whitespaces))
        return result
    }
}

// MARK: - Syntax highlighting

private enum SyntaxHighlighter {
    private enum Palette {
        static let keyword = Theme.mint
        static let type = Theme.cyan
        static let string = Theme.dynamic(light: UIColor(red: 0.04, green: 0.46, blue: 0.18, alpha: 1),
                                          dark: UIColor(red: 0.65, green: 0.88, blue: 0.62, alpha: 1))
        static let number = Theme.amber
        static let comment = Theme.textTertiary
        static let function = Theme.dynamic(light: UIColor(red: 0.06, green: 0.30, blue: 0.72, alpha: 1),
                                            dark: UIColor(red: 0.55, green: 0.78, blue: 0.98, alpha: 1))
        static let property = Theme.dynamic(light: UIColor(red: 0.42, green: 0.18, blue: 0.68, alpha: 1),
                                            dark: UIColor(red: 0.78, green: 0.72, blue: 0.98, alpha: 1))
        static let punctuation = Theme.textSecondary
        static let plain = Theme.textPrimary
        static let addition = Theme.mint
        static let deletion = Theme.red
        static let hunk = Theme.cyan
    }

    static func highlight(_ code: String, language: String) -> AttributedString {
        if code.count > 40_000 {
            var plain = AttributedString(code)
            plain.font = .system(size: 12.5, design: .monospaced)
            plain.foregroundColor = Palette.plain
            return plain
        }
        let language = normalized(language)
        if language == "diff" || language == "patch" {
            return highlightDiff(code)
        }
        if language == "html" || language == "xml" {
            return highlightMarkup(code)
        }
        if language == "markdown" || language == "md" {
            return highlightMarkdown(code)
        }

        let spec = specification(for: language)
        let characters = Array(code)
        var result = AttributedString()
        var index = 0

        func append(_ text: String,
                    _ color: Color,
                    weight: Font.Weight = .regular,
                    italic: Bool = false) {
            guard !text.isEmpty else { return }
            var piece = AttributedString(text)
            var font = Font.system(size: 12.5, weight: weight, design: .monospaced)
            if italic { font = font.italic() }
            piece.font = font
            piece.foregroundColor = color
            result += piece
        }

        func matches(_ token: String, at position: Int) -> Bool {
            let token = Array(token)
            guard position + token.count <= characters.count else { return false }
            for offset in token.indices where characters[position + offset] != token[offset] {
                return false
            }
            return true
        }

        while index < characters.count {
            let character = characters[index]

            if character == "\n" {
                append("\n", Palette.plain)
                index += 1
                continue
            }

            if let token = spec.lineComments.first(where: { matches($0, at: index) }) {
                var end = index
                while end < characters.count && characters[end] != "\n" { end += 1 }
                append(String(characters[index..<end]), Palette.comment, italic: true)
                index = end
                continue
            }

            if let pair = spec.blockComments.first(where: { matches($0.open, at: index) }) {
                var end = index + pair.open.count
                while end < characters.count && !matches(pair.close, at: end) { end += 1 }
                if end < characters.count { end += pair.close.count }
                append(String(characters[index..<min(end, characters.count)]),
                       Palette.comment, italic: true)
                index = min(end, characters.count)
                continue
            }

            if spec.stringQuotes.contains(character) {
                let quote = character
                let triple = index + 2 < characters.count
                    && characters[index + 1] == quote
                    && characters[index + 2] == quote
                var end = index + (triple ? 3 : 1)
                var escaped = false
                while end < characters.count {
                    let current = characters[end]
                    if escaped {
                        escaped = false
                    } else if current == "\\" {
                        escaped = true
                    } else if triple && end + 2 < characters.count
                                && characters[end] == quote
                                && characters[end + 1] == quote
                                && characters[end + 2] == quote {
                        end += 3
                        break
                    } else if !triple && current == quote {
                        end += 1
                        break
                    } else if !triple && current == "\n" {
                        break
                    }
                    end += 1
                }
                append(String(characters[index..<end]), Palette.string)
                index = end
                continue
            }

            if character.isNumber {
                var end = index + 1
                while end < characters.count {
                    let current = characters[end]
                    if current.isLetter || current.isNumber || current == "." || current == "_" {
                        end += 1
                    } else {
                        break
                    }
                }
                append(String(characters[index..<end]), Palette.number)
                index = end
                continue
            }

            if character.isLetter || character == "_" || character == "$" || character == "@" {
                var end = index + 1
                while end < characters.count {
                    let current = characters[end]
                    if current.isLetter || current.isNumber || current == "_" || current == "$" {
                        end += 1
                    } else {
                        break
                    }
                }
                let word = String(characters[index..<end])
                let lookup = spec.caseInsensitive ? word.lowercased() : word
                let keywordSet = spec.keywords
                let typeSet = spec.types

                if keywordSet.contains(lookup) {
                    append(word, Palette.keyword, weight: .semibold)
                } else if typeSet.contains(lookup) {
                    append(word, Palette.type)
                } else {
                    var lookahead = end
                    while lookahead < characters.count && characters[lookahead] == " " { lookahead += 1 }
                    let isCall = lookahead < characters.count && characters[lookahead] == "("
                    let isProperty = spec.propertyColon
                        && lookahead < characters.count && characters[lookahead] == ":"
                    if isCall {
                        append(word, Palette.function)
                    } else if isProperty {
                        append(word, Palette.property)
                    } else if let first = word.first, first.isUppercase {
                        append(word, Palette.type)
                    } else {
                        append(word, Palette.plain)
                    }
                }
                index = end
                continue
            }

            if "\"'`".contains(character) {
                append(String(character), Palette.string)
            } else if "{}[]()<>=+-*/%!&|^~?:;,.\\".contains(character) {
                append(String(character), Palette.punctuation)
            } else {
                append(String(character), Palette.plain)
            }
            index += 1
        }

        return result
    }

    private static func normalized(_ raw: String) -> String {
        let value = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        switch value {
        case "js", "javascript", "jsx", "node": return "javascript"
        case "ts", "typescript", "tsx": return "typescript"
        case "py", "python3": return "python"
        case "sh", "bash", "zsh", "shell", "console": return "shell"
        case "objc", "objective-c", "objectivec", "m": return "objc"
        case "c++", "cc", "cxx", "hpp": return "cpp"
        case "html", "htm", "xhtml", "svgn": return "html"
        case "yml": return "yaml"
        case "md", "markdown": return "markdown"
        case "patch", "diff": return "diff"
        case "rs": return "rust"
        case "kt", "kts": return "kotlin"
        case "rb": return "ruby"
        case "golang": return "go"
        default: return value
        }
    }

    private struct Spec {
        var keywords: Set<String>
        var types: Set<String>
        var lineComments: [String]
        var blockComments: [(open: String, close: String)]
        var stringQuotes: Set<Character>
        var caseInsensitive = false
        var propertyColon = false
    }

    private static func specification(for language: String) -> Spec {
        let swiftKeywords: Set<String> = [
            "let", "var", "func", "class", "struct", "enum", "protocol", "extension", "import",
            "return", "if", "else", "guard", "switch", "case", "default", "for", "while", "repeat",
            "break", "continue", "throw", "throws", "try", "catch", "defer", "do", "in", "where",
            "as", "is", "self", "super", "init", "deinit", "nil", "true", "false", "public",
            "private", "fileprivate", "internal", "open", "static", "final", "override", "mutating",
            "nonmutating", "lazy", "weak", "unowned", "async", "await", "actor", "some", "any"
        ]
        let pythonKeywords: Set<String> = [
            "def", "class", "return", "if", "elif", "else", "for", "while", "break", "continue",
            "import", "from", "as", "try", "except", "finally", "raise", "with", "yield", "lambda",
            "pass", "and", "or", "not", "in", "is", "None", "True", "False", "async", "await",
            "global", "nonlocal", "assert", "del"
        ]
        let jsKeywords: Set<String> = [
            "const", "let", "var", "function", "return", "if", "else", "for", "while", "do",
            "switch", "case", "break", "continue", "class", "extends", "new", "this", "super",
            "import", "export", "from", "default", "try", "catch", "finally", "throw", "async",
            "await", "yield", "typeof", "instanceof", "in", "of", "delete", "void", "null",
            "undefined", "true", "false", "interface", "type", "enum", "implements", "namespace"
        ]
        let javaKeywords: Set<String> = [
            "public", "private", "protected", "class", "interface", "enum", "extends", "implements",
            "static", "final", "void", "int", "long", "double", "float", "boolean", "char", "byte",
            "short", "new", "return", "if", "else", "for", "while", "do", "switch", "case", "break",
            "continue", "try", "catch", "finally", "throw", "throws", "import", "package", "this",
            "super", "null", "true", "false", "abstract", "synchronized", "volatile", "transient"
        ]
        let cKeywords: Set<String> = [
            "auto", "break", "case", "const", "continue", "default", "do", "else", "enum", "extern",
            "for", "goto", "if", "inline", "register", "restrict", "return", "sizeof", "static",
            "struct", "switch", "typedef", "union", "volatile", "while", "class", "namespace",
            "template", "public", "private", "protected", "virtual", "override", "new", "delete",
            "nullptr", "true", "false", "using", "try", "catch", "throw", "constexpr", "decltype"
        ]
        let goKeywords: Set<String> = [
            "package", "import", "func", "return", "if", "else", "for", "range", "switch", "case",
            "default", "break", "continue", "go", "defer", "select", "chan", "interface", "struct",
            "map", "type", "var", "const", "nil", "true", "false", "fallthrough", "goto"
        ]
        let rustKeywords: Set<String> = [
            "fn", "let", "mut", "const", "static", "struct", "enum", "trait", "impl", "for", "while",
            "loop", "if", "else", "match", "return", "break", "continue", "use", "mod", "pub",
            "crate", "self", "super", "where", "as", "in", "move", "ref", "async", "await", "dyn",
            "true", "false", "unsafe", "extern", "type"
        ]
        let shellKeywords: Set<String> = [
            "if", "then", "else", "elif", "fi", "for", "while", "do", "done", "case", "esac",
            "function", "in", "select", "until", "time", "export", "local", "readonly", "declare",
            "alias", "unset", "shift", "return", "break", "continue", "exit", "source", "eval",
            "exec", "set", "trap", "wait"
        ]
        let sqlKeywords: Set<String> = [
            "select", "from", "where", "insert", "into", "values", "update", "set", "delete",
            "create", "table", "alter", "drop", "index", "view", "join", "left", "right", "inner",
            "outer", "on", "group", "by", "order", "having", "limit", "offset", "union", "all",
            "distinct", "as", "and", "or", "not", "null", "is", "in", "between", "like", "case",
            "when", "then", "else", "end", "primary", "key", "foreign", "references", "default",
            "unique", "begin", "commit", "rollback", "transaction"
        ]

        switch language {
        case "swift":
            return Spec(keywords: swiftKeywords,
                        types: ["Int", "String", "Double", "Float", "Bool", "Array", "Dictionary", "Set", "Optional", "Any", "AnyObject", "Void", "Date", "URL", "Data"],
                        lineComments: ["//"], blockComments: [("/*", "*/")],
                        stringQuotes: ["\""])
        case "python":
            return Spec(keywords: pythonKeywords,
                        types: ["int", "str", "float", "bool", "list", "dict", "set", "tuple", "bytes", "object"],
                        lineComments: ["#"], blockComments: [],
                        stringQuotes: ["\"", "'"])
        case "javascript", "typescript":
            return Spec(keywords: jsKeywords,
                        types: ["String", "Number", "Boolean", "Array", "Object", "Promise", "Map", "Set", "Date", "JSON"],
                        lineComments: ["//"], blockComments: [("/*", "*/")],
                        stringQuotes: ["\"", "'", "`"])
        case "java", "kotlin":
            return Spec(keywords: javaKeywords,
                        types: ["String", "Int", "Long", "Double", "Float", "Boolean", "Char", "Byte", "Short", "List", "Map", "Set", "Any"],
                        lineComments: ["//"], blockComments: [("/*", "*/")],
                        stringQuotes: ["\"", "'"])
        case "c", "cpp", "objc":
            return Spec(keywords: cKeywords,
                        types: ["int", "char", "float", "double", "void", "bool", "size_t", "uint8_t", "int64_t", "CGFloat", "NSInteger", "NSString"],
                        lineComments: ["//"], blockComments: [("/*", "*/")],
                        stringQuotes: ["\"", "'"])
        case "go":
            return Spec(keywords: goKeywords,
                        types: ["int", "string", "bool", "byte", "rune", "float64", "float32", "error", "any"],
                        lineComments: ["//"], blockComments: [("/*", "*/")],
                        stringQuotes: ["\"", "`"])
        case "rust":
            return Spec(keywords: rustKeywords,
                        types: ["i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "f32", "f64", "bool", "char", "str", "String", "Vec", "Option", "Result"],
                        lineComments: ["//"], blockComments: [("/*", "*/")],
                        stringQuotes: ["\""])
        case "ruby":
            return Spec(keywords: ["def", "class", "module", "end", "if", "elsif", "else", "unless", "while", "until", "for", "in", "do", "begin", "rescue", "ensure", "return", "yield", "require", "include", "attr_accessor", "attr_reader", "attr_writer", "nil", "true", "false", "self", "super"],
                        types: ["String", "Integer", "Float", "Array", "Hash", "Symbol"],
                        lineComments: ["#"], blockComments: [],
                        stringQuotes: ["\"", "'"])
        case "php":
            return Spec(keywords: ["function", "class", "return", "if", "else", "elseif", "for", "foreach", "while", "do", "switch", "case", "break", "continue", "try", "catch", "finally", "throw", "new", "public", "private", "protected", "static", "const", "use", "namespace", "echo", "print", "require", "include", "null", "true", "false", "array"],
                        types: ["string", "int", "float", "bool", "array", "object", "void"],
                        lineComments: ["//", "#"], blockComments: [("/*", "*/")],
                        stringQuotes: ["\"", "'"])
        case "shell":
            return Spec(keywords: shellKeywords,
                        types: [],
                        lineComments: ["#"], blockComments: [],
                        stringQuotes: ["\"", "'"])
        case "sql":
            return Spec(keywords: sqlKeywords,
                        types: ["INT", "INTEGER", "TEXT", "VARCHAR", "CHAR", "BOOLEAN", "DATE", "TIMESTAMP", "FLOAT", "DOUBLE", "DECIMAL", "BLOB"],
                        lineComments: ["--"], blockComments: [("/*", "*/")],
                        stringQuotes: ["'", "\""], caseInsensitive: true)
        case "json":
            return Spec(keywords: ["true", "false", "null"],
                        types: [],
                        lineComments: [], blockComments: [],
                        stringQuotes: ["\""], propertyColon: true)
        case "yaml", "toml":
            return Spec(keywords: ["true", "false", "null", "yes", "no", "on", "off"],
                        types: [],
                        lineComments: ["#"], blockComments: [],
                        stringQuotes: ["\"", "'"], propertyColon: true)
        case "css", "scss":
            return Spec(keywords: ["important", "media", "supports", "keyframes", "import", "from", "to", "and", "not", "only", "screen", "print"],
                        types: [],
                        lineComments: [], blockComments: [("/*", "*/")],
                        stringQuotes: ["\"", "'"], propertyColon: true)
        default:
            return Spec(keywords: [],
                        types: [],
                        lineComments: ["//"], blockComments: [("/*", "*/")],
                        stringQuotes: ["\"", "'"])
        }
    }

    // MARK: Diff

    private static func highlightDiff(_ code: String) -> AttributedString {
        var result = AttributedString()
        let lines = code.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            var color = Palette.plain
            var weight = Font.Weight.regular
            if line.hasPrefix("+++") || line.hasPrefix("---") {
                color = Palette.punctuation
                weight = .semibold
            } else if line.hasPrefix("@@") {
                color = Palette.hunk
            } else if line.hasPrefix("+") {
                color = Palette.addition
            } else if line.hasPrefix("-") {
                color = Palette.deletion
            } else if line.hasPrefix("diff ") || line.hasPrefix("index ") {
                color = Palette.punctuation
            }
            var piece = AttributedString(line)
            piece.font = .system(size: 12.5, weight: weight, design: .monospaced)
            piece.foregroundColor = color
            result += piece
            if index < lines.count - 1 {
                var newline = AttributedString("\n")
                newline.font = .system(size: 12.5, design: .monospaced)
                result += newline
            }
        }
        return result
    }

    // MARK: Markup / Markdown

    private static func highlightMarkup(_ code: String) -> AttributedString {
        let characters = Array(code)
        var result = AttributedString()
        var index = 0

        func append(_ text: String, _ color: Color, weight: Font.Weight = .regular) {
            guard !text.isEmpty else { return }
            var piece = AttributedString(text)
            piece.font = .system(size: 12.5, weight: weight, design: .monospaced)
            piece.foregroundColor = color
            result += piece
        }

        while index < characters.count {
            if characters[index] == "<" {
                if index + 3 < characters.count,
                   String(characters[index..<min(index + 4, characters.count)]) == "<!--" {
                    var end = index + 4
                    while end + 2 < characters.count,
                          String(characters[end..<(end + 3)]) != "-->" { end += 1 }
                    end = min(characters.count, end + 3)
                    append(String(characters[index..<end]), Palette.comment)
                    index = end
                    continue
                }

                var end = index
                while end < characters.count && characters[end] != ">" { end += 1 }
                if end < characters.count { end += 1 }
                let tag = String(characters[index..<end])
                append(tag, Palette.keyword)
                index = end
                continue
            }

            if characters[index] == "\"" || characters[index] == "'" {
                let quote = characters[index]
                var end = index + 1
                var escaped = false
                while end < characters.count {
                    if escaped {
                        escaped = false
                    } else if characters[end] == "\\" {
                        escaped = true
                    } else if characters[end] == quote {
                        end += 1
                        break
                    }
                    end += 1
                }
                append(String(characters[index..<end]), Palette.string)
                index = end
                continue
            }

            append(String(characters[index]), Palette.plain)
            index += 1
        }
        return result
    }

    private static func highlightMarkdown(_ code: String) -> AttributedString {
        var result = AttributedString()
        let lines = code.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            let color: Color
            let weight: Font.Weight
            if line.hasPrefix("#") {
                color = Palette.keyword
                weight = .semibold
            } else if line.hasPrefix("```") || line.hasPrefix("~~~") {
                color = Palette.punctuation
                weight = .regular
            } else if line.hasPrefix(">") {
                color = Palette.punctuation
                weight = .regular
            } else {
                color = Palette.plain
                weight = .regular
            }
            var piece = AttributedString(line)
            piece.font = .system(size: 12.5, weight: weight, design: .monospaced)
            piece.foregroundColor = color
            result += piece
            if index < lines.count - 1 {
                var newline = AttributedString("\n")
                newline.font = .system(size: 12.5, design: .monospaced)
                result += newline
            }
        }
        return result
    }
}
