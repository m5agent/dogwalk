import Foundation

public enum GPXCodec {
    public enum GPXError: Error, LocalizedError {
        case emptyTrack
        case invalidXML

        public var errorDescription: String? {
            switch self {
            case .emptyTrack: "GPX 文件中未找到有效轨迹点。"
            case .invalidXML: "GPX XML 格式无法解析。"
            }
        }
    }

    public static func exportGPX(for walk: WalkRecordDTO) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let title = xmlEscape(walk.placeName ?? "遛狗记录")
        var lines: [String] = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<gpx version="1.1" creator="带狗去 (DogWalk)" xmlns="http://www.topografix.com/GPX/1/1">"#,
            "  <metadata>",
            "    <name>\(title)</name>",
            "    <time>\(formatter.string(from: walk.startDate))</time>",
            "  </metadata>"
        ]

        // 导出的事件点作为 GPX Waypoint
        for event in walk.events {
            guard let lat = event.latitude, let lon = event.longitude else { continue }
            lines.append(#"  <wpt lat="\#(formatCoord(lat))" lon="\#(formatCoord(lon))">"#)
            lines.append("    <time>\(formatter.string(from: event.timestamp))</time>")
            lines.append("    <name>\(xmlEscape(event.type.displayName))</name>")
            if let note = event.note, !note.isEmpty {
                lines.append("    <desc>\(xmlEscape(note))</desc>")
            }
            lines.append("    <type>\(xmlEscape(event.type.rawValue))</type>")
            lines.append("  </wpt>")
        }

        lines.append("  <trk>")
        lines.append("    <name>\(title)</name>")
        lines.append("    <trkseg>")
        for point in walk.points {
            let pointDate = walk.startDate.addingTimeInterval(point.timestampOffsetSeconds)
            lines.append(#"      <trkpt lat="\#(formatCoord(point.latitude))" lon="\#(formatCoord(point.longitude))">"#)
            if let alt = point.altitude {
                lines.append("        <ele>\(String(format: "%.1f", alt))</ele>")
            }
            lines.append("        <time>\(formatter.string(from: pointDate))</time>")
            lines.append("      </trkpt>")
        }
        lines.append("    </trkseg>")
        lines.append("  </trk>")
        lines.append("</gpx>")
        return lines.joined(separator: "\n")
    }

    public static func parseGPX(data: Data, defaultWalkerName: String = "外部导入") throws -> WalkRecordDTO {
        let delegate = GPXParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw GPXError.invalidXML
        }
        guard !delegate.rawPoints.isEmpty else {
            throw GPXError.emptyTrack
        }

        let sortedRaw = delegate.rawPoints.sorted { ($0.time ?? .distantPast) < ($1.time ?? .distantPast) }
        let start = sortedRaw.first?.time ?? Date()
        let end = sortedRaw.last?.time ?? start

        let points: [RoutePoint] = sortedRaw.enumerated().map { idx, raw in
            let offset: Double
            if let t = raw.time {
                offset = max(0, t.timeIntervalSince(start))
            } else {
                offset = Double(idx * 5)
            }
            return RoutePoint(
                timestampOffsetSeconds: offset,
                latitude: raw.lat,
                longitude: raw.lon,
                horizontalAccuracy: 10,
                altitude: raw.ele
            )
        }

        let distance = GeoMath.totalDistanceMeters(points: points)
        let activeSeconds = max(Int(end.timeIntervalSince(start)), points.count > 1 ? Int(points.last!.timestampOffsetSeconds) : 0)
        let walkID = UUID()

        let events: [WalkEventDTO] = delegate.waypoints.compactMap { wp in
            let type = WalkEventType(rawValue: wp.type ?? "") ?? .note
            return WalkEventDTO(
                walkID: walkID,
                type: type,
                timestamp: wp.time ?? start,
                latitude: wp.lat,
                longitude: wp.lon,
                note: wp.desc ?? wp.name
            )
        }

        return WalkRecordDTO(
            id: walkID,
            startDate: start,
            endDate: end > start ? end : start.addingTimeInterval(Double(activeSeconds)),
            activeSeconds: activeSeconds,
            distanceMeters: distance,
            source: .importFile,
            walkerName: defaultWalkerName,
            placeName: delegate.trackName,
            events: events,
            points: points
        )
    }

    private static func formatCoord(_ value: Double) -> String {
        String(format: "%.6f", value)
    }

    private static func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

private final class GPXParserDelegate: NSObject, XMLParserDelegate {
    struct RawPoint {
        var lat: Double
        var lon: Double
        var ele: Double?
        var time: Date?
    }

    struct RawWaypoint {
        var lat: Double
        var lon: Double
        var name: String?
        var desc: String?
        var type: String?
        var time: Date?
    }

    var trackName: String?
    var rawPoints: [RawPoint] = []
    var waypoints: [RawWaypoint] = []

    private var currentElement = ""
    private var currentText = ""
    private var insideTrkpt = false
    private var insideWpt = false
    private var insideTrk = false
    private var currentPoint: RawPoint?
    private var currentWaypoint: RawWaypoint?

    private let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private let isoStandard: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private func parseDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return isoFractional.date(from: trimmed) ?? isoStandard.date(from: trimmed)
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName
        currentText = ""
        switch elementName {
        case "trk":
            insideTrk = true
        case "trkpt":
            if let latStr = attributeDict["lat"], let lonStr = attributeDict["lon"],
               let lat = Double(latStr), let lon = Double(lonStr) {
                insideTrkpt = true
                currentPoint = RawPoint(lat: lat, lon: lon)
            }
        case "wpt":
            if let latStr = attributeDict["lat"], let lonStr = attributeDict["lon"],
               let lat = Double(latStr), let lon = Double(lonStr) {
                insideWpt = true
                currentWaypoint = RawWaypoint(lat: lat, lon: lon)
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if insideTrkpt {
            switch elementName {
            case "ele":
                currentPoint?.ele = Double(trimmed)
            case "time":
                currentPoint?.time = parseDate(trimmed)
            case "trkpt":
                if let p = currentPoint {
                    rawPoints.append(p)
                }
                currentPoint = nil
                insideTrkpt = false
            default:
                break
            }
        } else if insideWpt {
            switch elementName {
            case "name":
                currentWaypoint?.name = trimmed
            case "desc":
                currentWaypoint?.desc = trimmed
            case "type":
                currentWaypoint?.type = trimmed
            case "time":
                currentWaypoint?.time = parseDate(trimmed)
            case "wpt":
                if let wp = currentWaypoint {
                    waypoints.append(wp)
                }
                currentWaypoint = nil
                insideWpt = false
            default:
                break
            }
        } else if insideTrk {
            if elementName == "name", trackName == nil, !trimmed.isEmpty {
                trackName = trimmed
            } else if elementName == "trk" {
                insideTrk = false
            }
        }
        currentText = ""
    }
}
