// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Testing
@testable import Cassette

@MainActor
@Suite("Empty list without the server")
struct OfflineEmptyStateTests {
    @Test("a lost connection offers Downloads", arguments: [
        UserFacingError.noNetwork, .serverUnreachable, .contentUnavailableOffline,
    ])
    func offersDownloads(error: UserFacingError) {
        #expect(EmptyStateView(error: error, offersDownloads: true) {}.opensDownloads)
        #expect(!EmptyStateView(error: error) {}.opensDownloads)
    }

    @Test("Downloads don't fix a missing item")
    func notForOtherErrors() {
        #expect(!EmptyStateView(error: .notFound, offersDownloads: true) {}.opensDownloads)
    }

    @Test("a list never opened with the server offers Downloads too")
    func offline() {
        #expect(EmptyStateView.offline.opensDownloads)
    }
}
