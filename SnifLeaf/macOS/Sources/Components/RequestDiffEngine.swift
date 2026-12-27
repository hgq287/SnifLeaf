//
//  RequestDiffEngine.swift
//  SnifLeaf-macOS
//
//  Pure diff engine that compares two LogEntry exchanges: status, latency delta,
//  size delta, header changes, and line-by-line body diffs.
//

import Foundation
import SnifLeafDomain

enum DiffChangeKind: String, Equatable, Sendable {
    case unchanged
    case added
    case removed
    case changed
}

struct HeaderDiffRow: Identifiable, Equatable, Sendable {
    var id: String { name.lowercased() }
    let name: String
    let leftValue: String?
    let rightValue: String?
    let kind: DiffChangeKind
}

struct BodyDiffLine: Identifiable, Equatable, Sendable {
    let id: Int
    let kind: DiffChangeKind
    let leftLineNumber: Int?
    let rightLineNumber: Int?
    let text: String
}

struct RequestDiffResult: Equatable, Sendable {
    let leftTitle: String
    let rightTitle: String
    let leftStatus: Int
    let rightStatus: Int
    let latencyDeltaSeconds: Double
    let requestSizeDeltaBytes: Int
    let responseSizeDeltaBytes: Int
    let requestHeaderDiffs: [HeaderDiffRow]
    let responseHeaderDiffs: [HeaderDiffRow]
    let requestBodyDiff: [BodyDiffLine]
    let responseBodyDiff: [BodyDiffLine]
    let bodiesTruncated: Bool
}

enum RequestDiffEngine {
    static let maxDiffLines = 600

    static func compare(left: SnifLeafDomain.LogEntry, right: SnifLeafDomain.LogEntry) -> RequestDiffResult {
        let reqHeaders = diffHeaders(leftJSON: left.requestHeaders, rightJSON: right.requestHeaders)
        let resHeaders = diffHeaders(leftJSON: left.responseHeaders, rightJSON: right.responseHeaders)

        let leftReqText = normalizedBodyText(left.requestBodyContent)
        let rightReqText = normalizedBodyText(right.requestBodyContent)
        let (reqBodyLines, reqTruncated) = diffLines(left: leftReqText, right: rightReqText)

        let leftResText = normalizedBodyText(left.responseBodyContent)
        let rightResText = normalizedBodyText(right.responseBodyContent)
        let (resBodyLines, resTruncated) = diffLines(left: leftResText, right: rightResText)

        return RequestDiffResult(
            leftTitle: "\(left.method.uppercased()) \(left.path ?? left.url)",
            rightTitle: "\(right.method.uppercased()) \(right.path ?? right.url)",
            leftStatus: left.statusCode,
            rightStatus: right.statusCode,
            latencyDeltaSeconds: right.latency - left.latency,
            requestSizeDeltaBytes: right.requestSize - left.requestSize,
            responseSizeDeltaBytes: right.responseSize - left.responseSize,
            requestHeaderDiffs: reqHeaders,
            responseHeaderDiffs: resHeaders,
            requestBodyDiff: reqBodyLines,
            responseBodyDiff: resBodyLines,
            bodiesTruncated: reqTruncated || resTruncated
        )
    }

    static func diffHeaders(leftJSON: String?, rightJSON: String?) -> [HeaderDiffRow] {
        let leftMap = parseHeaders(leftJSON)
        let rightMap = parseHeaders(rightJSON)

        var displayNames: [String: String] = [:]
        for (k, _) in leftMap { displayNames[k.lowercased()] = k }
        for (k, _) in rightMap where displayNames[k.lowercased()] == nil { displayNames[k.lowercased()] = k }

        let leftLower = Dictionary(uniqueKeysWithValues: leftMap.map { ($0.key.lowercased(), $0.value) })
        let rightLower = Dictionary(uniqueKeysWithValues: rightMap.map { ($0.key.lowercased(), $0.value) })

        return displayNames.keys.sorted().map { lowerKey in
            let name = displayNames[lowerKey] ?? lowerKey
            let l = leftLower[lowerKey]
            let r = rightLower[lowerKey]
            let kind: DiffChangeKind
            switch (l, r) {
            case (nil, .some): kind = .added
            case (.some, nil): kind = .removed
            case let (.some(lv), .some(rv)): kind = lv == rv ? .unchanged : .changed
            case (nil, nil): kind = .unchanged
            }
            return HeaderDiffRow(name: name, leftValue: l, rightValue: r, kind: kind)
        }
    }

    static func diffLines(left: String, right: String) -> ([BodyDiffLine], Bool) {
        if left.isEmpty && right.isEmpty {
            return ([], false)
        }
        let allLeft = left.isEmpty ? [] : left.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let allRight = right.isEmpty ? [] : right.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let truncated = allLeft.count > maxDiffLines || allRight.count > maxDiffLines
        let leftLines = Array(allLeft.prefix(maxDiffLines))
        let rightLines = Array(allRight.prefix(maxDiffLines))

        let diff = rightLines.difference(from: leftLines)
        var removedOffsets = Set<Int>()
        var insertedMap: [Int: String] = [:]
        for change in diff {
            switch change {
            case .remove(let offset, _, _):
                removedOffsets.insert(offset)
            case .insert(let offset, let element, _):
                insertedMap[offset] = element
            }
        }

        var result: [BodyDiffLine] = []
        var lIdx = 0
        var rIdx = 0
        var rowID = 0

        while lIdx < leftLines.count || rIdx < rightLines.count {
            if lIdx < leftLines.count && removedOffsets.contains(lIdx) {
                result.append(BodyDiffLine(id: rowID, kind: .removed, leftLineNumber: lIdx + 1, rightLineNumber: nil, text: leftLines[lIdx]))
                rowID += 1
                lIdx += 1
            } else if rIdx < rightLines.count && insertedMap[rIdx] != nil {
                result.append(BodyDiffLine(id: rowID, kind: .added, leftLineNumber: nil, rightLineNumber: rIdx + 1, text: rightLines[rIdx]))
                rowID += 1
                rIdx += 1
            } else if lIdx < leftLines.count && rIdx < rightLines.count {
                result.append(BodyDiffLine(id: rowID, kind: .unchanged, leftLineNumber: lIdx + 1, rightLineNumber: rIdx + 1, text: leftLines[lIdx]))
                rowID += 1
                lIdx += 1
                rIdx += 1
            } else if lIdx < leftLines.count {
                result.append(BodyDiffLine(id: rowID, kind: .removed, leftLineNumber: lIdx + 1, rightLineNumber: nil, text: leftLines[lIdx]))
                rowID += 1
                lIdx += 1
            } else {
                result.append(BodyDiffLine(id: rowID, kind: .added, leftLineNumber: nil, rightLineNumber: rIdx + 1, text: rightLines[rIdx]))
                rowID += 1
                rIdx += 1
            }
        }

        return (result, truncated)
    }

    private static func normalizedBodyText(_ data: Data?) -> String {
        guard let data, !data.isEmpty else { return "" }
        guard let text = String(data: data, encoding: .utf8) else {
            return "[binary body: \(data.count) bytes]"
        }
        return JSONPrettyPrinter.prettyPrinted(text) ?? text
    }

    private static func parseHeaders(_ jsonString: String?) -> [String: String] {
        guard let jsonString,
              let data = jsonString.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        var out: [String: String] = [:]
        for (k, v) in dict {
            out[k] = "\(v)"
        }
        return out
    }
}
