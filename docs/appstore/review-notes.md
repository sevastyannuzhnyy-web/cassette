# Notes for Review

The text below goes to App Store Connect as is.

```
Moozig is a music player for a self-hosted server with the Subsonic API (for example Navidrome). It contains no music and has no accounts of its own. The interface is in Russian.

DISTRIBUTION
This app is intended for unlisted app distribution: it should be available only by direct link. The unlisted distribution request is sent right after this submission. The version is set to manual release and will not be released before the app is unlisted.

HOW TO TEST
1. Open the app and tap "Начать" (Start). Server address: https://demo.navidrome.org, username: demo, password: demo (public Navidrome demo).
2. Tap "Подключить и сохранить" (Connect and save). The next setup steps are optional: tap the bottom button on each of them.
3. Open any album and tap a song. Lock the device to see background playback.
The demo server is run by the Navidrome project.

SERVER ADD-ON
If the user's server has the optional "wave" recommendation add-on, the "Волна" tab plays its recommendations. The demo server does not have it: there the tab shows a selection the app makes from the server's own library (on iPad, a button that shuffles the library). The user can also connect their own ListenBrainz account and their own AudioMuse-AI server in Settings; both are optional and off by default.

PLAYLISTS
The app keeps up to five mood playlists ("Moozig · Night" and others) and a yearly one ("Moozig Wrapped 2026") on the user's server and refreshes them.

DOWNLOADS
Downloads are copies of files from the user's own server for offline listening. The app does not download from streaming services.

CARPLAY
CarPlay is not available in this version: Info.plist declares a CarPlay scene, but the app has no CarPlay entitlement.

NSAllowsArbitraryLoads
The user enters the address of their own server. Many home servers run on a local network over HTTP or with a self-managed certificate, and their addresses are not known in advance, so exception domains cannot be listed. All third-party services the app contacts (MusicBrainz, Wikidata, Wikimedia Commons, ListenBrainz, Cover Art Archive) use HTTPS. Internet radio stations the user saved on their server may be HTTP too.

OPEN SOURCE
Moozig is an independent fork of Cassette by Mathieu Dubart (MPL 2.0, github.com/CassetteLab/cassette), with its own name, icon and Russian interface. The original author is credited in Settings > About. Source: github.com/sevastyannuzhnyy-web/cassette
```

Sign-In: `https://demo.navidrome.org`, `demo` / `demo`.
