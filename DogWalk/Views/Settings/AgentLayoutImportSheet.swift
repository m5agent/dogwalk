import DogWalkCore
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 零门槛 AI 界面方案粘贴/导入与实时视觉预览页：
/// 无需 Mac、无需 MCP 服务器，直接把 ChatGPT / Claude / DeepSeek / 豆包 / 任意 Agent 的回复复制粘贴进来，自动提取 JSON 并渲染实时效果预览。
struct AgentLayoutImportSheet: View {
    let onApplied: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppSettingsStore.self) private var settings
    @Environment(WalkSessionManager.self) private var session

    @State private var rawText: String = ""
    @State private var parsedResult: ParsedAgentLayoutResult?
    @State private var parseError: String?
    @State private var showJSONFilePicker = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 快捷导入动作条
                    HStack(spacing: 10) {
                        Button {
                            pasteFromClipboard()
                        } label: {
                            Label("从剪贴板粘贴并解析", systemImage: "doc.on.clipboard.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            showJSONFilePicker = true
                        } label: {
                            Label("选文件", systemImage: "folder")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                    }

                    // 文本粘贴区（允许直接粘贴 AI 整段中英文聊天回复，自动抽取 ```json ... ```）
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("AI 回复或 JSON 设计方案")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if !rawText.isEmpty {
                                Button("清空") {
                                    rawText = ""
                                    parsedResult = nil
                                    parseError = nil
                                }
                                .font(.caption)
                            }
                        }

                        TextEditor(text: $rawText)
                            .font(.system(.caption, design: .monospaced))
                            .frame(minHeight: 130, maxHeight: 190)
                            .padding(8)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                            )

                        Text("支持直接粘贴整段 AI 聊天内容（会自动识别其中的 ```json ... ``` 代码块，不需要手动删前后说明文字）。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    if !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && parsedResult == nil {
                        Button("立即解析方案") {
                            runParse()
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if let parseError {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(parseError)
                                .font(.caption)
                                .foregroundStyle(.primary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    // 实时视觉预览卡
                    if let result = parsedResult {
                        previewSection(result)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("粘贴 AI 设计方案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showJSONFilePicker,
                allowedContentTypes: [.json, .plainText],
                allowsMultipleSelection: false
            ) { res in
                if case let .success(urls) = res, let url = urls.first {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    if let content = try? String(contentsOf: url, encoding: .utf8) {
                        rawText = content
                        runParse()
                    } else {
                        parseError = "无法读取所选文件内容。"
                    }
                }
            }
            .onChange(of: rawText) { _, newVal in
                if newVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    parsedResult = nil
                    parseError = nil
                } else if newVal.contains("{") && newVal.contains("}") {
                    runParse()
                }
            }
        }
    }

    private func pasteFromClipboard() {
        if let pasted = UIPasteboard.general.string, !pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rawText = pasted
            runParse()
        } else {
            parseError = "系统剪贴板中没有文本内容，请先从 AI 对话里复制 JSON 方案。"
        }
    }

    private func runParse() {
        do {
            let res = try AgentLayoutJSONExtractor.parse(rawText: rawText, mergingOnto: settings.uiLayout)
            parsedResult = res
            parseError = nil
        } catch {
            parsedResult = nil
            parseError = error.localizedDescription
        }
    }

    private func previewSection(_ result: ParsedAgentLayoutResult) -> some View {
        let previewPalette = DogWalkThemePalette.resolve(spec: result.layout, systemScheme: colorScheme)
        let enabledModules = result.layout.phoneHomeModules.filter(\.enabled)
        let customCardCount = result.layout.customCards?.count ?? 0
        let visibleTabs = result.layout.effectiveNavigationTabs.filter(\.enabled)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("解析成功 · 实时效果预览", systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.green)
                Spacer()
                Text("来自 \(result.designerName)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            // 真实色板与材质迷你样板卡
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.layout.phoneChrome?.homeTitle ?? "带狗去")
                            .font(.headline.bold())
                            .foregroundStyle(previewPalette.primaryText)
                        Text(result.layout.customGreeting ?? "设计风格：\(previewPalette.themeDisplayName)")
                            .font(.caption)
                            .foregroundStyle(previewPalette.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(previewPalette.themeDisplayName)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(previewPalette.innerChip, in: Capsule())
                        .foregroundStyle(previewPalette.accent)
                }

                HStack(spacing: 8) {
                    Text("开始遛狗")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(previewPalette.accent, in: Capsule())
                        .foregroundStyle(previewPalette.onAccent)
                    Text(previewPalette.surfaceStyle.displayName)
                        .font(.caption2)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(previewPalette.innerChip, in: Capsule())
                        .foregroundStyle(previewPalette.primaryText)
                    Text(previewPalette.typography.displayName)
                        .font(.caption2)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(previewPalette.innerChip, in: Capsule())
                        .foregroundStyle(previewPalette.secondaryText)
                }
            }
            .warmCard(previewPalette, padding: 14)
            .padding(12)
            .background {
                if let end = previewPalette.canvasGradientEnd {
                    LinearGradient(colors: [previewPalette.canvas, end], startPoint: .top, endPoint: .bottom)
                } else {
                    previewPalette.canvas
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(previewPalette.cardBorder, lineWidth: 1))
            .fontDesign(previewPalette.fontDesign)

            // 结构变更清单
            VStack(alignment: .leading, spacing: 6) {
                if let note = result.summaryNote, !note.isEmpty {
                    Text("说明：\(note)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("• 视觉：\(previewPalette.themeDisplayName) · \(previewPalette.surfaceStyle.displayName) · \(previewPalette.typography.displayName) · \(previewPalette.density.displayName)")
                Text("• 底部 Tab：\(visibleTabs.map { $0.customTitle ?? $0.kind.defaultTitle }.joined(separator: " / "))")
                Text("• 首页模块：启用 \(enabledModules.count) 项" + (customCardCount > 0 ? "（含 \(customCardCount) 张原创自定义卡片）" : ""))
                Text("• Apple Watch：\(result.layout.watchLayout.effectivePageOrder.map(\.displayName).joined(separator: "→")) · 按钮 \(result.layout.watchLayout.quickButtons.map { result.layout.watchLayout.label(for: $0) }.joined(separator: "/"))")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Button {
                settings.applyAgentLayout(result.layout, designer: result.designerName)
                session.syncDogsCatalogToWatch()
                AgentExportService.shared.scheduleSync(context: context, settings: settings)
                onApplied()
                dismiss()
            } label: {
                Label("立即应用到手机与手表（保留上一版可撤销）", systemImage: "sparkles")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(previewPalette.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(previewPalette.onAccent)
            }
            .buttonStyle(.plain)
        }
    }
}
