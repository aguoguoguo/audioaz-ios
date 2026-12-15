import XCTest
import SwiftUI
@testable import AudioAZ

final class AudioAZTests: XCTestCase {

    func testReaderThemeColorScheme() {
        XCTAssertNil(ReaderTheme.matchApp.colorScheme)
        XCTAssertEqual(ReaderTheme.paper.colorScheme, .light)
        XCTAssertEqual(ReaderTheme.sepia.colorScheme, .light)
        XCTAssertEqual(ReaderTheme.night.colorScheme, .dark)
    }

    func testThemeTextContrast() {
        for scheme in [ColorScheme.light, .dark] {
            var environment = EnvironmentValues()
            environment.colorScheme = scheme

            for (foreground, background) in [
                (AppTheme.primaryText, AppTheme.background),
                (AppTheme.primaryText, AppTheme.surfaceElevated),
                (AppTheme.secondaryText, AppTheme.surface),
                (AppTheme.onAccent, AppTheme.accent),
                (AppTheme.onKidsAccent, AppTheme.kidsAccent),
                (AppTheme.error, AppTheme.background),
            ] {
                let luminances = [foreground, background].map {
                    let color = $0.resolve(in: environment)
                    return color.linearRed * 0.2126 + color.linearGreen * 0.7152 + color.linearBlue * 0.0722
                }.sorted()
                XCTAssertGreaterThanOrEqual((luminances[1] + 0.05) / (luminances[0] + 0.05), 4.5, "\(scheme)")
            }
        }
    }

    func testDecodeAudiobookDetailPayload() throws {
        let json = """
        {
          "data": {
            "id": 157,
            "title": "Dracula",
            "slug": "dracula-by-bram-stoker",
            "author_display": "Bram Stoker",
            "authors": [{"author": {"id": 103, "name": "Bram Stoker", "slug": "bram-stoker-1847"}}],
            "image_url": "https://f.audioaz.com/media/book-covers-1x1/dracula-by-bram-stoker.webp",
            "description": "The classic vampire story by Bram Stoker.",
            "language_display": "English",
            "languages": [{"name": "English", "code": "en"}],
            "is_adult": false,
            "ai_narrated": false,
            "has_ebook": true,
            "level": "B1",
            "duration_seconds": null,
            "content_source": "volunteer",
            "genres": [{"genre": {"id": 71, "name": "Fantastic Fiction", "slug": "fantastic-fiction"}}],
            "tracks": [
              {
                "id": 3407,
                "title": "Chapter 02",
                "audio_url": "https://archive.org/download/dracula_librivox/dracula_02_stoker.mp3",
                "order": 2,
                "size": null,
                "duration": 1800,
                "content_type": null,
                "readers": [{"id": 4, "name": "Reader A", "slug": "reader-a"}]
              },
              {
                "id": 3406,
                "title": "Chapter 01",
                "audio_url": "https://archive.org/download/dracula_librivox/dracula_01_stoker.mp3",
                "order": 1,
                "size": null,
                "duration": 1500,
                "content_type": null,
                "readers": []
              }
            ],
            "ebook": {
              "manifest_url": "https://f.audioaz.com/ebooks/dracula-by-bram-stoker/3436b322cd15a062/book-7733f052.json",
              "version": "3436b322cd15a062",
              "chapters": 30,
              "words": 160565,
              "language": "en",
              "follow_default": true
            },
            "collections": [
              {
                "slug": "free-horror-audiobooks",
                "title": "Free Horror Audiobooks",
                "short_title": "Horror & ghost stories",
                "locale": "en"
              }
            ]
          }
        }
        """

        let envelope = try JSONDecoder().decode(APIEnvelope<AudiobookDetail>.self, from: Data(json.utf8))
        let book = envelope.data

        XCTAssertEqual(book.id, 157)
        XCTAssertEqual(book.title, "Dracula")
        XCTAssertEqual(book.displayAuthor, "Bram Stoker")
        XCTAssertEqual(book.level, "B1")
        XCTAssertEqual(book.sortedTracks.map(\.order), [1, 2])
        XCTAssertEqual(book.computedDuration, 3300)
        XCTAssertEqual(book.ebook?.chapters, 30)
        XCTAssertEqual(book.collections?.first?.displayTitle, "Horror & ghost stories")
    }

    func testDecodeEbookManifestAndChapterURL() throws {
        let json = """
        {
          "slug": "dracula-by-bram-stoker",
          "version": "3436b322cd15a062",
          "title": "Dracula",
          "language": "en",
          "words": 160565,
          "chapters": [
            {"n": 1, "title": "Chapter I", "file": "ch-001.html", "words": 500, "blocks": 12, "track_order": 1}
          ],
          "tracks": [{"order": 1, "chapters": [1]}],
          "follow_default": true
        }
        """
        let manifest = try JSONDecoder().decode(EbookManifest.self, from: Data(json.utf8))
        XCTAssertEqual(manifest.chapters.count, 1)
        XCTAssertEqual(manifest.chapters[0].trackOrder, 1)

        let url = AudioAZAPI.chapterURL(
            manifestURLString: "https://f.audioaz.com/ebooks/dracula-by-bram-stoker/3436b322cd15a062/book-7733f052.json",
            chapterFile: "ch-001.html"
        )
        XCTAssertEqual(
            url?.absoluteString,
            "https://f.audioaz.com/ebooks/dracula-by-bram-stoker/3436b322cd15a062/ch-001.html"
        )
    }

    func testEbookHTMLParser() {
        let html = """
        <h2 id="c1-b1">Chapter&nbsp;I</h2>
        <p id="c1-b2">3 May. Bistritz.&mdash;Left Munich at 8:35 P.M., &ldquo;on 1st May.&rdquo;</p>
        <blockquote id="c1-b3">Enter freely and of your own will!</blockquote>
        <hr id="c1-b4"/>
        <p id="c1-b5">Line one<br/>Line two &#8217;ok&#x21;</p>
        """
        let blocks = EbookHTMLParser.parse(html)
        XCTAssertEqual(blocks.count, 5)
        XCTAssertEqual(blocks[0].kind, .heading(level: 2))
        XCTAssertEqual(blocks[0].text, "Chapter I")
        XCTAssertEqual(blocks[1].kind, .paragraph)
        XCTAssertEqual(blocks[1].text, "3 May. Bistritz.—Left Munich at 8:35 P.M., \u{201C}on 1st May.\u{201D}")
        XCTAssertEqual(blocks[2].kind, .quote)
        XCTAssertEqual(blocks[2].text, "Enter freely and of your own will!")
        XCTAssertEqual(blocks[3].kind, .divider)
        XCTAssertEqual(blocks[4].text, "Line one\nLine two \u{2019}ok!")
    }

    @MainActor
    func testLibraryStorePersistenceAndProgress() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("audioaz-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = LibraryStore(storageURL: tmp)
        let track = Track(id: 10, title: "Ch 1", audioURL: "https://example.com/1.mp3", order: 1, size: nil, duration: 600, contentType: nil, readers: nil)
        let book = AudiobookDetail(
            id: 1,
            title: "Test Book",
            slug: "test-book",
            authorDisplay: "Author",
            authors: nil,
            imageURL: nil,
            description: nil,
            languageDisplay: "English",
            languages: nil,
            isAdult: false,
            aiNarrated: false,
            hasEbook: false,
            level: nil,
            durationSeconds: 1200,
            totalDuration: 1200,
            contentSource: nil,
            genres: nil,
            tracks: [track],
            ebook: nil,
            collections: nil
        )

        store.updateProgress(book: book, trackIndex: 0, track: track, currentTime: 300, duration: 600)
        store.toggleSaved(book.summary)
        store.addBookmark(Bookmark(
            slug: book.slug,
            bookTitle: book.title,
            bookImageURL: nil,
            trackIndex: 0,
            trackId: track.id,
            trackTitle: track.title,
            timestamp: 125,
            note: "Great quote"
        ))

        let reloaded = LibraryStore(storageURL: tmp)
        XCTAssertEqual(reloaded.progress(for: "test-book")?.currentTime, 300)
        XCTAssertEqual(reloaded.progress(for: "test-book")?.trackFraction ?? 0, 0.5, accuracy: 0.001)
        XCTAssertTrue(reloaded.isSaved(slug: "test-book"))
        XCTAssertEqual(reloaded.bookmarks(for: "test-book").first?.note, "Great quote")
    }

    func testTimeFormatter() {
        XCTAssertEqual(TimeFormatter.format(0), "0:00")
        XCTAssertEqual(TimeFormatter.format(65), "1:05")
        XCTAssertEqual(TimeFormatter.format(3661), "1:01:01")
        XCTAssertEqual(TimeFormatter.formatHoursMinutes(5400), "1h 30m")
    }

    @MainActor
    func testJumpHistoryPersistenceAndCap() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("audioaz-jumps-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = LibraryStore(storageURL: tmp)
        for i in 0..<55 {
            store.recordJump(PositionJumpEvent(
                slug: "dracula-by-bram-stoker",
                fromTrackIndex: 0,
                fromTrackTitle: "Chapter 1",
                fromTime: Double(i * 10),
                toTrackIndex: 0,
                toTrackTitle: "Chapter 1",
                toTime: Double(i * 10 + 30),
                reason: "Skip +30s"
            ))
        }

        let reloaded = LibraryStore(storageURL: tmp)
        let jumps = reloaded.jumpHistory(for: "dracula-by-bram-stoker")
        XCTAssertEqual(jumps.count, 50)
        XCTAssertEqual(jumps.first?.fromTime, 540)

        if let first = jumps.first {
            reloaded.removeJump(first)
        }
        XCTAssertEqual(reloaded.jumpHistory(for: "dracula-by-bram-stoker").count, 49)
        reloaded.clearJumpHistory(for: "dracula-by-bram-stoker")
        XCTAssertTrue(reloaded.jumpHistory(for: "dracula-by-bram-stoker").isEmpty)
    }
}
