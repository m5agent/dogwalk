import Foundation

public enum PrivacyRedactor {
    /// 按用户设置的 Agent 隐私级别对单条遛狗记录做脱敏。
    public static func redact(
        walk: WalkRecordDTO,
        settings: AgentPrivacySettings
    ) -> WalkRecordDTO {
        var copy = walk

        if !settings.includePottyEvents {
            copy.events.removeAll { $0.type == .pee || $0.type == .poop }
        }
        if !settings.includeSocialization {
            copy.events.removeAll { $0.type == .social }
        }

        switch settings.mode {
        case .exact:
            if !settings.includeRoutes {
                copy.points = []
            }
            return copy

        case .placeNameOnly:
            copy.points = []
            copy.events = copy.events.map { event in
                var e = event
                e.latitude = nil
                e.longitude = nil
                return e
            }
            return copy

        case .homeRadius:
            guard let home = settings.homeCenter, settings.homeRadiusMeters > 0 else {
                if !settings.includeRoutes { copy.points = [] }
                return copy
            }
            if settings.includeRoutes {
                copy.points = copy.points.filter { point in
                    let coord = GeoCoordinate(latitude: point.latitude, longitude: point.longitude)
                    return GeoMath.distanceMeters(from: home, to: coord) > settings.homeRadiusMeters
                }
            } else {
                copy.points = []
            }
            copy.events = copy.events.map { event in
                var e = event
                if let lat = e.latitude, let lon = e.longitude {
                    let coord = GeoCoordinate(latitude: lat, longitude: lon)
                    if GeoMath.distanceMeters(from: home, to: coord) <= settings.homeRadiusMeters {
                        e.latitude = nil
                        e.longitude = nil
                    }
                }
                return e
            }
            return copy
        }
    }

    public static func renderWalkMarkdown(
        walk: WalkRecordDTO,
        dogNamesByID: [UUID: String],
        socialTitlesByID: [UUID: String] = [:]
    ) -> String {
        let dogsText = walk.dogIDs.compactMap { dogNamesByID[$0] }.joined(separator: "、")
        let title = walk.placeName ?? walk.cityName ?? "遛狗记录"
        let dateStr = ChineseFormat.dateTime(walk.startDate)
        let durationStr = ChineseFormat.duration(TimeInterval(walk.activeSeconds))
        let distStr = ChineseFormat.distance(walk.distanceMeters)

        var lines: [String] = [
            "# \(title)（\(dateStr)）",
            "",
            "- **记录 ID**：`\(walk.id.uuidString)`",
            "- **狗狗**：\(dogsText.isEmpty ? "未指定" : dogsText)",
            "- **遛狗人**：\(walk.walkerName)",
            "- **来源**：\(walk.source.displayName)",
            "- **时长**：\(durationStr)",
            "- **距离**：\(distStr)"
        ]
        if let city = walk.cityName, !city.isEmpty {
            lines.append("- **城市**：\(city)")
        }
        if let hr = walk.averageHeartRate {
            lines.append("- **人端平均心率**：\(ChineseFormat.heartRate(hr))")
        }
        if let note = walk.note, !note.isEmpty {
            lines.append("")
            lines.append("## 备注")
            lines.append(note)
        }
        if !walk.events.isEmpty {
            lines.append("")
            lines.append("## 过程事件（共 \(walk.events.count) 条）")
            for event in walk.events.sorted(by: { $0.timestamp < $1.timestamp }) {
                let t = ChineseFormat.timeOnly(event.timestamp)
                var desc = "- \(t) **\(event.type.displayName)**"
                if let score = event.stoolScore, let info = StoolScoreInfo.info(for: score) {
                    desc += "（\(info.label)）"
                }
                if let itemID = event.socialItemID, let title = socialTitlesByID[itemID] {
                    desc += "：\(title)"
                }
                if let reaction = event.reaction {
                    desc += " [\(reaction.displayName)]"
                }
                if let note = event.note, !note.isEmpty {
                    desc += " — \(note)"
                }
                lines.append(desc)
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func renderLLMsGuide() -> String {
        """
        # 带狗去（DogWalk）Agent 数据目录说明

        本目录由 iOS App「带狗去（DogWalk）」按 Open Format v\(DogWalkSchema.version) 原子增量写出。
        数据完全保存在用户本机或用户授权的文件目录中。**Agent 仅可读取以下文件，不得直接改写主数据文件；如需提出记录建议，仅可往 `inbox/` 目录写入 JSON 草案等待用户在 App 内确认。**

        ## 目录结构
        - `manifest.json`：格式版本、导出时间、隐私脱敏级别与开放的数据类别。
        - `index.json`：全部遛狗记录的轻量索引（建议先读此文件再按需加载具体记录）。
        - `dogs.json`：狗狗档案与能量等级/生日。
        - `places.json`：常去地点聚类统计。
        - `stats/daily.json`：按自然日聚合的遛狗次数、时长、距离与排泄次数。
        - `walks/YYYY/MM/<walkID>.json`：单次遛狗完整结构化记录（元数据、事件、脱敏后轨迹点）。
        - `walks/YYYY/MM/<walkID>.md`：单次遛狗的自然语言 Markdown 摘要，适合直接送入大模型上下文。
        - `walks/YYYY/MM/<walkID>.gpx`：标准 GPX 1.1 轨迹（仅在开启轨迹导出且非“仅地点名”模式时生成）。
        - `trips/<tripID>.json`：狗狗旅行日记。
        - `weights.json`：体重历史记录。
        - `socialization.json`：社会化清单与正向接触进度。
        - `ui_layout.json`：当前 iPhone 首页模块编排、视觉主题、Agent 每日贴士卡以及 Apple Watch 快捷按钮与社会化置顶清单（声明式布局规范）。
        - `inbox/<proposalID>.json`：Agent 写入提议目录（支持记录草案与 `kind = "uiLayout"` 界面编排草案，由用户在 App 设置页审核采纳）。

        ## 重要口径说明
        - 轨迹与时长测得的是人的步行数据，不是狗自由奔跑的实际里程，汇报时请表述为「遛狗时长/路线」。
        - 若 `manifest.json` 显示 `privacyMode` 为 `homeRadius`，家附近的轨迹点与事件坐标已自动隐藏，缺失起终点属正常保护行为。
        """
    }
}
