#!/bin/bash
# Ищет английский в литералах интерфейса Cassette/ (Text, Button, Label, accessibilityLabel и т.п.).
# Литерал в порядке, если он ключ каталога с русским значением, уже по-русски
# или латиница в нём только из белого списка (собственные имена, форматы, адреса).
# Выход 1, если что-то нашлось.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec python3 -I - "$ROOT" <<'PY'
import json, re, sys, pathlib

root = pathlib.Path(sys.argv[1])
catalogs = [root / "Cassette/Localizable.xcstrings",
            root / "fr.mathieu-dubart.CassetteWidgets/Localizable.xcstrings"]

# Собственные имена и технические слова, которые не переводятся.
WHITELIST = r"""
Cassette Moozig Navidrome Subsonic OpenSubsonic AirPlay Last\.fm ListenBrainz MusicBrainz MetaBrainz
AudioMuse(?:-AI)? Discogs GitHub Ko-fi Cloudflare Access CarPlay iCloud Apple Music Spotify Wi[‑-]?Fi
ReplayGain FLAC MP3 Opus AAC ALAC OGG Vorbis BPM HTTPS? URL API DNS TLS SSL ATS RFC CR LF NUL
kbps kHz Hz dB LUFS iOS macOS iPhone iPad Mac SwiftSonic AudioStreaming SwiftMuse MIT MPL
Mathieu Dubart MathieuDubart dimitris-c Claude Mozilla Public License songLyrics
Siri OSStatus ID http https
""".split()
WL_RE = re.compile(r"\b(?:" + "|".join(WHITELIST) + r")\b")

def norm(s: str) -> str:
    s = re.sub(r"%(?:\d+\$)?(?:lld|ld|d|@|s|lf|f|u)", "%", s)
    return s

keys = {}
for c in catalogs:
    if not c.exists():
        continue
    d = json.load(open(c))
    for k, v in d["strings"].items():
        ru = v.get("localizations", {}).get("ru")
        keys[norm(k)] = ru is not None

# Литерал Swift; интерполяция \(…) может содержать свои строки и скобки (один уровень).
LIT = r'"((?:\\\((?:[^()"\n]|"(?:[^"\\\n]|\\.)*"|\((?:[^()"\n]|"[^"\n]*")*\))*\)|[^"\\\n]|\\.)*)"'
# (регэксп, вид контекста). weak: return/case — тип не виден, проверяется по объявлению выше.
# raw: параметр типа String (тосты), голый литерал не переводится, даже если он ключ каталога.
CONTEXTS = [
    (r'\bText\(\s*' + LIT, False),
    (r'\bText\(\s*verbatim:\s*' + LIT, "raw"),
    (r'\b(?:Button|Label|Toggle|Section|Picker|Menu|TextField|SecureField|LabeledContent|NavigationLink|ProgressView|ContentUnavailableView|CommandMenu|Window|WindowGroup|Tab|ShareLink|PhotosPicker|Stepper|Slider|DatePicker)\(\s*' + LIT, False),
    (r'\.(?:navigationTitle|accessibilityLabel|accessibilityHint|accessibilityValue|help|alert|confirmationDialog|badge|navigationSubtitle)\(\s*(?:Text\(\s*(?:verbatim:\s*)?)?' + LIT, False),
    (r'\bString\(localized:\s*' + LIT, False),
    (r'\bLocalizedStringKey\(\s*' + LIT, False),
    (r'\b(?:prompt|title|subtitle|message|label|leadingLabel|trailingLabel|placeholder|systemTitle|actionTitle|emptyTitle|emptyMessage|description|hint|text|detailText|header):\s*' + LIT, False),
    (r'\b(?:tabTitle|upNextTitle)\s*=\s*' + LIT, False),
    (r'\?\s*' + LIT + r'\s*:', False),
    (r'\?\s*"(?:[^"\\\n]|\\.)*"\s*:\s*' + LIT, False),
    (r'\.show(?:Success|Error|Info|Confirmation)?\(\s*' + LIT, "raw"),
    (r'\breturn\s+' + LIT, "weak"),
    (r'\bcase\s+\.?\w+(?:\s*,\s*\.?\w+)*\s*:\s*(?:return\s+)?' + LIT, "weak"),
]
CTX_RE = [(re.compile(c), weak) for c, weak in CONTEXTS]
# return/case в свойстве или функции с типом String: SwiftUI такую строку не переводит,
# ключ каталога не спасает, нужен String(localized:).
DECL = re.compile(r'\b(?:var|func)\s+\w+[^{=]*?(?::|->)\s*([\w.]+\??)\s*\{')

# Строки, где литерал не виден человеку: логи, ключи, идентификаторы.
SKIP_LINE = re.compile(r'^\s*(?://|///|\*)|Logger|logger\.|\.log\(|os_log|print\(|fatalError|precondition|assert|#Preview|Image\(|systemName:|systemImage:\s*"[^"]*"\s*\)|forKey:|UserDefaults|AppStorage|Notification\.Name|identifier|\.id\b')

def latin_left(s: str) -> str:
    s = re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", " ", s)   # интерполяция
    s = re.sub(r"%(?:\d+\$)?(?:lld|ld|d|@|s|lf|f|u)", " ", s)
    s = re.sub(r"https?://\S+|\b[\w.-]+\.(?:org|com|net|local|ts\.net)\S*", " ", s)
    s = re.sub(r"\\[nt\"\\]", " ", s)
    s = WL_RE.sub(" ", s)
    return " ".join(re.findall(r"[A-Za-z]{2,}", s))

# Осознанный белый список: литералы, которые человек не видит (логи, запросы к API).
IGNORE_FILES = {
    "Cassette/Utilities/AudioSessionDiagnostics.swift",  # диагностический лог, не интерфейс
}
IGNORE_LITERALS = {
    "Cassette/Services/Wave/WaveClient.swift": {"URLError \\(error.code.rawValue)", "WaveClientError.\\(error.caseName)", "CancellationError", "DecodingError at \\(decodingPath(error))"},  # WaveLog
    "Cassette/Models/Domain/Mood.swift": {"late night calm atmospheric", "energetic upbeat high energy", "intense driving workout rhythm", "relaxed mellow laid back", "focus instrumental background"},  # запрос к AudioMuse
}

problems = []
# Тост, у которого литерал на следующей строке после .show(…
TOAST_ML = re.compile(r'\.show(?:Success|Error|Info|Confirmation)?\(\s*\n\s*' + LIT)
for f in sorted((root / "Cassette").rglob("*.swift")):
    rel = str(f.relative_to(root))
    if rel in IGNORE_FILES:
        continue
    text = f.read_text(encoding="utf-8")
    for m in TOAST_ML.finditer(text.split("#Preview")[0]):
        if latin_left(m.group(1)):
            n = text.count("\n", 0, m.start(1)) + 1
            problems.append(f"{rel}:{n}: \"{m.group(1)}\"  [{latin_left(m.group(1))}]")
    in_preview = False
    decl_type = None
    for n, line in enumerate(text.splitlines(), 1):
        if "#Preview" in line or "PreviewProvider" in line:
            in_preview = True
        if in_preview or SKIP_LINE.search(line) or "check-ru: ok" in line:
            continue
        d = DECL.search(line)
        if d:
            decl_type = d.group(1)
        seen = set()
        for rx, weak in CTX_RE:
            for m in rx.finditer(line):
                lit = m.group(1)
                if lit in seen or lit in IGNORE_LITERALS.get(rel, ()):
                    continue
                seen.add(lit)
                key = re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", "%", lit)
                key = re.sub(r"\\u\{([0-9A-Fa-f]+)\}", lambda u: chr(int(u.group(1), 16)), key)
                key = norm(key.replace("\\n", "\n").replace('\\"', '"').replace("\\\\", "\\"))
                plain_string = weak == "raw" or (weak == "weak" and decl_type in ("String", "String?"))
                if keys.get(key) and not plain_string:
                    continue
                # Имя символа SF, rawValue, расширение файла: одно слово с маленькой буквы.
                if re.fullmatch(r"[a-z][A-Za-z0-9._()/\\-]*", lit):
                    continue
                left = latin_left(lit)
                if left:
                    problems.append(f"{f.relative_to(root)}:{n}: \"{lit}\"  [{left}]")

for p in problems:
    print(p)
print(f"check-ru: {len(problems)} строк с английским", file=sys.stderr)
sys.exit(1 if problems else 0)
PY
