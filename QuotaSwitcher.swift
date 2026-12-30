import SwiftUI
import AppKit
import Foundation

// MARK: - Models & Persistence

enum QuotaMode: String, Codable, CaseIterable {
    case antigravity = "antigravity"
    case geminiCLI = "gemini-cli"

    var title: String {
        switch self {
        case .antigravity: return "反重力额度（主力）"
        case .geminiCLI: return "Gemini 额度（备用）"
        }
    }

    var subtitle: String {
        switch self {
        case .antigravity: return "平时默认：由 Antigravity 直接执行所有任务"
        case .geminiCLI: return "备用模式：写作、总结、分析、代码初稿优先委派给官方 Gemini API"
        }
    }

    var accentColor: Color {
        switch self {
        case .antigravity: return Color(red: 0.45, green: 0.36, blue: 0.96)
        case .geminiCLI: return Color(red: 0.10, green: 0.56, blue: 0.96)
        }
    }

    var iconName: String {
        switch self {
        case .antigravity: return "sparkles"
        case .geminiCLI: return "bolt.shield.fill"
        }
    }
}

struct QuotaState: Codable {
    var mode: QuotaMode
    var geminiModel: String
    var updatedAt: String
}

struct UsageLedger: Codable {
    var date: String
    var geminiRequests: Int
    var geminiDailyLimit: Int
    var geminiTokens: Int
    var perModel: [String: Int]?
}

struct ModelOption: Identifiable, Equatable {
    let id: String
    let label: String
    let rpm: Int
    let tpmLabel: String
    let rpd: Int
    let isFree: Bool
}

final class QuotaManager: ObservableObject {
    static let shared = QuotaManager()

    @Published var mode: QuotaMode = .antigravity
    @Published var geminiModel: String = "gemini-3.5-flash-lite"
    @Published var updatedAt: String = ""
    @Published var isLoggedIn: Bool = false
    @Published var authStatus: String = "检测中..."
    @Published var isTesting: Bool = false
    @Published var statusBanner: String? = nil
    @Published var statusSucceeded: Bool? = nil

    // Live usage tracking
    @Published var geminiRequestsToday: Int = 0
    @Published var geminiTokensToday: Int = 0
    @Published var perModelCounts: [String: Int] = [:]

    // Free Tier limits synced from user's Google AI Studio /rate-limit
    let availableModels: [ModelOption] = [
        ModelOption(id: "gemini-3.5-flash-lite", label: "3.5 Lite 免费", rpm: 15, tpmLabel: "250K", rpd: 500, isFree: true),
        ModelOption(id: "gemini-3.8-flash",      label: "3.8 Flash",     rpm: 5,  tpmLabel: "250K", rpd: 20,  isFree: true),
        ModelOption(id: "gemini-4-hydrogen",     label: "4 Hydrogen",    rpm: 5,  tpmLabel: "250K", rpd: 20,  isFree: true),
        ModelOption(id: "gemini-4-helium",       label: "4 Helium",      rpm: 5,  tpmLabel: "250K", rpd: 20,  isFree: true),
        ModelOption(id: "gemini-4-neon",         label: "4 Neon 付费",   rpm: 0,  tpmLabel: "0",    rpd: 0,   isFree: false),
        ModelOption(id: "gemini-4-carbon",       label: "4 Carbon 付费", rpm: 0,  tpmLabel: "0",    rpd: 0,   isFree: false)
    ]

    let stateURL: URL
    let usageURL: URL
    let settingsURL: URL
    let envURL: URL

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let geminiDir = home.appendingPathComponent(".gemini", isDirectory: true)
        try? FileManager.default.createDirectory(at: geminiDir, withIntermediateDirectories: true)
        self.stateURL = geminiDir.appendingPathComponent("quota-mode.json")
        self.usageURL = geminiDir.appendingPathComponent("quota-usage.json")
        self.settingsURL = geminiDir.appendingPathComponent("settings.json")
        self.envURL = geminiDir.appendingPathComponent(".env")

        loadState()
        loadUsage()
        refreshEnvironment()
        startTimers()
    }

    var currentModelInfo: ModelOption {
        availableModels.first(where: { $0.id == geminiModel }) ?? availableModels[0]
    }

    func countForModel(_ modelId: String) -> Int {
        perModelCounts[modelId] ?? 0
    }

    func remainingForModel(_ opt: ModelOption) -> Int {
        max(0, opt.rpd - countForModel(opt.id))
    }

    func ratioForModel(_ opt: ModelOption) -> Double {
        guard opt.rpd > 0 else { return 0 }
        return min(1.0, Double(countForModel(opt.id)) / Double(opt.rpd))
    }

    private static func todayString() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone.current
        return f.string(from: Date())
    }

    func loadState() {
        guard let data = try? Data(contentsOf: stateURL),
              let decoded = try? JSONDecoder().decode(QuotaState.self, from: data) else {
            saveState()
            return
        }
        DispatchQueue.main.async {
            self.mode = decoded.mode
            let valid = self.availableModels.contains(where: { $0.id == decoded.geminiModel })
            self.geminiModel = valid ? decoded.geminiModel : "gemini-3.5-flash-lite"
            self.updatedAt = decoded.updatedAt
        }
    }

    func loadUsage() {
        let today = Self.todayString()
        guard let data = try? Data(contentsOf: usageURL),
              var decoded = try? JSONDecoder().decode(UsageLedger.self, from: data) else {
            saveUsage(UsageLedger(date: today, geminiRequests: 0, geminiDailyLimit: 500, geminiTokens: 0, perModel: [:]))
            return
        }
        if decoded.date != today {
            decoded.date = today
            decoded.geminiRequests = 0
            decoded.geminiTokens = 0
            decoded.perModel = [:]
            saveUsage(decoded)
        }
        var pm = decoded.perModel ?? [:]
        if pm.isEmpty && decoded.geminiRequests > 0 {
            pm["gemini-3.5-flash-lite"] = decoded.geminiRequests
        }
        DispatchQueue.main.async {
            self.geminiRequestsToday = decoded.geminiRequests
            self.geminiTokensToday = decoded.geminiTokens
            self.perModelCounts = pm
        }
    }

    func saveUsage(_ ledger: UsageLedger) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(ledger) {
            try? data.write(to: usageURL, options: .atomic)
        }
        DispatchQueue.main.async {
            self.geminiRequestsToday = ledger.geminiRequests
            self.geminiTokensToday = ledger.geminiTokens
            self.perModelCounts = ledger.perModel ?? [:]
        }
    }

    func recordGeminiCall(model: String, tokens: Int = 0) {
        let today = Self.todayString()
        let existing = (try? JSONDecoder().decode(UsageLedger.self, from: Data(contentsOf: usageURL)))
        var ledger = existing ?? UsageLedger(date: today, geminiRequests: 0, geminiDailyLimit: 500, geminiTokens: 0, perModel: [:])
        if ledger.date != today {
            ledger.date = today
            ledger.geminiRequests = 0
            ledger.geminiTokens = 0
            ledger.perModel = [:]
        }
        var pm = ledger.perModel ?? [:]
        pm[model] = (pm[model] ?? 0) + 1
        ledger.perModel = pm
        ledger.geminiRequests += 1
        ledger.geminiTokens += max(0, tokens)
        ledger.geminiDailyLimit = currentModelInfo.rpd > 0 ? currentModelInfo.rpd : 500
        saveUsage(ledger)
    }

    func setMode(_ newMode: QuotaMode) {
        mode = newMode
        saveState()
        NotificationCenter.default.post(name: .quotaModeDidChange, object: newMode)
    }

    func setGeminiModel(_ model: String) {
        geminiModel = model
        saveState()
    }

    func saveState() {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone.current
        let now = formatter.string(from: Date())
        let state = QuotaState(mode: mode, geminiModel: geminiModel, updatedAt: now)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(state) {
            try? data.write(to: stateURL, options: .atomic)
            DispatchQueue.main.async {
                self.updatedAt = now
            }
        }
    }

    func startTimers() {
        Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }

            if let data = try? Data(contentsOf: self.stateURL),
               let decoded = try? JSONDecoder().decode(QuotaState.self, from: data) {
                if decoded.mode != self.mode || decoded.geminiModel != self.geminiModel {
                    DispatchQueue.main.async {
                        self.mode = decoded.mode
                        if self.availableModels.contains(where: { $0.id == decoded.geminiModel }) {
                            self.geminiModel = decoded.geminiModel
                        }
                        self.updatedAt = decoded.updatedAt
                        NotificationCenter.default.post(name: .quotaModeDidChange, object: decoded.mode)
                    }
                }
            }

            if let udata = try? Data(contentsOf: self.usageURL),
               let udecoded = try? JSONDecoder().decode(UsageLedger.self, from: udata) {
                let today = Self.todayString()
                let pm = udecoded.perModel ?? [:]
                if udecoded.date == today &&
                    (udecoded.geminiRequests != self.geminiRequestsToday ||
                     udecoded.geminiTokens != self.geminiTokensToday ||
                     pm != self.perModelCounts) {
                    DispatchQueue.main.async {
                        self.geminiRequestsToday = udecoded.geminiRequests
                        self.geminiTokensToday = udecoded.geminiTokens
                        self.perModelCounts = pm
                    }
                }
            }
        }
    }

    private func ensureAPIKeySetting() {
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: settingsURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            root = json
        }
        var security = (root["security"] as? [String: Any]) ?? [:]
        var auth = (security["auth"] as? [String: Any]) ?? [:]
        auth["selectedType"] = "gemini-api-key"
        security["auth"] = auth
        root["security"] = security
        if let out = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) {
            try? out.write(to: settingsURL, options: .atomic)
        }
    }

    func readStoredAPIKey() -> String? {
        if let content = try? String(contentsOf: envURL, encoding: .utf8) {
            for line in content.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("GEMINI_API_KEY=") {
                    let val = String(trimmed.dropFirst("GEMINI_API_KEY=".count))
                        .trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                    if !val.isEmpty { return val }
                }
            }
        }
        let envVal = ProcessInfo.processInfo.environment["GEMINI_API_KEY"] ?? ""
        return envVal.isEmpty ? nil : envVal
    }

    func saveAPIKey(_ rawKey: String) {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let body = "GEMINI_API_KEY=\(trimmed)\n"
        try? body.write(to: envURL, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: envURL.path)
        ensureAPIKeySetting()
        statusSucceeded = true
        statusBanner = "API Key 已安全保存到 ~/.gemini/.env，点击「测试连通」验证"
        refreshEnvironment()
    }

    func refreshEnvironment() {
        let apiKey = readStoredAPIKey()
        let hasAPIKey = !(apiKey ?? "").isEmpty
        let authText: String
        if let key = apiKey, key.count > 8 {
            authText = "已配置 API Key：\(key.prefix(6))••••\(key.suffix(4))"
        } else if hasAPIKey {
            authText = "已配置 Gemini API Key"
        } else {
            authText = "未配置 API Key（点下方填入）"
        }
        DispatchQueue.main.async {
            self.isLoggedIn = hasAPIKey
            self.authStatus = authText
        }
    }

    func openAIStudioRateLimit() {
        if let url = URL(string: "https://aistudio.google.com/rate-limit") {
            NSWorkspace.shared.open(url)
        }
    }

    func testGeminiAPI() {
        guard let apiKey = readStoredAPIKey(), !apiKey.isEmpty else {
            statusSucceeded = false
            statusBanner = "请先点击「填入 API Key」配置 Google AI Studio Key"
            return
        }

        isTesting = true
        let targetModel = currentModelInfo.id
        statusBanner = "正在测试 \(targetModel)..."
        statusSucceeded = nil

        DispatchQueue.global(qos: .userInitiated).async {
            let start = Date()
            let urlStr = "https://generativelanguage.googleapis.com/v1beta/models/\(targetModel):generateContent?key=\(apiKey)"
            let body = "{\"contents\":[{\"parts\":[{\"text\":\"只回复两个字母：OK\"}]}]}"
            let res = Self.runProcess(
                executable: "/usr/bin/curl",
                arguments: ["-sS", "--http1.1", "--max-time", "15", urlStr, "-H", "Content-Type: application/json", "-d", body],
                timeout: 18
            )
            let elapsed = String(format: "%.1fs", Date().timeIntervalSince(start))
            let raw = res.output.trimmingCharacters(in: .whitespacesAndNewlines)

            var okText: String? = nil
            var tokens = 0
            var errMsg: String? = nil

            if let data = raw.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let cands = json["candidates"] as? [[String: Any]],
                   let content = cands.first?["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]],
                   let text = parts.first?["text"] as? String {
                    okText = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let meta = json["usageMetadata"] as? [String: Any],
                       let total = meta["totalTokenCount"] as? Int {
                        tokens = total
                    }
                } else if let err = json["error"] as? [String: Any] {
                    let code = err["code"] as? Int ?? 0
                    let msg = err["message"] as? String ?? "请求失败"
                    if code == 429 {
                        errMsg = "429：该模型免费额度为 0 或已用完（免费推荐 3.5 Lite）"
                    } else if code == 503 {
                        errMsg = "503：当前高峰拥挤，可稍后重试或切 3.5 Lite"
                    } else {
                        errMsg = "HTTP \(code)：\(msg.prefix(70))"
                    }
                }
            } else {
                errMsg = raw.isEmpty ? "网络超时（建议检查代理节点）" : String(raw.prefix(70))
            }

            DispatchQueue.main.async {
                self.isTesting = false
                if let reply = okText {
                    let preview = reply.count > 24 ? String(reply.prefix(24)) + "…" : reply
                    self.statusSucceeded = true
                    self.statusBanner = "连通正常（\(elapsed)，\(tokens) tokens）：\(preview)"
                    self.recordGeminiCall(model: targetModel, tokens: tokens)
                } else {
                    self.statusSucceeded = false
                    self.statusBanner = "测试失败（\(elapsed)）：\(errMsg ?? "未知错误")"
                }
            }
        }
    }

    private static func runProcess(executable: String, arguments: [String], timeout: TimeInterval) -> (exitCode: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = outPipe

        do {
            try process.run()
        } catch {
            return (-1, error.localizedDescription)
        }

        let group = DispatchGroup()
        group.enter()
        var outputData = Data()
        DispatchQueue.global().async {
            outputData = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
        if process.isRunning {
            process.terminate()
            return (-2, "连接超时，请检查代理节点")
        }
        _ = group.wait(timeout: .now() + 2)
        let text = String(data: outputData, encoding: .utf8) ?? ""
        return (process.terminationStatus, text)
    }
}

extension Notification.Name {
    static let quotaModeDidChange = Notification.Name("quotaModeDidChange")
}

// MARK: - SwiftUI Views

struct ContentView: View {
    @ObservedObject var manager = QuotaManager.shared
    @State private var showKeyInput = false
    @State private var apiKeyDraft = ""

    var freeModels: [ModelOption] {
        manager.availableModels.filter { $0.isFree }
    }

    var body: some View {
        VStack(spacing: 13) {
            // Header
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("额度切换器")
                        .font(.system(size: 19, weight: .bold))
                    Text("平时用反重力主力，随时一键切 Gemini 备用")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(manager.mode.accentColor)
                        .frame(width: 8, height: 8)
                    Text(manager.mode == .antigravity ? "反重力" : "Gemini")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(manager.mode.accentColor)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(manager.mode.accentColor.opacity(0.12))
                .clipShape(Capsule())
            }

            // Mode cards
            VStack(spacing: 8) {
                ForEach(QuotaMode.allCases, id: \.self) { item in
                    ModeCard(
                        mode: item,
                        isSelected: manager.mode == item,
                        action: {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                manager.setMode(item)
                            }
                        }
                    )
                }
            }

            // Gemini-specific sections only shown when Gemini backup mode is active
            if manager.mode == .geminiCLI {
                // Gemini Model Selector
                VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("Gemini 备用模型")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    let cur = manager.currentModelInfo
                    Text(cur.isFree ? "限额：\(cur.rpd)次/天 · \(cur.rpm)次/分" : "免费层 0 额度（需绑卡）")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(cur.isFree ? QuotaMode.geminiCLI.accentColor : .orange)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(manager.availableModels) { option in
                        Button(action: { manager.setGeminiModel(option.id) }) {
                            VStack(spacing: 1) {
                                Text(option.label)
                                    .font(.system(size: 11, weight: manager.geminiModel == option.id ? .semibold : .regular))
                                    .lineLimit(1)
                                Text(option.isFree ? "\(option.rpd)/天" : "需付费")
                                    .font(.system(size: 9))
                                    .foregroundColor(option.isFree ? .secondary : .orange.opacity(0.85))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                manager.geminiModel == option.id
                                    ? QuotaMode.geminiCLI.accentColor.opacity(0.16)
                                    : Color.primary.opacity(0.05)
                            )
                            .foregroundColor(
                                manager.geminiModel == option.id
                                    ? QuotaMode.geminiCLI.accentColor
                                    : .primary
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(
                                        manager.geminiModel == option.id
                                            ? QuotaMode.geminiCLI.accentColor.opacity(0.55)
                                            : Color.clear,
                                        lineWidth: 1
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(11)
            .background(Color(NSColor.controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            // Real-time Usage & Free-Tier Rate Limits Card
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label("Gemini 免费额度与今日用量", systemImage: "chart.bar.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button(action: { manager.openAIStudioRateLimit() }) {
                        HStack(spacing: 3) {
                            Text("AI Studio 后台")
                                .font(.system(size: 10.5, weight: .medium))
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 10))
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(QuotaMode.geminiCLI.accentColor)
                }

                // Per-model progress rows for all 4 free models
                VStack(spacing: 7) {
                    ForEach(freeModels) { opt in
                        let used = manager.countForModel(opt.id)
                        let rem = manager.remainingForModel(opt)
                        let ratio = manager.ratioForModel(opt)
                        let isCur = opt.id == manager.geminiModel

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(opt.label.replacingOccurrences(of: " 免费", with: ""))
                                    .font(.system(size: 11.5, weight: isCur ? .semibold : .medium))
                                    .foregroundColor(isCur ? QuotaMode.geminiCLI.accentColor : .primary)
                                Text("RPM \(opt.rpm) · TPM \(opt.tpmLabel)")
                                    .font(.system(size: 9.5))
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text("已用 \(used) / 剩 \(rem)")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(rem == 0 ? .red : (isCur ? QuotaMode.geminiCLI.accentColor : .primary))
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.primary.opacity(0.08))
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: isCur
                                                    ? [QuotaMode.geminiCLI.accentColor, Color.cyan]
                                                    : [Color.secondary.opacity(0.55), Color.secondary.opacity(0.35)],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(width: used == 0 ? 0 : max(6, geo.size.width * CGFloat(ratio)))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                }

                Divider().opacity(0.45)

                HStack {
                    Text("今日总调用：\(manager.geminiRequestsToday) 次 · Tokens：\(manager.geminiTokensToday)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("太平洋时间 0 点重置")
                        .font(.system(size: 9.5))
                        .foregroundColor(.secondary.opacity(0.8))
                }
            }
            .padding(11)
            .background(Color(NSColor.controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            // Account & Actions
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(manager.isLoggedIn ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(manager.authStatus)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(manager.isLoggedIn ? .green : .orange)
                        .lineLimit(1)
                    Spacer()
                }

                if let msg = manager.statusBanner {
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundColor(manager.statusSucceeded == true ? .green : (manager.statusSucceeded == false ? .red : .secondary))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if showKeyInput {
                    HStack(spacing: 6) {
                        SecureField("粘贴 Google AI Studio API Key", text: $apiKeyDraft)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                        Button("保存") {
                            manager.saveAPIKey(apiKeyDraft)
                            apiKeyDraft = ""
                            showKeyInput = false
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                HStack(spacing: 8) {
                    Button(action: { showKeyInput.toggle() }) {
                        HStack(spacing: 5) {
                            Image(systemName: "key.fill")
                                .font(.system(size: 11))
                            Text(manager.isLoggedIn ? "更换 API Key" : "填入 API Key")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.bordered)

                    Button(action: { manager.testGeminiAPI() }) {
                        HStack(spacing: 5) {
                            if manager.isTesting {
                                ProgressView()
                                    .controlSize(.small)
                                    .scaleEffect(0.75)
                            } else {
                                Image(systemName: "bolt.horizontal.fill")
                                    .font(.system(size: 11))
                            }
                            Text(manager.isTesting ? "测试中..." : "测试连通")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(QuotaMode.geminiCLI.accentColor)
                    .disabled(manager.isTesting)
                }
            }
                .padding(11)
                .background(Color(NSColor.controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            // Footer
            HStack {
                Text("状态同步：~/.gemini/quota-mode.json")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary.opacity(0.75))
                Spacer()
                Text("实时生效")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.green.opacity(0.85))
            }
        }
        .padding(16)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ModeCard: View {
    let mode: QuotaMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isSelected ? mode.accentColor : Color.primary.opacity(0.07))
                        .frame(width: 36, height: 36)
                    Image(systemName: mode.iconName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(isSelected ? .white : .secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.primary)
                    Text(mode.subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundColor(isSelected ? mode.accentColor : .secondary.opacity(0.35))
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? mode.accentColor.opacity(0.09) : Color(NSColor.controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? mode.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.8 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - App Delegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow?
    var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        setupMainWindow()
        setupStatusBar()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(updateStatusBar),
            name: .quotaModeDidChange,
            object: nil
        )
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if let win = window, !win.isVisible {
            win.makeKeyAndOrderFront(nil)
        }
    }

    private func setupMainWindow() {
        let hosting = NSHostingController(rootView: ContentView())
        let win = NSWindow(contentViewController: hosting)
        win.title = "额度切换器"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.isReleasedWhenClosed = false
        win.setContentSize(hosting.view.fittingSize)
        win.center()
        win.level = .floating
        win.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            win.level = .normal
        }
        self.window = win
        NSApp.activate(ignoringOtherApps: true)
    }

    private func resizeWindowToFit() {
        guard let win = window, let contentView = win.contentView else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let newSize = contentView.fittingSize
            guard newSize.width > 100 && newSize.height > 100 else { return }
            var frame = win.frame
            let oldTop = frame.origin.y + frame.size.height
            let contentRect = win.frameRect(forContentRect: NSRect(origin: .zero, size: newSize))
            frame.size = contentRect.size
            frame.origin.y = oldTop - frame.size.height
            win.setFrame(frame, display: true, animate: true)
        }
    }

    private func setupStatusBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem = item
        updateStatusBar()
    }

    @objc private func updateStatusBar() {
        resizeWindowToFit()
        guard let item = statusItem else { return }
        let current = QuotaManager.shared.mode
        item.button?.title = current == .antigravity ? "🟣 AGY" : "🔵 GEM"

        let menu = NSMenu()
        let agyItem = NSMenuItem(title: "反重力额度（主力）", action: #selector(switchToAGY), keyEquivalent: "1")
        agyItem.state = current == .antigravity ? .on : .off
        agyItem.target = self
        menu.addItem(agyItem)

        let gemItem = NSMenuItem(title: "Gemini 额度（备用）", action: #selector(switchToGemini), keyEquivalent: "2")
        gemItem.state = current == .geminiCLI ? .on : .off
        gemItem.target = self
        menu.addItem(gemItem)

        menu.addItem(NSMenuItem.separator())

        let openItem = NSMenuItem(title: "打开主窗口", action: #selector(showMainWindow), keyEquivalent: "o")
        openItem.target = self
        menu.addItem(openItem)

        let quitItem = NSMenuItem(title: "退出额度切换器", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
    }

    @objc private func switchToAGY() {
        QuotaManager.shared.setMode(.antigravity)
    }

    @objc private func switchToGemini() {
        QuotaManager.shared.setMode(.geminiCLI)
    }

    @objc private func showMainWindow() {
        if window == nil {
            setupMainWindow()
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        QuotaManager.shared.mode = .antigravity
        QuotaManager.shared.saveState()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
