import Foundation

/// Remote Config keys (spec section 4) with in-app defaults. The app behaves identically with
/// these defaults when Firebase is not configured.
struct RemoteSettings: Equatable, Sendable {
    /// Billing-free Spark text model (docs/research.md, "Spark text models").
    var cloudModelName = "gemini-3.5-flash-lite"
    /// Tried once when the main model answers 429 (daily free quota spent) or 5xx. gemini-4-hydrogen
    /// ran out of its free daily quota on 2026-11-29. flash-lite leads because the same URL context
    /// Explain took 3.3 s on it against 70 s on gemini-3.5-flash (measured 2026-11-29).
    var cloudModelFallback = "gemini-3.5-flash"
    var onDeviceEnabled = true
    var cloudExplainEnabled = true
    var chunkLines = MatchPrompt.defaultChunk
    var verdictCopyNone = "No listed allergens — still ask"
    var warningBanner = ""
    var explainTool = ExplainTool.urlContext

    static let defaults = RemoteSettings()

    enum Key: String, CaseIterable {
        case cloudModelName = "cloud_model_name"
        case cloudModelFallback = "cloud_model_fallback"
        case onDeviceEnabled = "on_device_enabled"
        case cloudExplainEnabled = "cloud_explain_enabled"
        case chunkLines = "chunk_lines"
        case verdictCopyNone = "verdict_copy_none"
        case warningBanner = "warning_banner"
        case explainTool = "explain_tool"
    }

    /// Defaults dictionary handed to `RemoteConfig.setDefaults`.
    var asDefaults: [String: NSObject] {
        [
            Key.cloudModelName.rawValue: cloudModelName as NSString,
            Key.cloudModelFallback.rawValue: cloudModelFallback as NSString,
            Key.onDeviceEnabled.rawValue: NSNumber(value: onDeviceEnabled),
            Key.cloudExplainEnabled.rawValue: NSNumber(value: cloudExplainEnabled),
            Key.chunkLines.rawValue: NSNumber(value: chunkLines),
            Key.verdictCopyNone.rawValue: verdictCopyNone as NSString,
            Key.warningBanner.rawValue: warningBanner as NSString,
            Key.explainTool.rawValue: explainTool.rawValue as NSString,
        ]
    }

    /// Guards against a bad remote value: the "still ask" copy must never be replaced by
    /// something that drops the "ask" or says "safe".
    static func sanitizedVerdictCopy(_ s: String) -> String {
        let lower = s.lowercased()
        if s.isEmpty || !lower.contains("ask") || lower.range(of: #"\bsafe\b"#, options: .regularExpression) != nil {
            return defaults.verdictCopyNone
        }
        return s
    }
}

/// Remote Config `explain_tool`: the tool the cloud Explain gives the model. `url_context` works on
/// the free tier; `google_search` has no free-tier grounding quota and stays off until a paid tier.
enum ExplainTool: String, Sendable {
    case urlContext = "url_context"
    case googleSearch = "google_search"

    /// Anything unknown falls back to the free-tier tool.
    init(remote s: String) { self = ExplainTool(rawValue: s) ?? .urlContext }
}
