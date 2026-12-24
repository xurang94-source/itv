import Foundation
import Testing
@testable import TVCore

/// Unit tests covering Kodi/Emby `.nfo` parsing, XML export escaping, and XXE/DoS protections.
@Suite("NFOParser")
struct NFOParserTests {
    @Test("Parses standard movie NFO fields accurately")
    func parsesMovieNFO() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <movie>
          <title>Interstellar</title>
          <originaltitle>Interstellar</originaltitle>
          <year>2014</year>
          <rating>8.7</rating>
          <plot>A team of explorers travel through a wormhole in space.</plot>
          <uniqueid type="tmdb" default="true">157336</uniqueid>
          <uniqueid type="imdb">tt0816692</uniqueid>
          <genre>Sci-Fi</genre>
          <genre>Drama</genre>
          <actor><name>Matthew McConaughey</name></actor>
          <actor><name>Anne Hathaway</name></actor>
        </movie>
        """
        let parsed = NFOParser.parse(data: Data(xml.utf8))
        #expect(parsed?.kind == .movie)
        #expect(parsed?.title == "Interstellar")
        #expect(parsed?.year == 2014)
        #expect(parsed?.rating == 8.7)
        #expect(parsed?.tmdbID == "157336")
        #expect(parsed?.imdbID == "tt0816692")
        #expect(parsed?.genres == ["Sci-Fi", "Drama"])
        #expect(parsed?.actors == ["Matthew McConaughey", "Anne Hathaway"])
    }

    @Test("Exports well-formed escaped XML and round-trips cleanly")
    func roundTripsEscapedXML() {
        let original = NFOMetadata(
            kind: .tvshow,
            title: "Tom & Jerry <Classic>",
            plot: "Chase \"forever\" & ever",
            year: 1940,
            rating: 9.2,
            tmdbID: "12345",
            genres: ["Animation"],
            actors: ["William Hanna"]
        )
        let exported = original.exportXML()
        #expect(exported.contains("Tom &amp; Jerry &lt;Classic&gt;"))
        let reparsed = NFOParser.parse(data: Data(exported.utf8))
        #expect(reparsed?.title == original.title)
        #expect(reparsed?.plot == original.plot)
        #expect(reparsed?.tmdbID == original.tmdbID)
    }

    @Test("Rejects DOCTYPE / XXE payloads and oversized inputs")
    func blocksXXEAndOversizedData() {
        let xxe = """
        <?xml version="1.0"?>
        <!DOCTYPE movie [ <!ENTITY secret SYSTEM "file:///etc/passwd"> ]>
        <movie><title>&secret;</title></movie>
        """
        #expect(NFOParser.parse(data: Data(xxe.utf8)) == nil)

        let oversized = Data(repeating: 0x20, count: NFOParser.maxFileBytes + 1)
        #expect(NFOParser.parse(data: oversized) == nil)
    }
}
