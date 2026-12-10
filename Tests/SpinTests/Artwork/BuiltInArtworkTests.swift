import CoreGraphics
import XCTest

@testable import Spin

final class BuiltInArtworkTests: XCTestCase {
    private func bytes(_ image: CGImage) -> [UInt8] {
        let data = image.dataProvider!.data! as Data
        return [UInt8](data)
    }

    private func mean(_ image: CGImage) -> Double {
        let b = bytes(image)
        var sum = 0.0
        var i = 0
        while i < b.count { sum += Double(b[i]) + Double(b[i + 1]) + Double(b[i + 2]); i += 4 }
        return sum / Double(b.count / 4 * 3)
    }

    func testCoversAreSquare1024() {
        for i in 0..<BuiltInArtwork.count {
            let image = BuiltInArtwork.cover(i)
            XCTAssertEqual(image.width, 1024)
            XCTAssertEqual(image.height, 1024)
        }
    }

    func testDrawingIsDeterministic() {
        for i in 0..<BuiltInArtwork.count {
            XCTAssertEqual(bytes(BuiltInCoverDesigns.render(slot: i)), bytes(BuiltInArtwork.cover(i)),
                           "cover \(i) differs between draws")
        }
    }

    func testCoversAreDistinctAndNotFlat() {
        var fingerprints = Set<[UInt8]>()
        for i in 0..<BuiltInArtwork.count {
            let image = BuiltInArtwork.cover(i)
            let b = bytes(image)
            // Sample a coarse grid; the cover must contain several distinct colours.
            var colours = Set<[UInt8]>()
            var sample: [UInt8] = []
            for y in stride(from: 0, to: 1024, by: 64) {
                for x in stride(from: 0, to: 1024, by: 64) {
                    let o = (y * 1024 + x) * 4
                    let px = [b[o] / 32, b[o + 1] / 32, b[o + 2] / 32]
                    colours.insert(px)
                    sample += px
                }
            }
            XCTAssertGreaterThan(colours.count, 4, "cover \(i) looks flat")
            fingerprints.insert(sample)
        }
        XCTAssertEqual(fingerprints.count, BuiltInArtwork.count)
    }

    func testCoverIsCachedAndWraps() {
        XCTAssertTrue(BuiltInArtwork.cover(2) === BuiltInArtwork.cover(2))
        XCTAssertTrue(BuiltInArtwork.cover(-1) === BuiltInArtwork.cover(BuiltInArtwork.count - 1))
        XCTAssertTrue(BuiltInArtwork.cover(BuiltInArtwork.count + 3) === BuiltInArtwork.cover(3))
        XCTAssertEqual(mean(BuiltInArtwork.cover(0)), mean(BuiltInArtwork.cover(0)))
    }

    func testTrackMetadata() {
        var keys = Set<String>()
        for i in 0..<BuiltInArtwork.count {
            let track = BuiltInArtwork.track(i)
            XCTAssertEqual(track.id, "builtin:\(i)")
            XCTAssertNil(track.artworkURL)
            XCTAssertGreaterThanOrEqual(track.duration, 150)
            XCTAssertLessThanOrEqual(track.duration, 260)
            XCTAssertFalse(track.title.isEmpty)
            XCTAssertFalse(track.artist.isEmpty)
            keys.insert(track.albumKey)
            XCTAssertEqual(BuiltInArtwork.coverItem(i).id, "builtin:\(i)")
        }
        XCTAssertEqual(keys.count, BuiltInArtwork.count)
        XCTAssertEqual(BuiltInArtwork.track(7).id, "builtin:1")
    }

    func testFallbackIndexIsStable() {
        XCTAssertEqual(BuiltInArtwork.fallbackIndex(forKey: "spotify:track:abc"),
                       BuiltInArtwork.fallbackIndex(forKey: "spotify:track:abc"))
        for key in ["", "a", "Artist|Album", "spotify:track:xyz"] {
            let index = BuiltInArtwork.fallbackIndex(forKey: key)
            XCTAssertTrue((0..<BuiltInArtwork.count).contains(index))
        }
    }
}
