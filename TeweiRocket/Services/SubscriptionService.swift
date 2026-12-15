import Foundation

/// 订阅 URL 拉取：支持 base64 与明文多行、Clash YAML、sing-box JSON，
/// 解析交给 NodeLinkParser.parseMany。
enum SubscriptionService {
    struct FetchResult {
        var result: NodeParseResult
        var suggestedName: String
    }

    enum FetchError: LocalizedError {
        case invalidURL
        case httpStatus(Int)
        case emptyBody

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "订阅地址无效，请检查 URL"
            case .httpStatus(let code): return "订阅服务器返回 HTTP \(code)"
            case .emptyBody: return "订阅内容为空"
            }
        }
    }

    static func fetch(urlText: String) async throws -> FetchResult {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw FetchError.invalidURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        // 不少机场按 UA 区分返回格式；用通用 UA 拿 base64/明文订阅。
        request.setValue("TeweiRocket/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw FetchError.httpStatus(http.statusCode)
        }
        guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else {
            throw FetchError.emptyBody
        }
        let parsed = NodeLinkParser.parseMany(text)
        var name = url.host ?? "订阅"
        // subscription-userinfo / profile-title 头（部分机场提供）
        if let http = response as? HTTPURLResponse,
           let title = http.value(forHTTPHeaderField: "profile-title"), !title.isEmpty {
            name = NodeLinkParser.base64DecodeString(
                title.replacingOccurrences(of: "base64:", with: "")) ?? title
        }
        return FetchResult(result: parsed, suggestedName: name)
    }
}
