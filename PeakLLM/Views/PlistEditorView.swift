import SwiftUI
import UIKit

// MARK: - 属性表编辑器

struct PlistEditorView: View {
    let entry: WorkspaceEntry
    let onClose: () -> Void
    @Environment(AppState.self) private var app

    @State private var root: PlistValue?
    @State private var isBinary = false
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var modified = false
    @State private var saving = false
    @State private var expanded: Set<String> = []
    @State private var editing: PlistEditTarget?
    @State private var adding: PlistAddTarget?

    private var canWrite: Bool { app.workspace.canWrite }

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            if loading {
                ProgressView().tint(Theme.mint)
            } else if let errorMessage {
                ViewerMessageView(icon: "list.bullet.rectangle",
                                  title: "无法解析属性表",
                                  detail: errorMessage)
            } else if let root {
                VStack(spacing: 0) {
                    headerBar(root: root)
                    if let statusMessage {
                        Text(L10n.t(statusMessage))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.amber)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 5)
                            .background(Theme.dynamicWhite(0.03))
                    }
                    if root.isContainer, root.childCount == 0 { rootEmptyHint }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(PlistCodec.flatten(root, expanded: expanded)) { row in
                                rowView(row)
                                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 14 + CGFloat(row.depth) * 16)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .background(Theme.dynamicBlack(0.16))
                    footerBar(root: root)
                }
            }
        }
        .viewerChrome(title: entry.name, onClose: onClose)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if modified && canWrite {
                    Button(L10n.t(saving ? "保存中…" : "保存")) { save() }
                        .foregroundStyle(Theme.mint)
                        .disabled(saving)
                }
            }
        }
        .task { load() }
        .sheet(item: $editing) { target in
            PlistValueEditorSheet(
                target: target,
                existingKeys: existingSiblingKeys(excluding: target),
                onSave: { newKey, newValue in applyEdit(target, newKey: newKey, newValue: newValue) }
            )
            .presentationDetents([.large])
            .keyboardDismissOverlay()
        }
        .sheet(item: $adding) { target in
            PlistAddSheet(target: target,
                          existingKeys: childKeys(at: target.parentPath),
                          onAdd: { key, value in applyAdd(target, key: key, value: value) })
            .presentationDetents([.large])
            .keyboardDismissOverlay()
        }
    }

    private var rootEmptyHint: some View {
        HStack {
            Text("空属性表，点击右上角 + 添加第一项")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func headerBar(root: PlistValue) -> some View {
        HStack(spacing: 6) {
            MetricChip(icon: "doc.text", text: isBinary ? "Binary plist" : "XML plist", color: Theme.cyan)
            MetricChip(icon: "square.stack.3d.up", text: "\(root.childCount) 项")
            if modified {
                MetricChip(icon: "circle.fill", text: "未保存", color: Theme.amber)
            }
            if !canWrite {
                MetricChip(icon: "lock", text: "只读")
            }
            Spacer(minLength: 0)
            Button {
                adding = PlistAddTarget(parentPath: [], parentIsDictionary: root.isDictionary)
            } label: {
                Label("添加", systemImage: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.mint)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.bg.opacity(0.65))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func footerBar(root: PlistValue) -> some View {
        HStack(spacing: 10) {
            Button("全部展开") {
                expanded = Set(PlistCodec.allContainerPaths(root))
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.mint)
            Button("全部折叠") {
                expanded = []
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.textSecondary)
            Spacer()
            Text("点按值编辑 · 长按可删除/重命名")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.bg.opacity(0.85))
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func rowView(_ row: PlistRow) -> some View {
        let isExpanded = expanded.contains(row.id)
        return HStack(alignment: .top, spacing: 6) {
            Spacer().frame(width: CGFloat(row.depth) * 16)
            if row.value.isContainer {
                Button {
                    toggle(row)
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 18, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Image(systemName: "circle.fill")
                    .font(.system(size: 4))
                    .foregroundStyle(Theme.textTertiary.opacity(0.8))
                    .frame(width: 18, height: 24)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(row.label)
                        .font(.system(size: 12.5, weight: row.isDictionaryEntry ? .semibold : .regular, design: .monospaced))
                        .foregroundStyle(row.isDictionaryEntry ? Theme.mint : Theme.cyan)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !row.value.isContainer {
                        Text("(\(L10n.t(row.value.typeName)))")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                Text(L10n.t(row.value.summary))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(valueColor(row.value))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 4)
            if row.value.isContainer {
                Button {
                    adding = PlistAddTarget(parentPath: row.path, parentIsDictionary: row.value.isDictionary)
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.mint.opacity(0.9))
                        .frame(width: 32, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canWrite)
                .opacity(canWrite ? 1 : 0.35)
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary.opacity(0.7))
                    .frame(width: 24, height: 30)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture {
            if row.value.isContainer {
                toggle(row)
            } else if canWrite {
                editing = PlistEditTarget(path: row.path,
                                          label: row.label,
                                          value: row.value,
                                          isDictionaryEntry: row.isDictionaryEntry)
            }
        }
        .contextMenu {
            if row.value.isContainer {
                Button {
                    adding = PlistAddTarget(parentPath: row.path, parentIsDictionary: row.value.isDictionary)
                } label: {
                    Label("添加子项", systemImage: "plus.circle")
                }
                Button {
                    editing = PlistEditTarget(path: row.path,
                                              label: row.label,
                                              value: row.value,
                                              isDictionaryEntry: row.isDictionaryEntry)
                } label: {
                    Label("重命名键", systemImage: "pencil")
                }
            } else {
                Button {
                    editing = PlistEditTarget(path: row.path,
                                              label: row.label,
                                              value: row.value,
                                              isDictionaryEntry: row.isDictionaryEntry)
                } label: {
                    Label("编辑值", systemImage: "pencil")
                }
            }
            if !row.path.isEmpty {
                Button(role: .destructive) {
                    delete(row)
                } label: {
                    Label("删除此项", systemImage: "trash")
                }
            }
        }
    }

    private func valueColor(_ value: PlistValue) -> Color {
        switch value {
        case .string: return Theme.textPrimary
        case .integer, .real: return Theme.cyan
        case .bool: return Theme.amber
        case .date:
            return Theme.dynamic(light: UIColor(red: 0.42, green: 0.22, blue: 0.72, alpha: 1),
                                 dark: UIColor(red: 0.78, green: 0.58, blue: 1.0, alpha: 1))
        case .data: return Theme.textSecondary
        case .dict, .array: return Theme.textSecondary
        }
    }

    private func toggle(_ row: PlistRow) {
        if expanded.contains(row.id) {
            expanded.remove(row.id)
        } else {
            expanded.insert(row.id)
        }
    }

    private func load() {
        loading = true
        defer { loading = false }
        do {
            let data = try app.workspace.read(entry.path, maxBytes: 16_000_000)
            let parsed = try PlistCodec.parse(data)
            root = parsed.root
            isBinary = parsed.binary
            expanded = Set(PlistCodec.allContainerPaths(parsed.root).filter {
                $0.split(separator: "\u{1F}").count <= 3
            })
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func existingSiblingKeys(excluding target: PlistEditTarget) -> Set<String> {
        guard target.isDictionaryEntry, case .key(let oldKey)? = target.path.last else { return [] }
        let parentPath = Array(target.path.dropLast())
        guard case .dict(let items)? = root?.value(at: parentPath) else { return [] }
        return Set(items.map(\.key).filter { $0 != oldKey })
    }

    private func childKeys(at path: [PlistStep]) -> Set<String> {
        guard case .dict(let items)? = root?.value(at: path) else { return [] }
        return Set(items.map(\.key))
    }

    private func applyEdit(_ target: PlistEditTarget, newKey: String?, newValue: PlistValue) -> String? {
        guard canWrite, var current = root else { return "当前为只读模式" }
        if target.path.isEmpty {
            current.setValue(newValue, at: [])
            root = current
            modified = true
            statusMessage = "已修改根值"
            return nil
        }
        var path = target.path
        if target.isDictionaryEntry, let newKey, newKey != target.label {
            let trimmed = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return "键名不能为空" }
            guard current.renameKey(at: path, to: trimmed) else {
                return "键名 \"\(trimmed)\" 已存在或无法重命名"
            }
            path[path.count - 1] = .key(trimmed)
        }
        current.setValue(newValue, at: path)
        root = current
        modified = true
        statusMessage = "已更新 \(target.label)"
        return nil
    }

    private func applyAdd(_ target: PlistAddTarget, key: String, value: PlistValue) -> String? {
        guard canWrite, var current = root else { return "当前为只读模式" }
        var childKey: String? = nil
        if target.parentIsDictionary {
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return "键名不能为空" }
            childKey = trimmed
        }
        guard current.addChild(value, key: childKey, at: target.parentPath) else {
            return target.parentIsDictionary ? "键名已存在" : "父项不是数组或字典"
        }
        root = current
        if !target.parentPath.isEmpty {
            expanded.insert(PlistCodec.pathID(target.parentPath))
        }
        if value.isContainer {
            // 新建容器默认展开，方便继续添加。
        }
        modified = true
        statusMessage = "已添加 \(childKey ?? "新项")"
        return nil
    }

    private func delete(_ row: PlistRow) {
        guard canWrite, var current = root else { return }
        if current.removeValue(at: row.path) {
            root = current
            modified = true
            statusMessage = "已删除 \(row.label)"
        }
    }

    private func save() {
        guard canWrite, let root else { return }
        saving = true
        defer { saving = false }
        do {
            let data = try PlistCodec.serialize(root, binary: isBinary)
            try app.workspace.write(entry.path, data: data)
            modified = false
            statusMessage = "已保存 \(data.count) 字节"
            app.banner = "已保存 \(entry.name)"
        } catch {
            statusMessage = "保存失败：\(error.localizedDescription)"
        }
    }
}

struct PlistEditTarget: Identifiable {
    let id = UUID()
    let path: [PlistStep]
    let label: String
    let value: PlistValue
    let isDictionaryEntry: Bool
}

struct PlistAddTarget: Identifiable {
    let id = UUID()
    let parentPath: [PlistStep]
    let parentIsDictionary: Bool
}

enum PlistScalarType: String, CaseIterable, Identifiable {
    case string
    case integer
    case real
    case bool
    case date
    case data

    var id: String { rawValue }

    var title: String {
        switch self {
        case .string: return "字符串 String"
        case .integer: return "整数 Integer"
        case .real: return "浮点数 Real"
        case .bool: return "布尔 Boolean"
        case .date: return "日期 Date"
        case .data: return "数据 Data"
        }
    }

    static func from(_ value: PlistValue) -> PlistScalarType? {
        switch value {
        case .string: return .string
        case .integer: return .integer
        case .real: return .real
        case .bool: return .bool
        case .date: return .date
        case .data: return .data
        default: return nil
        }
    }
}

private struct PlistScalarEditor: View {
    @Binding var type: PlistScalarType
    @Binding var stringValue: String
    @Binding var integerText: String
    @Binding var realText: String
    @Binding var boolValue: Bool
    @Binding var dateValue: Date
    @Binding var dataText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("类型")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            Picker("类型", selection: $type) {
                ForEach(PlistScalarType.allCases) { option in
                    Text(L10n.t(option.title)).tag(option)
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.mint)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicWhite(0.06)))

            switch type {
            case .string:
                TextEditor(text: $stringValue)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 130)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.25)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline, lineWidth: 1))
            case .integer:
                TextField("例如 42 或 -7", text: $integerText)
                    .keyboardType(.numbersAndPunctuation)
                    .font(.system(size: 14, design: .monospaced))
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.25)))
            case .real:
                TextField("例如 3.14", text: $realText)
                    .keyboardType(.numbersAndPunctuation)
                    .font(.system(size: 14, design: .monospaced))
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.25)))
            case .bool:
                Toggle(isOn: $boolValue) {
                    Text(boolValue ? "true" : "false")
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
                }
                .tint(Theme.mint)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.25)))
            case .date:
                DatePicker("日期与时间", selection: $dateValue, displayedComponents: [.date, .hourAndMinute])
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.25)))
            case .data:
                TextEditor(text: $dataText)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 120)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.25)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline, lineWidth: 1))
                Text("十六进制字节，可带空格；例如 48656C6C6F")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    func buildValue() -> Result<PlistValue, PlistInputError> {
        switch type {
        case .string:
            return .success(.string(stringValue))
        case .integer:
            guard let value = Int64(integerText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                return .failure(PlistInputError("请输入合法整数（64 位有符号整数）"))
            }
            return .success(.integer(value))
        case .real:
            guard let value = Double(realText.trimmingCharacters(in: .whitespacesAndNewlines)), value.isFinite else {
                return .failure(PlistInputError("请输入合法浮点数"))
            }
            return .success(.real(value))
        case .bool:
            return .success(.bool(boolValue))
        case .date:
            return .success(.date(dateValue))
        case .data:
            let raw = dataText.trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty { return .success(.data(Data())) }
            guard let data = HexUtil.parseHex(raw) else {
                return .failure(PlistInputError("数据必须是偶数位十六进制字符"))
            }
            return .success(.data(data))
        }
    }
}

struct PlistInputError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

private struct PlistValueEditorSheet: View {
    let target: PlistEditTarget
    let existingKeys: Set<String>
    let onSave: (String?, PlistValue) -> String?
    @Environment(\.dismiss) private var dismiss

    @State private var keyText: String
    @State private var type: PlistScalarType
    @State private var stringValue = ""
    @State private var integerText = ""
    @State private var realText = ""
    @State private var boolValue = false
    @State private var dateValue = Date()
    @State private var dataText = ""
    @State private var errorMessage: String?

    init(target: PlistEditTarget,
         existingKeys: Set<String>,
         onSave: @escaping (String?, PlistValue) -> String?) {
        self.target = target
        self.existingKeys = existingKeys
        self.onSave = onSave
        _keyText = State(initialValue: target.label)
        _type = State(initialValue: PlistScalarType.from(target.value) ?? .string)
        switch target.value {
        case .string(let value):
            _stringValue = State(initialValue: value)
        case .integer(let value):
            _integerText = State(initialValue: String(value))
        case .real(let value):
            _realText = State(initialValue: String(value))
        case .bool(let value):
            _boolValue = State(initialValue: value)
        case .date(let value):
            _dateValue = State(initialValue: value)
        case .data(let value):
            _dataText = State(initialValue: HexUtil.hexString(value))
        default:
            break
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if target.isDictionaryEntry && !target.path.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("键名")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(Theme.textTertiary)
                                TextField("键名", text: $keyText)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundStyle(Theme.textPrimary)
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.25)))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline, lineWidth: 1))
                            }
                        }
                        if target.value.isContainer {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("容器类型：\(L10n.t(target.value.typeName)) · \(target.value.childCount) 项")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                Text("字典 / 数组内容请在列表中添加、删除或编辑子项；这里可以修改键名。")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                        } else if target.path.isEmpty && !target.value.isContainer {
                            Text("根值（\(L10n.t(target.value.typeName))）")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.textTertiary)
                            PlistScalarEditor(type: $type,
                                              stringValue: $stringValue,
                                              integerText: $integerText,
                                              realText: $realText,
                                              boolValue: $boolValue,
                                              dateValue: $dateValue,
                                              dataText: $dataText)
                        } else {
                            PlistScalarEditor(type: $type,
                                              stringValue: $stringValue,
                                              integerText: $integerText,
                                              realText: $realText,
                                              boolValue: $boolValue,
                                              dateValue: $dateValue,
                                              dataText: $dataText)
                        }
                        if let errorMessage {
                            Text(L10n.t(errorMessage))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.red)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("编辑属性")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { save() }
                        .foregroundStyle(Theme.mint)
                }
            }
        }
    }

    private func save() {
        var newKey: String? = nil
        if target.isDictionaryEntry && !target.path.isEmpty {
            let trimmed = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                errorMessage = "键名不能为空"
                return
            }
            if trimmed != target.label && existingKeys.contains(trimmed) {
                errorMessage = "键名 \"\(trimmed)\" 已存在"
                return
            }
            newKey = trimmed
        }
        let newValue: PlistValue
        if target.value.isContainer {
            newValue = target.value
        } else {
            switch PlistScalarEditor(type: $type,
                                     stringValue: $stringValue,
                                     integerText: $integerText,
                                     realText: $realText,
                                     boolValue: $boolValue,
                                     dateValue: $dateValue,
                                     dataText: $dataText).buildValue() {
            case .success(let value): newValue = value
            case .failure(let error):
                errorMessage = error.message
                return
            }
        }
        if let error = onSave(newKey, newValue) {
            errorMessage = error
        } else {
            dismiss()
        }
    }
}

private struct PlistAddSheet: View {
    let target: PlistAddTarget
    let existingKeys: Set<String>
    let onAdd: (String, PlistValue) -> String?
    @Environment(\.dismiss) private var dismiss

    private enum AddType: String, CaseIterable, Identifiable {
        case string, integer, real, bool, date, data, dict, array
        var id: String { rawValue }
        var title: String {
            switch self {
            case .string: return "字符串 String"
            case .integer: return "整数 Integer"
            case .real: return "浮点数 Real"
            case .bool: return "布尔 Boolean"
            case .date: return "日期 Date"
            case .data: return "数据 Data"
            case .dict: return "字典 Dictionary"
            case .array: return "数组 Array"
            }
        }
    }

    @State private var keyText = "new_key"
    @State private var addType: AddType = .string
    @State private var scalarType: PlistScalarType = .string
    @State private var stringValue = ""
    @State private var integerText = "0"
    @State private var realText = "0.0"
    @State private var boolValue = false
    @State private var dateValue = Date()
    @State private var dataText = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if target.parentIsDictionary {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("键名")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(Theme.textTertiary)
                                TextField("键名", text: $keyText)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundStyle(Theme.textPrimary)
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.25)))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline, lineWidth: 1))
                            }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("类型")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Theme.textTertiary)
                            Picker("类型", selection: $addType) {
                                ForEach(AddType.allCases) { option in
                                    Text(L10n.t(option.title)).tag(option)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(Theme.mint)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicWhite(0.06)))
                        }
                        switch addType {
                        case .string, .integer, .real, .bool, .date, .data:
                            PlistScalarEditor(type: Binding(
                                get: { scalarType },
                                set: { newType in
                                    scalarType = newType
                                    switch newType {
                                    case .string: addType = .string
                                    case .integer: addType = .integer
                                    case .real: addType = .real
                                    case .bool: addType = .bool
                                    case .date: addType = .date
                                    case .data: addType = .data
                                    }
                                }),
                                stringValue: $stringValue,
                                integerText: $integerText,
                                realText: $realText,
                                boolValue: $boolValue,
                                dateValue: $dateValue,
                                dataText: $dataText)
                        case .dict:
                            Text("将添加一个空字典，之后可以在其中继续添加子项。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                        case .array:
                            Text("将添加一个空数组，之后可以在其中继续添加子项。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                        }
                        if let errorMessage {
                            Text(L10n.t(errorMessage))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.red)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("添加项")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("添加") { save() }
                        .foregroundStyle(Theme.mint)
                }
            }
            .onChange(of: addType) { _, newValue in
                switch newValue {
                case .string: scalarType = .string
                case .integer: scalarType = .integer
                case .real: scalarType = .real
                case .bool: scalarType = .bool
                case .date: scalarType = .date
                case .data: scalarType = .data
                default: break
                }
            }
        }
    }

    private func save() {
        let key = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
        if target.parentIsDictionary {
            guard !key.isEmpty else {
                errorMessage = "键名不能为空"
                return
            }
            if existingKeys.contains(key) {
                errorMessage = "键名 \"\(key)\" 已存在"
                return
            }
        }
        let value: PlistValue
        switch addType {
        case .dict: value = .dict([])
        case .array: value = .array([])
        default:
            switch PlistScalarEditor(type: $scalarType,
                                     stringValue: $stringValue,
                                     integerText: $integerText,
                                     realText: $realText,
                                     boolValue: $boolValue,
                                     dateValue: $dateValue,
                                     dataText: $dataText).buildValue() {
            case .success(let scalar): value = scalar
            case .failure(let error):
                errorMessage = error.message
                return
            }
        }
        if let error = onAdd(key, value) {
            errorMessage = error
        } else {
            dismiss()
        }
    }
}
