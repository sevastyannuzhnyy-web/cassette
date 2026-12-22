// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import Testing
@testable import Cassette

@Suite("Ошибка в журнале без адреса с токеном")
struct ErrorLogTextTests {
    @Test("сетевая ошибка пишется без u, t и s, но с кодом и сервером")
    func networkErrorHidesToken() throws {
        let url = try #require(URL(string: "https://music.example/rest/stream.view?u=listener&t=0123456789abcdef&s=c4lt&id=1"))
        let info: [String: Any] = [NSURLErrorFailingURLErrorKey: url, NSURLErrorFailingURLStringErrorKey: url.absoluteString]
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: info)

        #expect(String(describing: error).contains("0123456789abcdef"))
        for text in [error.logText, CassetteError.connectionFailed(underlying: URLError(.timedOut, userInfo: info)).logText] {
            #expect(!text.contains("0123456789abcdef"))
            #expect(!text.contains("listener"))
            #expect(!text.contains("c4lt"))
        }
        #expect(error.logText.contains("-1001"))
        #expect(error.logText.contains("music.example/rest/stream.view"))
    }
}
