import Foundation

public struct ParsedAgentLayoutResult: Sendable {
    public let layout: AgentUILayoutSpec
    public let designerName: String
    public let summaryNote: String?

    public init(layout: AgentUILayoutSpec, designerName: String, summaryNote: String?) {
        self.layout = layout
        self.designerName = designerName
        self.summaryNote = summaryNote
    }
}

public enum AgentLayoutParseError: LocalizedError, Sendable {
    case emptyInput
    case noJSONFound
    case invalidJSON(String)
    case unsupportedPayload

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "剪贴板或输入内容为空，请先复制 AI 输出的设计方案。"
        case .noJSONFound:
            return "未在粘贴内容中找到 JSON 代码块（请确保 AI 输出了完整的 `{ ... }` 设计 JSON）。"
        case .invalidJSON(let detail):
            return "JSON 格式有误，无法解析：\(detail)"
        case .unsupportedPayload:
            return "这段 JSON 不包含可识别的「带狗去」主题或布局字段（如 theme、themeTokens、phoneHomeModules、navigationTabs、customCards 或 watchLayout）。"
        }
    }
}

/// 智能提取并解析任意 AI/Agent（ChatGPT / Claude / DeepSeek / 豆包 / 本地 Agent）聊天回复中的界面设计 JSON。
///
/// 零配置、无需 MCP 服务器：
/// - 支持从带中文说明的整段聊天回复中自动抽取 ```json ... ``` 或最外层 `{ ... }`；
/// - 兼容 3 种格式：直接 `AgentUILayoutSpec` JSON、`AgentInboxProposal` 包装格式、以及 snake_case 字段命名；
/// - 基于 `baseLayout` 做增量合并（Agent 没写到的字段保留用户原有配置），再执行严格 `sanitized()` 兜底。
public enum AgentLayoutJSONExtractor {
    private static let maxInputChars = 256 * 1024

    public static func parse(
        rawText: String,
        mergingOnto baseLayout: AgentUILayoutSpec = .default
    ) throws -> ParsedAgentLayoutResult {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AgentLayoutParseError.emptyInput }
        guard trimmed.count <= maxInputChars else {
            throw AgentLayoutParseError.invalidJSON("内容过长（超过 256 KB 上限）")
        }

        let jsonCandidates = extractJSONCandidates(from: trimmed)
        guard !jsonCandidates.isEmpty else {
            throw AgentLayoutParseError.noJSONFound
        }

        var lastError: Error?
        for candidate in jsonCandidates {
            do {
                return try decodeCandidate(candidate, mergingOnto: baseLayout)
            } catch {
                lastError = error
            }
        }
        if let parseErr = lastError as? AgentLayoutParseError {
            throw parseErr
        }
        throw AgentLayoutParseError.invalidJSON(lastError?.localizedDescription ?? "未知解析错误")
    }

    private static func decodeCandidate(
        _ jsonText: String,
        mergingOnto baseLayout: AgentUILayoutSpec
    ) throws -> ParsedAgentLayoutResult {
        guard let rawData = jsonText.data(using: .utf8) else {
            throw AgentLayoutParseError.invalidJSON("非 UTF-8 文本")
        }
        let anyObj: Any
        do {
            anyObj = try JSONSerialization.jsonObject(with: rawData, options: [])
        } catch {
            throw AgentLayoutParseError.invalidJSON(error.localizedDescription)
        }
        guard let rootDict = anyObj as? [String: Any] else {
            throw AgentLayoutParseError.invalidJSON("根节点必须是 JSON 对象 `{ ... }`")
        }

        // 1. 若是 AgentInboxProposal 外壳（含 uiLayout / ui_layout 字段），自动拆壳
        let designer = (rootDict["proposedBy"] as? String)
            ?? (rootDict["proposed_by"] as? String)
            ?? (rootDict["designedBy"] as? String)
            ?? (rootDict["designed_by"] as? String)
        let summaryNote = (rootDict["text"] as? String) ?? (rootDict["reason"] as? String)

        let rawLayoutDict: [String: Any]
        if let nested = (rootDict["uiLayout"] as? [String: Any]) ?? (rootDict["ui_layout"] as? [String: Any]) {
            rawLayoutDict = nested
        } else {
            rawLayoutDict = rootDict
        }

        // 2. 兼容 snake_case 与 camelCase 键名归一化
        let normalized = normalizeLayoutKeys(rawLayoutDict)
        let recognizedKeys: Set<String> = [
            "theme", "customAccentHex", "cornerStyle", "customGreeting", "agentBriefing",
            "phoneHomeModules", "watchLayout", "themeTokens", "navigationTabs", "defaultTab",
            "phoneChrome", "customCards", "designedBy"
        ]
        if Set(normalized.keys).isDisjoint(with: recognizedKeys) {
            throw AgentLayoutParseError.unsupportedPayload
        }

        // 3. 以用户当前配置为底稿增量合并（防止 AI 只给 themeTokens 时意外重置手表或首页其他项）
        let encoder = DogWalkJSON.makeEncoder(prettyPrinted: false)
        let baseData = try encoder.encode(baseLayout)
        var merged = (try JSONSerialization.jsonObject(with: baseData) as? [String: Any]) ?? [:]
        for (k, v) in normalized {
            if k == "watchLayout", let baseWatch = merged["watchLayout"] as? [String: Any], let newWatch = v as? [String: Any] {
                var w = baseWatch
                for (wk, wv) in newWatch { w[wk] = wv }
                merged["watchLayout"] = w
            } else if k == "themeTokens", let baseTokens = merged["themeTokens"] as? [String: Any], let newTokens = v as? [String: Any] {
                var t = baseTokens
                for (tk, tv) in newTokens { t[tk] = tv }
                merged["themeTokens"] = t
            } else {
                merged[k] = v
            }
        }
        merged["schemaVersion"] = "2.0"

        let mergedData = try JSONSerialization.data(withJSONObject: merged, options: [])
        var decoded = try DogWalkJSON.makeDecoder().decode(AgentUILayoutSpec.self, from: mergedData)
        let finalDesigner = (designer?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? decoded.designedBy
            ?? "AI 助手"
        decoded.designedBy = finalDesigner
        decoded.updatedAt = .now

        return ParsedAgentLayoutResult(
            layout: decoded.sanitized(),
            designerName: finalDesigner,
            summaryNote: summaryNote?.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// 将常见的 snake_case 顶层/嵌套键名映射为 `AgentUILayoutSpec` 的标准 camelCase 键名。
    private static func normalizeLayoutKeys(_ input: [String: Any]) -> [String: Any] {
        let topMap: [String: String] = [
            "schema_version": "schemaVersion",
            "custom_accent_hex": "customAccentHex",
            "corner_style": "cornerStyle",
            "custom_greeting": "customGreeting",
            "agent_briefing": "agentBriefing",
            "phone_home_modules": "phoneHomeModules",
            "watch_layout": "watchLayout",
            "designed_by": "designedBy",
            "theme_tokens": "themeTokens",
            "navigation_tabs": "navigationTabs",
            "default_tab": "defaultTab",
            "phone_chrome": "phoneChrome",
            "custom_cards": "customCards",
            "updated_at": "updatedAt"
        ]
        var out: [String: Any] = [:]
        for (k, v) in input {
            let mapped = topMap[k] ?? k
            out[mapped] = v
        }

        // 兼容 MCP 风格的扁平 watch_* / briefing_* 字段
        var watchDict = (out["watchLayout"] as? [String: Any]) ?? [:]
        let flatWatchMap: [String: String] = [
            "watch_default_page": "defaultActivePage",
            "watch_quick_buttons": "quickButtons",
            "watch_primary_metrics": "primaryMetrics",
            "watch_quick_social_titles": "quickSocialTitles",
            "watch_idle_tip": "idleTipText",
            "watch_accent_hex": "accentHex",
            "watch_background_hex": "backgroundHex",
            "watch_page_order": "pageOrder",
            "watch_button_labels": "buttonLabels",
            "watch_idle_headline": "idleHeadline",
            "watch_show_idle_tip": "showIdleTip",
            "watch_compact_metrics": "compactMetrics"
        ]
        var touchedWatch = false
        for (flatKey, nestedKey) in flatWatchMap {
            if let val = out.removeValue(forKey: flatKey) {
                watchDict[nestedKey] = val
                touchedWatch = true
            }
        }
        if touchedWatch {
            out["watchLayout"] = watchDict
        }

        if let bTitle = out.removeValue(forKey: "briefing_title") as? String,
           let bMsg = out.removeValue(forKey: "briefing_message") as? String {
            var briefing: [String: Any] = [
                "title": bTitle,
                "message": bMsg,
                "updatedBy": (out["designedBy"] as? String) ?? "AI 助手",
                "updatedAt": ISO8601DateFormatter().string(from: .now)
            ]
            if let badge = out.removeValue(forKey: "briefing_badge") as? String {
                briefing["badge"] = badge
            }
            out["agentBriefing"] = briefing
        }

        return out
    }

    /// 从任意混排文本中提取候选 JSON 对象（优先 ```json 代码块，其次扫描最外层平衡 `{ ... }`）。
    private static func extractJSONCandidates(from text: String) -> [String] {
        var candidates: [String] = []

        // 1. 提取所有 Markdown fenced code blocks (```json ... ``` 或 ``` ... ```)
        let lines = text.components(separatedBy: .newlines)
        var inFence = false
        var buffer: [String] = []
        for line in lines {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") {
                if inFence {
                    let block = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    if block.hasPrefix("{") && block.hasSuffix("}") {
                        candidates.append(block)
                    }
                    buffer = []
                    inFence = false
                } else {
                    inFence = true
                    buffer = []
                }
            } else if inFence {
                buffer.append(line)
            }
        }

        // 2. 扫描文本中最外层配对的 `{ ... }`（正确跳过双引号字符串与转义字符）
        if let balanced = extractOutermostBracedJSON(from: text), !candidates.contains(balanced) {
            candidates.append(balanced)
        }
        return candidates
    }

    private static func extractOutermostBracedJSON(from text: String) -> String? {
        var startIndex: String.Index?
        var depth = 0
        var inString = false
        var escaped = false

        var idx = text.startIndex
        while idx < text.endIndex {
            let ch = text[idx]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    inString = true
                } else if ch == "{" {
                    if depth == 0 { startIndex = idx }
                    depth += 1
                } else if ch == "}" {
                    if depth > 0 {
                        depth -= 1
                        if depth == 0, let start = startIndex {
                            return String(text[start...idx])
                        }
                    }
                }
            }
            idx = text.index(after: idx)
        }
        return nil
    }
}
