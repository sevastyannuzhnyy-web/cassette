// Moozig — based on Cassette, music client for Subsonic/OpenSubsonic servers
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

/// Сессии к серверу пользователя. Без URLCache: в адресах запросов лежит вход Subsonic, а кэш пишет их на диск.
/// Заголовки прокси (Cloudflare Access и подобные) при уводе на чужой хост не пересылаются.
nonisolated enum ServerSession {
    static func make(_ config: URLSessionConfiguration = .default) -> URLSession {
        config.urlCache = nil
        return URLSession(configuration: config, delegate: RedirectHeaderGuard(), delegateQueue: nil)
    }

    /// Прежние версии писали такие ответы в общий кэш: стереть один раз.
    static func wipeLegacyCache(_ defaults: UserDefaults = .standard) {
        let key = "cassette.urlCacheWiped_v1"
        guard !defaults.bool(forKey: key) else { return }
        URLCache.shared.removeAllCachedResponses()
        defaults.set(true, forKey: key)
    }
}

nonisolated final class RedirectHeaderGuard: NSObject, URLSessionTaskDelegate {
    private static let harmless: Set<String> = [
        "accept", "accept-encoding", "accept-language", "content-length", "content-type", "range", "user-agent",
    ]

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(Self.cleaned(newRequest, from: response.url ?? task.originalRequest?.url))
    }

    /// Тот же хост и переход с http на https остаются со своими заголовками.
    static func cleaned(_ request: URLRequest, from origin: URL?) -> URLRequest {
        guard let target = request.url else { return request }
        let isUpgrade = origin?.host()?.lowercased() == target.host()?.lowercased()
            && origin?.scheme?.lowercased() == "http" && target.scheme?.lowercased() == "https"
        if isUpgrade || target.isSameOrigin(as: origin) { return request }
        var cleaned = request
        for name in (request.allHTTPHeaderFields ?? [:]).keys where !harmless.contains(name.lowercased()) {
            cleaned.setValue(nil, forHTTPHeaderField: name)
        }
        return cleaned
    }
}

nonisolated extension URL {
    func isSameOrigin(as other: URL?) -> Bool {
        func port(_ url: URL) -> Int { url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80) }
        guard let other, let host = host()?.lowercased(), host == other.host()?.lowercased() else { return false }
        return scheme?.lowercased() == other.scheme?.lowercased() && port(self) == port(other)
    }

    /// URLComponents оставляет «+» в запросе как есть, а сервер читает его пробелом: логин `a+b@…`, «AC+DC».
    var escapingPlus: URL {
        guard var parts = URLComponents(url: self, resolvingAgainstBaseURL: false),
              let query = parts.percentEncodedQuery, query.contains("+") else { return self }
        parts.percentEncodedQuery = query.replacingOccurrences(of: "+", with: "%2B")
        return parts.url ?? self
    }
}

nonisolated extension String {
    /// Имя файла из чужого идентификатора: без выхода из своей папки.
    var safeFileName: String {
        let name = replacingOccurrences(of: "/", with: "_")
        return name.allSatisfy { $0 == "." } ? "_" + name : name
    }
}
