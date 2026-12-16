import SwiftUI
import UIKit

// MARK: - SQLite3 编辑器

struct SQLiteEditorView: View {
    let entry: WorkspaceEntry
    let initialSQL: String?
    let onClose: () -> Void
    @Environment(AppState.self) private var app

    @State private var tempDir: URL?
    @State private var tempURL: URL?
    @State private var readOnly = true
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var tables: [String] = []
    @State private var selectedTable: String?
    @State private var resultSets: [SQLiteResultSet] = []
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var busy = false
    @State private var showSQLSheet = false
    @State private var sqlText = ""
    @State private var quickSQL = ""

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            if loading {
                ProgressView().tint(Theme.mint)
            } else if let errorMessage {
                ViewerMessageView(icon: "cylinder.split.1x2",
                                  title: "无法打开数据库",
                                  detail: errorMessage)
            } else {
                VStack(spacing: 0) {
                    headerBar
                    tableChips
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    statusBar
                    resultsArea
                    sqlBar
                }
            }
        }
        .viewerChrome(title: entry.name, onClose: onClose)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if sqlText.isEmpty { sqlText = quickSQL }
                    showSQLSheet = true
                } label: {
                    Label("SQL", systemImage: "terminal")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.mint)
                }
            }
        }
        .task { load() }
        .onDisappear { cleanup() }
        .sheet(isPresented: $showSQLSheet) {
            SQLConsoleSheet(initialSQL: sqlText.isEmpty ? quickSQL : sqlText) { sql in
                sqlText = sql
                runSQL(sql)
            }
            .presentationDetents([.large])
            .keyboardDismissOverlay()
        }
    }

    private var headerBar: some View {
        HStack(spacing: 6) {
            MetricChip(icon: "internaldrive", text: entry.sizeText)
            MetricChip(icon: "tablecells", text: "\(tables.count) 个表")
            if readOnly {
                MetricChip(icon: "lock", text: "只读")
            } else {
                MetricChip(icon: "pencil", text: "可写 · 自动保存", color: Theme.mint)
            }
            if busy {
                ProgressView().controlSize(.mini)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.bg.opacity(0.65))
    }

    private var tableChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(tables, id: \.self) { table in
                    let selected = selectedTable == table
                    Button {
                        loadTable(table)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "tablecells")
                                .font(.system(size: 9, weight: .semibold))
                            Text(table)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .regular, design: .monospaced))
                                .lineLimit(1)
                        }
                        .foregroundStyle(selected ? Color.black.opacity(0.9) : Theme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(selected ? Theme.mint : Theme.dynamicWhite(0.06)))
                    }
                    .buttonStyle(.plain)
                }
                if tables.isEmpty {
                    Text("没有表或视图")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.vertical, 6)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    private var statusBar: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: statusIsError ? "exclamationmark.triangle.fill" : "info.circle")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(statusIsError ? Theme.red : Theme.textTertiary)
                .padding(.top, 1)
            Text(L10n.t(statusMessage ?? "选择表查看数据，或执行 SQL"))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(statusIsError ? Theme.red : Theme.textSecondary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Theme.dynamicWhite(0.025))
    }

    private var resultsArea: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                if resultSets.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "cylinder.split.1x2")
                            .font(.system(size: 28))
                            .foregroundStyle(Theme.textTertiary)
                        Text("暂无查询结果")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                        Text("点击上方表名浏览数据，或点击右上角 SQL 执行查询 / 修改。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 46)
                    .padding(.horizontal, 24)
                } else {
                    ForEach(Array(resultSets.enumerated()), id: \.element.id) { index, set in
                        if set.isSelect {
                            resultGrid(set, index: index)
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Theme.mint)
                                Text(L10n.t(set.summaryText))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline, lineWidth: 1))
                            .padding(.horizontal, 12)
                        }
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.dynamicBlack(0.16))
    }

    private func resultGrid(_ set: SQLiteResultSet, index: Int) -> some View {
        let widths = columnWidths(set)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(L10n.t("结果 \(index + 1) · \(set.summaryText)"))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("左右滑动查看全部列")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 14)
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(Array(set.columns.enumerated()), id: \.offset) { column, name in
                            Text(name)
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.mint)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 8)
                                .frame(width: widths[column], alignment: .leading)
                        }
                    }
                    .background(Theme.dynamicWhite(0.07))
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    if set.rows.isEmpty {
                        Text("(0 行)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(12)
                    } else {
                        ForEach(Array(set.rows.enumerated()), id: \.offset) { rowIndex, row in
                            HStack(spacing: 0) {
                                ForEach(Array(row.enumerated()), id: \.offset) { column, value in
                                    Text(value ?? "NULL")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(value == nil ? Theme.textTertiary : Theme.textPrimary)
                                        .italic(value == nil)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 7)
                                        .frame(width: widths[column], alignment: .leading)
                                }
                            }
                            .background(rowIndex % 2 == 0 ? Color.clear : Theme.dynamicWhite(0.025))
                            Rectangle().fill(Theme.hairline.opacity(0.6)).frame(height: 1)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicBlack(0.22)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .padding(.horizontal, 12)
            if set.truncated {
                Text("结果超过 300 行，仅显示前 300 行；可加 LIMIT / WHERE 缩小范围。")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.amber)
                    .padding(.horizontal, 14)
            }
        }
    }

    private var sqlBar: some View {
        HStack(spacing: 8) {
            TextField("输入 SQL 并执行…", text: $quickSQL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicWhite(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline, lineWidth: 1))
                .onSubmit { runQuick() }
            Button {
                runQuick()
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.9))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.accentGradient))
            }
            .buttonStyle(.plain)
            .disabled(quickSQL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
            .opacity(quickSQL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy ? 0.45 : 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.bg.opacity(0.92))
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    // MARK: - 数据操作

    private func columnWidths(_ set: SQLiteResultSet) -> [CGFloat] {
        let perChar: CGFloat = 6.6
        var widths = set.columns.map { CGFloat(min(26, max(4, $0.count))) * perChar + 18 }
        for row in set.rows.prefix(80) {
            for (index, cell) in row.enumerated() where index < widths.count {
                let text = cell ?? "NULL"
                let length = min(38, max(4, text.count))
                widths[index] = max(widths[index], CGFloat(length) * perChar + 18)
            }
        }
        return widths.map { min(280, max(62, $0)) }
    }

    private func isReadOnlySQL(_ sql: String) -> Bool {
        let upper = sql.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        for prefix in ["SELECT", "PRAGMA", "EXPLAIN", "VALUES"] {
            if upper.hasPrefix(prefix) { return true }
        }
        if upper.hasPrefix("WITH") {
            for forbidden in ["INSERT", "UPDATE", "DELETE", "REPLACE", "DROP", "ALTER", "CREATE"] {
                if upper.contains(forbidden) { return false }
            }
            return upper.contains("SELECT")
        }
        return false
    }

    private func openDatabase() throws -> SQLiteDatabase {
        guard let tempURL else { throw ViewerError.io("数据库尚未准备") }
        return try SQLiteDatabase(url: tempURL, readOnly: readOnly)
    }

    private func load() {
        loading = true
        defer { loading = false }
        do {
            let data = try app.workspace.read(entry.path, maxBytes: 64_000_000)
            if !data.isEmpty {
                let magic = Array("SQLite format 3".utf8)
                let prefix = Array(data.prefix(magic.count))
                guard prefix == magic else {
                    errorMessage = "不是有效的 SQLite 数据库文件（缺少 \"SQLite format 3\" 文件头）。\(entry.name) · \(entry.sizeText)"
                    return
                }
            }
            let materialized = try ViewerFileIO.materialize(data: data, name: entry.name)
            tempDir = materialized.dir
            tempURL = materialized.url
            readOnly = !app.workspace.canWrite

            let db = try SQLiteDatabase(url: materialized.url, readOnly: readOnly)
            let loadedTables: [String]
            do {
                loadedTables = try db.tables()
            } catch {
                db.close()
                throw error
            }
            db.close()
            tables = loadedTables
            if let initialSQL, !initialSQL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sqlText = initialSQL
            }
            if let first = tables.first {
                selectedTable = first
                loadTable(first)
            } else {
                statusMessage = tables.isEmpty ? "数据库中没有表或视图，可在 SQL 面板中执行 CREATE TABLE" : nil
            }
            if let initialSQL, !initialSQL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if isReadOnlySQL(initialSQL) {
                    runSQL(initialSQL)
                } else {
                    statusMessage = "SQL 已填入控制台；点击右上角 SQL 或直接执行以运行（可能修改数据库）"
                    statusIsError = false
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadTable(_ table: String) {
        selectedTable = table
        busy = true
        defer { busy = false }
        do {
            let db = try openDatabase()
            defer { db.close() }
            let quote = SQLiteDatabase.quote(table)
            let countSets = try db.run("SELECT COUNT(*) FROM \(quote)", maxRows: 1)
            let total = (countSets.first?.rows.first?.first ?? nil) ?? "?"
            let sets = try db.run("SELECT * FROM \(quote) LIMIT 300", maxRows: 300)
            resultSets = sets
            let shown = sets.first?.rows.count ?? 0
            let truncated = sets.first?.truncated == true
            statusMessage = "表 \(table) · 共 \(total) 行 · 显示前 \(shown) 行" + (truncated ? "（已截断）" : "")
            statusIsError = false
        } catch {
            statusMessage = "加载表失败：\(error.localizedDescription)"
            statusIsError = true
        }
    }

    private func runQuick() {
        let sql = quickSQL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sql.isEmpty else { return }
        sqlText = sql
        quickSQL = ""
        runSQL(sql)
    }

    private func runSQL(_ raw: String) {
        let sql = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sql.isEmpty else {
            statusMessage = "请输入 SQL 语句"
            statusIsError = true
            return
        }
        busy = true
        defer { busy = false }
        do {
            let db = try openDatabase()
            var sets: [SQLiteResultSet] = []
            var failure: Error?
            do {
                sets = try db.run(sql, maxRows: 300)
            } catch {
                failure = error
            }
            let wrote = sets.contains(where: { $0.affected != nil })
            if wrote && !readOnly {
                _ = try? db.run("PRAGMA wal_checkpoint(TRUNCATE)")
            }
            db.close()
            if let failure { throw failure }
            if wrote && !readOnly, let tempURL {
                let data = try Data(contentsOf: tempURL)
                try app.workspace.write(entry.path, data: data)
            }
            if sets.isEmpty {
                statusMessage = "已执行（无返回结果）"
                statusIsError = false
                return
            }
            resultSets = sets
            let summaries = sets.map(\.summaryText).joined(separator: " · ")
            statusMessage = (wrote && !readOnly ? "已保存到文件 · " : "") + summaries
            statusIsError = false
            sqlText = sql
            if wrote {
                if let refresh = try? openDatabase() {
                    tables = (try? refresh.tables()) ?? tables
                    refresh.close()
                }
                if let selected = selectedTable, !tables.contains(selected) {
                    selectedTable = tables.first
                }
            }
        } catch {
            statusMessage = "错误：\(error.localizedDescription)"
            statusIsError = true
        }
    }

    private func cleanup() {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        tempDir = nil
        tempURL = nil
    }
}

struct SQLConsoleSheet: View {
    let initialSQL: String
    let onRun: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var sql: String

    init(initialSQL: String, onRun: @escaping (String) -> Void) {
        self.initialSQL = initialSQL
        self.onRun = onRun
        _sql = State(initialValue: initialSQL)
    }

    private var canRun: Bool {
        !sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgGradient.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 10) {
                    Text("支持多条语句（分号分隔）；写操作（INSERT / UPDATE / DELETE / CREATE 等）会立即写回文件。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                    TextEditor(text: $sql)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.dynamicBlack(0.25)))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline, lineWidth: 1))
                    HStack {
                        Button("清空") { sql = "" }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Button {
                            let statement = sql
                            dismiss()
                            onRun(statement)
                        } label: {
                            Label("执行 SQL", systemImage: "play.fill")
                        }
                        .buttonStyle(GradientButtonStyle(enabled: canRun))
                        .disabled(!canRun)
                    }
                }
                .padding(16)
            }
            .navigationTitle("SQL 控制台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }
}
