import XCTest

private let jfk = Coordinate(latitude: 40.64, longitude: -73.78)
private func airport(_ code: String) -> Airport { ReferenceData.shared.airports.first { $0.iata == code }! }
private func plane(_ id: String, _ c: Coordinate, track: Double? = 90, age: TimeInterval = 0, ground: Bool = false, category: String? = "A3", now: Date = Date()) -> Aircraft {
    Aircraft(id: id, category: category, coordinate: c, altitudeFeet: 10_000, onGround: ground, groundSpeedKnots: 300, track: track, positionDate: now.addingTimeInterval(-age))
}
private func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: XCTUnwrap(Bundle(for: ParsingTests.self).url(forResource: name, withExtension: "json")))
}

final class ParsingTests: XCTestCase {
    func testRecordedAdsbFiResponse() throws {
        let now = Date(), list = try ADSBFeed.parse(try fixture("adsbfi"), receivedAt: now)
        XCTAssertEqual(list.count, 4)
        let a = try XCTUnwrap(list.first { $0.callsign == "EDV5506" })      // padding trimmed
        XCTAssertEqual(a.registration, "N296PQ")
        XCTAssertEqual(a.altitudeFeet, 14_600)
        XCTAssertEqual(a.modelName, "Bombardier CRJ900")
        XCTAssertLessThanOrEqual(a.positionDate, now)
        let parked = try XCTUnwrap(list.first { $0.callsign == "AAL1691" })
        XCTAssertTrue(parked.onGround)
        XCTAssertNil(parked.altitudeFeet)
        XCTAssertEqual(parked.track, 208.12)        // no ground track when parked, so true heading stands in
    }

    func testRecordedAdsbLolResponse() throws {
        let list = try ADSBFeed.parse(try fixture("adsblol"))
        XCTAssertFalse(list.isEmpty)
        XCTAssertTrue(list.allSatisfy { $0.coordinate.distance(to: jfk) < 60_000 })
    }

    func testMalformedRecordsAreSkippedNotFatal() throws {
        let json = #"{"ac":[{"hex":"a1","lat":1,"lon":2},{"hex":"a2"},{"lat":1,"lon":2},{"hex":"a3","lat":95,"lon":2},{"hex":"a4","lat":"x","lon":2},{"hex":"A5","lat":1,"lon":2,"flight":"@@@@@@@@","alt_baro":"ground"}]}"#
        let list = try ADSBFeed.parse(Data(json.utf8))
        XCTAssertEqual(list.map(\.id), ["a1", "a5"])
        XCTAssertNil(list[1].callsign)
        XCTAssertTrue(list[1].onGround)
    }

    func testGarbageThrows() {
        XCTAssertThrowsError(try ADSBFeed.parse(Data("<html>".utf8)))
        XCTAssertThrowsError(try ADSBFeed.parse(Data("{}".utf8)))
    }

    func testRouteFile() throws {
        XCTAssertEqual(try RouteService.parse(try fixture("route")).map(\.code), ["JFK", "LHR"])
    }

    func testSettingsSurviveUnknownValues() throws {
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"onboarded":true,"theme":"plasma","radius":10}"#.utf8))
        XCTAssertTrue(s.onboarded)
        XCTAssertEqual(s.theme, .midnight)
        XCTAssertEqual(s.radius, .ten)
    }
}

final class SelectionTests: XCTestCase {
    private let mile = Units.metresPerMile

    func testRanksClosestFirstAndDropsIrrelevant() {
        let now = Date()
        let all = [
            plane("far", jfk.moved(bearing: 10, metres: 20 * mile), now: now), plane("near", jfk.moved(bearing: 200, metres: 2 * mile), now: now),
            plane("outside", jfk.moved(bearing: 0, metres: 26 * mile), now: now), plane("parked", jfk, ground: true, now: now),
            plane("old", jfk, age: 120, now: now), plane("truck", jfk, category: "C2", now: now),
        ]
        XCTAssertEqual(AircraftSelector.ranked(all, around: jfk, radius: 25 * mile, now: now).map(\.id), ["near", "far"])
    }

    func testRadiusBoundary() {
        for r in TrackingRadius.allCases {
            let all = [plane("in", jfk.moved(bearing: 45, metres: r.metres * 0.99)), plane("out", jfk.moved(bearing: 45, metres: r.metres * 1.01))]
            XCTAssertEqual(AircraftSelector.ranked(all, around: jfk, radius: r.metres).map(\.id), ["in"])
        }
    }

    func testRotationCyclesThroughClosestFiveOnly() {
        let list = (0..<8).map { plane("\($0)", jfk) }
        var seen: [String] = [], current: String? = nil
        for _ in 0..<6 { current = AircraftSelector.next(after: current, in: list); seen.append(current!) }
        XCTAssertEqual(seen, ["0", "1", "2", "3", "4", "0"])
        XCTAssertEqual(AircraftSelector.next(after: "7", in: list), "0")
        XCTAssertNil(AircraftSelector.next(after: "7", in: []))
    }

    func testFeaturedFallsBackWhenItLeaves() {
        let list = [plane("a", jfk), plane("b", jfk)]
        XCTAssertEqual(AircraftSelector.resolve(current: "b", in: list), "b")
        XCTAssertEqual(AircraftSelector.resolve(current: "gone", in: list), "a")
        XCTAssertNil(AircraftSelector.resolve(current: "gone", in: []))
    }
}

final class RouteTests: XCTestCase {
    func testAcceptsConsistentRoute() {
        let a = plane("x", Coordinate(latitude: 41.2, longitude: -72.3), track: 60)
        XCTAssertEqual(RouteVerifier.verifiedRoute(stops: [airport("JFK"), airport("LHR")], for: a)?.destination.code, "LHR")
    }

    /// Seen live: EDV5506 was filed DTW-PVD in the database while climbing south-west out of New York.
    func testRejectsRecordedMismatch() throws {
        let a = try XCTUnwrap(try ADSBFeed.parse(try fixture("adsbfi")).first { $0.callsign == "EDV5506" })
        XCTAssertNil(RouteVerifier.verifiedRoute(stops: [airport("DTW"), airport("PVD")], for: a))
    }

    func testRejectsFarOffTrack() {
        XCTAssertNil(RouteVerifier.verifiedRoute(stops: [airport("OGG"), airport("PHX")], for: plane("x", jfk)))
        XCTAssertNil(RouteVerifier.verifiedRoute(stops: [airport("JFK")], for: plane("x", jfk)))
    }

    func testPicksCorrectLegOfMultiStopFlight() {
        let overIreland = plane("x", Coordinate(latitude: 52.5, longitude: -8), track: 100)
        let r = RouteVerifier.verifiedRoute(stops: [airport("LAX"), airport("JFK"), airport("LHR")], for: overIreland)
        XCTAssertEqual(r?.origin.code, "JFK")
        XCTAssertGreaterThan(r?.progress(at: overIreland.coordinate) ?? 0, 0.85)
    }

    func testRouteServiceCachesHitsAndMisses() async {
        let counter = Counter(), body = try! fixture("route")
        let http = HTTPClient { r in
            await counter.bump()
            let ok = r.url!.path == "/routes/BA/BAW178.json"
            return (ok ? body : Data(), HTTPURLResponse(url: r.url!, statusCode: ok ? 200 : 404, httpVersion: nil, headerFields: nil)!)
        }
        let s = RouteService(http: http, cacheURL: nil, spacing: 0)
        for _ in 0..<2 {
            let hit = await s.stops(for: "BAW178"), miss = await s.stops(for: "BAW999"), private_ = await s.stops(for: "N123AB")
            XCTAssertEqual(hit?.count, 2); XCTAssertEqual(miss, []); XCTAssertEqual(private_, [])
        }
        let n = await counter.value
        XCTAssertEqual(n, 2)
    }
}

private actor Counter { var value = 0; func bump() { value += 1 } }

private struct StubProvider: AircraftProvider {
    var name: String
    var calls = Counter()
    var error: FeedError?
    func aircraft(around c: Coordinate, radius metres: Double) async throws -> [Aircraft] {
        await calls.bump()
        if let error { throw error }
        return [plane("x", c)]
    }
}

final class ProviderChainTests: XCTestCase {
    func testFallsBackAndHonoursRetryAfter() async throws {
        let first = StubProvider(name: "first", error: .rateLimited(retryAfter: 600)), second = StubProvider(name: "second")
        let chain = ProviderChain([.init(first), .init(second)]), t = Date()
        for dt in [0.0, 100, 599] { let r = try await chain.fetch(around: jfk, radius: 1, now: t.addingTimeInterval(dt)); XCTAssertEqual(r.source, "second") }
        let resting = await first.calls.value
        XCTAssertEqual(resting, 1)
        _ = try await chain.fetch(around: jfk, radius: 1, now: t.addingTimeInterval(601))
        let retried = await first.calls.value
        XCTAssertEqual(retried, 2)
    }

    func testDailyAllowanceIsNeverExceeded() async throws {
        let p = StubProvider(name: "p"), chain = ProviderChain([.init(p, allowance: DailyAllowance(limit: 3))]), t = Date()
        for _ in 0..<5 { _ = try? await chain.fetch(around: jfk, radius: 1, now: t) }
        let used = await p.calls.value
        XCTAssertEqual(used, 3)
        _ = try await chain.fetch(around: jfk, radius: 1, now: t.addingTimeInterval(86_401))
    }

    func testBudgetLastsTheDay() async {
        // Watching for three hours, then left running: an update at least every eleven minutes, never over budget.
        let budget = DailyAllowance(limit: 400), day = Date(timeIntervalSince1970: 20_000 * 86_400)
        var t = 0.0, longest = 0.0
        while t < 86_400 {
            let now = day.addingTimeInterval(t)
            let granted = await budget.take(now)
            XCTAssertTrue(granted, "ran out at \(t)")
            let wait = await budget.pace(watching: t < 3 * 3600, now: now)
            XCTAssertGreaterThanOrEqual(wait, 30)
            longest = max(longest, wait); t += wait
        }
        XCTAssertLessThanOrEqual(longest, 660)
    }

    func testOfflineIsReported() async {
        let chain = ProviderChain([.init(StubProvider(name: "p", error: .offline))])
        do { _ = try await chain.fetch(around: jfk, radius: 1); XCTFail("expected an error") } catch { XCTAssertEqual(error as? FeedError, .offline) }
    }

    #if !OPEN_DATA
    func testRequestRoundsLocationAndConvertsUnits() async throws {
        let seen = URLBox()
        let http = HTTPClient { r in
            await seen.set(r.url!)
            return (Data(#"{"ac":[]}"#.utf8), HTTPURLResponse(url: r.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        _ = try await CommunityFeed.adsbFi(http).aircraft(around: Coordinate(latitude: 40.641234, longitude: -73.778999), radius: TrackingRadius.twentyFive.metres)
        let url = await seen.url
        XCTAssertEqual(url?.path, "/api/v3/lat/40.64/lon/-73.78/dist/23")
    }
    #endif
}

private actor URLBox { var url: URL?; func set(_ u: URL) { url = u } }

final class PresentationTests: XCTestCase {
    func testFlightNames() {
        func id(_ callsign: String?, _ reg: String? = nil) -> FlightIdentity {
            var a = plane("x", jfk); a.callsign = callsign; a.registration = reg
            return FlightIdentity(a)
        }
        XCTAssertEqual(id("BAW178").title, "BA 178")
        XCTAssertEqual(id("BAW178").airline, "British Airways")
        XCTAssertEqual(id("BAW4K").title, "BAW4K")          // not a ticketed number, so left alone
        XCTAssertEqual(id("N172SP", "N172SP").airline, nil)
        XCTAssertEqual(id(nil, "N172SP").title, "N172SP")
        XCTAssertEqual(id(nil).title, "Unknown")
    }

    func testUnitsAndMissingValues() {
        let imperial = FlightFormatter(units: .imperial), metric = FlightFormatter(units: .metric)
        var a = plane("x", jfk, track: 359.7)
        XCTAssertEqual(imperial.altitude(a).joined, "10,000 ft")
        XCTAssertEqual(metric.altitude(a).joined, "3,050 m")
        XCTAssertEqual(imperial.speed(a).joined, "345 mph")
        XCTAssertEqual(metric.speed(a).joined, "556 km/h")
        let aviation = FlightFormatter(units: .aviation)
        var low = a; low.altitudeFeet = -225
        XCTAssertEqual(aviation.altitude(low).joined, "0 ft")
        XCTAssertEqual(aviation.speed(a).joined, "300 kt"); XCTAssertEqual(aviation.distance(18_520).joined, "10.0 nm"); XCTAssertEqual(aviation.altitude(a).joined, "10,000 ft")
        XCTAssertEqual(imperial.heading(a).joined, "000° N")
        a.altitudeFeet = nil; a.groundSpeedKnots = nil; a.track = nil
        XCTAssertFalse(imperial.altitude(a).isAvailable || imperial.speed(a).isAvailable || imperial.heading(a).isAvailable)
    }

    func testDeadReckoningIsCapped() {
        let a = plane("x", jfk, track: 90)
        let minute = a.position(at: a.positionDate.addingTimeInterval(60)), hour = a.position(at: a.positionDate.addingTimeInterval(3600))
        XCTAssertEqual(jfk.distance(to: minute), 300 * 0.514444 * 60, accuracy: 5)
        XCTAssertEqual(minute, hour)
    }

    func testProjectionPutsRadiusOnTheRing() {
        let p = MapProjection(center: jfk, radius: 40_000, size: CGSize(width: 800, height: 600))
        for b in stride(from: 0.0, to: 360, by: 45) {
            let q = p.point(jfk.moved(bearing: b, metres: 40_000))
            XCTAssertEqual(hypot(q.x - p.focus.x, q.y - p.focus.y), p.radiusPoints, accuracy: 2)
        }
        XCTAssertEqual(p.mapRect.width / p.mapRect.height, 800.0 / 600, accuracy: 0.001)
    }

    func testSnapshotRoundTripAndStaleness() throws {
        let demo = DemoSky(center: jfk), url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var s = SkySnapshot(date: Date(), center: jfk, placeName: "Home", radius: .ten, units: .metric, theme: .radar, isDemo: false,
                            source: "test", aircraft: demo.aircraft(radius: 40_000), featuredID: nil, routes: [:])
        XCTAssertTrue(SharedStore.save(s, to: url))
        XCTAssertEqual(SharedStore.load(from: url)?.aircraft.count, 8)
        XCTAssertFalse(s.isStale(at: Date()))
        s.date = Date(timeIntervalSinceNow: -3600)
        XCTAssertTrue(s.isStale(at: Date()))
    }

    func testDemoRoutesAgreeWithDemoTraffic() {
        for place in [jfk, Coordinate(latitude: 17.4, longitude: 78.5), Coordinate(latitude: -33.9, longitude: 151.2)] {
            let demo = DemoSky(center: place)
            XCTAssertGreaterThan(demo.aircraft(radius: 40_000).filter { demo.route(for: $0) != nil }.count, 2)
        }
    }

    func testReferenceTablesLoad() {
        XCTAssertGreaterThan(ReferenceData.shared.airports.count, 5000)
        XCTAssertGreaterThan(ReferenceData.shared.airlines.count, 5000)
        XCTAssertEqual(ReferenceData.shared.airports(near: jfk, within: 5000).first?.code, "JFK")
    }
}
