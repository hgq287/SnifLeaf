//
//  TrafficCategory.swift
//  SnifLeafDomain
//
//  Domain entity with no framework or database coupling.
//

import Foundation

public enum TrafficCategory: String, Codable, CaseIterable, Sendable {
    case unknown = "Unknown"
    case others = "Others"
    case api = "API"
    case auth = "Auth"
    case graphql = "GraphQL"
    case analytics = "Analytics"
    case media = "Media"
    case staticAsset = "Static"
    case webSocket = "WebSocket"
    case videoStreaming = "Video Streaming"
    case email = "Email"
    case calendars = "Calendars"
    case callChat = "Call/Chat"
    case newsAndInformation = "News & Information"
    case socialMedia = "Social Media"
    case shopping = "Shopping"
    case productivity = "Productivity"
    case security = "Security/VPN"
    case fileTransfer = "File Transfer"
    case googleServices = "Google Services"
    case gaming = "Gaming"
    case systemUpdates = "System Updates"
    case advertisement = "Advertisement"
    case iotDevice = "IoT Device"
    case p2p = "Peer-to-Peer"

    public static func fromString(_ string: String) -> TrafficCategory {
        if let exact = TrafficCategory(rawValue: string) {
            return exact
        }
        // Keep older saved category names readable without crashing.
        switch string {
        case "API Call (JSON)":
            return .api
        case "Socket":
            return .webSocket
        case "Flo Web", "Flo App", "Flo Agile Orders", "Sorts Endpoints":
            return .others
        default:
            return .unknown
        }
    }
}
