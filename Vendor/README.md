# Vendor

## AudioStreaming

https://github.com/dimitris-c/AudioStreaming, tag 1.4.6, MIT (`AudioStreaming/LICENSE`), without its tests and
example app. ogg and vorbis come from the same release files as upstream, checked by checksum.

Changes of ours, to carry over on an update:

- `AudioStreaming/Streaming/AudioPlayer/Processors/AudioFileStreamProcessor.swift`, `propertyPacketsProc`:
  the converter is reset when decoding stops with packets left. Without it the next callback reads memory that
  is already gone: a crash on FLAC after two quick "Next" taps.
- `AudioStreaming/Core/Network/NetworkSessionDelegate.swift`, `willPerformHTTPRedirection`: the caller's
  headers are not sent to another origin. Covered by `ServerSessionTests.playerRedirectDropsHeaders`.
