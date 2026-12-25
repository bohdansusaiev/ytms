import Foundation
import Testing
@testable import YTMKit

/// `JSON(data:)` reads what `JSONDecoder` did.
struct JSONTests {
    @Test func readsEveryKindOfValue() throws {
        let text = #"{"t":true,"f":false,"one":1,"zero":0,"x":-1.5e3,"s":"é","n":null,"a":[1,"2",[]]}"#
        let json = try JSON(data: Data(text.utf8))
        #expect(json == ["t": true, "f": false, "one": 1, "zero": 0, "x": .number(-1500), "s": "é", "n": .null,
                         "a": [1, "2", []]], "1 and 0 are numbers, not true and false")
        #expect(try JSON(data: Data("7".utf8)) == 7)
        #expect(throws: (any Error).self) { try JSON(data: Data("<html>".utf8)) }
    }

    @Test func readsRealPagesAsJSONDecoderDoes() throws {
        for name in ["search", "home", "artist", "history"] {
            let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
            let data = try Data(contentsOf: try #require(url))
            #expect(try JSON(data: data) == JSONDecoder().decode(JSON.self, from: data))
        }
    }
}
