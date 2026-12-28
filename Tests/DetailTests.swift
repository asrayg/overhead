import XCTest

private let jfk = Coordinate(latitude: 40.64, longitude: -73.78)
private func plane(_ id: String = "abc123", at c: Coordinate = jfk, track: Double? = 90, feet: Int? = 10_000) -> Aircraft {
    Aircraft(id: id, category: "A3", coordinate: c, altitudeFeet: feet, groundSpeedKnots: 300, track: track, positionDate: Date())
}
private func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: XCTUnwrap(Bundle(for: DetailParsingTests.self).url(forResource: name, withExtension: "json")))
}

final class DetailParsingTests: XCTestCase {
    func testTelemetryIsRead() throws {
        let json = #"{"ac":[{"hex":"4d03c0","lat":42.6,"lon":23.9,"type":"adsb_icao","dbFlags":1,"alt_geom":32900,"ias":260,"tas":428,"mach":0.736,"wd":336,"ws":54,"oat":-50,"roll":-3.2,"mag_heading":170.5,"true_heading":176.3,"squawk":"7341","emergency":"none","nav_qnh":1012.8,"nav_altitude_mcp":32992,"nav_heading":168.05,"nav_modes":["autopilot"],"year":"1984","rssi":-20.7}]}"#
        let a = try XCTUnwrap(ADSBFeed.parse(Data(json.utf8)).first)
        XCTAssertTrue(a.isMilitary)
        XCTAssertFalse(a.isEmergency)
        XCTAssertEqual(a.mach, 0.736); XCTAssertEqual(a.heading, 176.3); XCTAssertEqual(a.selectedAltitude, 32_992)
        XCTAssertEqual(a.autopilotModes, ["autopilot"]); XCTAssertEqual(a.windSpeed, 54); XCTAssertEqual(a.year, "1984")
    }

    /// A recorded day of N590JB: only the latest flight should be shown, not the whole day.
    func testTraceKeepsOnlyTheLatestFlight() throws {
        let t = try FlightTrace.parse(try fixture("trace"))
        XCTAssertGreaterThan(t.points.count, 20)
        XCTAssertLessThanOrEqual(t.points.count, 402)
        XCTAssertEqual(t.points.map(\.date), t.points.map(\.date).sorted())
        let first = try XCTUnwrap(t.points.first), last = try XCTUnwrap(t.points.last)
        XCTAssertLessThan(last.date.timeIntervalSince(first.date), 9 * 3600)
        // It had come from Costa Rica, where there are no receivers: BOS, seen earlier that day, would be the wrong answer.
        XCTAssertNil(t.departure)
        XCTAssertLessThan(first.coordinate.latitude, 17)
        XCTAssertLessThan(last.coordinate.distance(to: jfk), 5000)
    }

    func testWeather() throws {
        let list = try XCTUnwrap(JSONSerialization.jsonObject(with: try fixture("metar")) as? [[String: Any]])
        let one = try JSONSerialization.data(withJSONObject: list.filter { $0["icaoId"] as? String == "KJFK" })
        let w = try XCTUnwrap(AirportWeather.parse(one))
        XCTAssertEqual(w.windDirection, 50); XCTAssertEqual(w.windKnots, 8); XCTAssertEqual(w.ceilingFeet, 11_000)
        XCTAssertEqual(w.visibility, "10+"); XCTAssertEqual(w.category, "VFR"); XCTAssertNotNil(w.forecast)
        // Wind 050 at 8 kt, runway 04L/22R aligned 031 true.
        let r = try XCTUnwrap(AviationReference.shared.runways["KJFK"]?.first { $0.low == "04L" }), f = try XCTUnwrap(w.favoured(r))
        XCTAssertEqual(f.end, "04L"); XCTAssertEqual(f.head, 7.56, accuracy: 0.05); XCTAssertEqual(f.cross, 2.6, accuracy: 0.05)
        XCTAssertNil(try AirportWeather.parse(Data()))
        XCTAssertNil(try AirportWeather.parse(Data("[]".utf8)))
    }

    func testVariableWindHasNoDirection() throws {
        let w = try XCTUnwrap(AirportWeather.parse(Data(#"[{"rawOb":"X","obsTime":1798422660,"wdir":"VRB","wspd":3,"visib":6,"clouds":[]}]"#.utf8)))
        XCTAssertNil(w.windDirection); XCTAssertEqual(w.visibility, "6"); XCTAssertNil(w.ceilingFeet)
    }

    func testPhotoRequiresSecureLinks() {
        let good = #"{"status":200,"data":[{"image":"https://a.com/1.jpg","link":"https://a.com/1","photographer":"Ronald"}]}"#
        XCTAssertEqual(AircraftPhoto.parse(Data(good.utf8))?.photographer, "Ronald")
        XCTAssertNil(AircraftPhoto.parse(Data(good.replacingOccurrences(of: "https", with: "file").utf8)))
        XCTAssertNil(AircraftPhoto.parse(Data(#"{"status":404,"error":"no"}"#.utf8)))
    }

    func testSearchUnderstandsWhatPeopleType() {
        XCTAssertEqual(DetailService.queries(for: "BA 178").first, .callsign("BAW178"))
        XCTAssertEqual(DetailService.queries(for: "BAW178").first, .callsign("BAW178"))
        XCTAssertEqual(DetailService.queries(for: "n590jb").first, .registration("N590JB"))
        XCTAssertEqual(DetailService.queries(for: "G-XLEK").first, .registration("G-XLEK"))
        XCTAssertTrue(DetailService.queries(for: "a79e31").contains(.hex("a79e31")))
        XCTAssertEqual(DetailService.queries(for: "../etc"), [])
    }

    func testDetailLookupsRejectUnsafeIdentifiers() async throws {
        let http = HTTPClient { _ in XCTFail("should not reach the network"); throw FeedError.offline }
        let s = DetailService(http: http, gate: nil, allowance: nil)
        let photo = await s.photo(hex: "demo-X"), trace = await s.trace(hex: "../x"), weather = try await s.weather(icao: "K&F")
        XCTAssertNil(photo); XCTAssertNil(trace); XCTAssertNil(weather)
    }
}

final class SkyGeometryTests: XCTestCase {
    func testOverheadAndHorizon() throws {
        let overhead = try XCTUnwrap(SkyGeometry.sighting(of: plane(), at: jfk, from: jfk))
        XCTAssertEqual(overhead.elevation, 90, accuracy: 0.1)
        // 3,048 m high and 3,048 m away is 45 degrees up.
        let diagonal = try XCTUnwrap(SkyGeometry.sighting(of: plane(), at: jfk.moved(bearing: 135, metres: 3048), from: jfk))
        XCTAssertEqual(diagonal.elevation, 45, accuracy: 0.1); XCTAssertEqual(diagonal.azimuth, 135, accuracy: 0.1)
        XCTAssertNil(SkyGeometry.sighting(of: plane(feet: nil), at: jfk, from: jfk))
    }

    func testClosestApproach() throws {
        let west = jfk.moved(bearing: 270, metres: 15_433).moved(bearing: 0, metres: 2000)
        let c = try XCTUnwrap(SkyGeometry.closestApproach(of: plane(at: west, track: 90), at: west, to: jfk))
        XCTAssertEqual(c.seconds, 100, accuracy: 2); XCTAssertEqual(c.metres, 2000, accuracy: 60)
        XCTAssertNil(SkyGeometry.closestApproach(of: plane(at: west, track: 270), at: west, to: jfk))
    }

    func testZoomKeepsThePointUnderThePointer() {
        let p = MapProjection(center: jfk, radius: 40_000, size: CGSize(width: 800, height: 600)), at = CGPoint(x: 620, y: 140), held = p.coordinate(at: at)
        let q = MapProjection(center: p.center(zoomingTo: 10_000, around: at), radius: 10_000, size: p.size).point(held)
        XCTAssertEqual(q.x, at.x, accuracy: 1.5); XCTAssertEqual(q.y, at.y, accuracy: 1.5)
        let round = p.point(p.coordinate(at: at))
        XCTAssertEqual(round.x, at.x, accuracy: 0.01)
    }
}

final class AlertAndLogTests: XCTestCase {
    func testAlertRulesRespectSettingsAndPriority() {
        var a = plane(), s = AppSettings()
        a.squawk = "7700"; a.flags = 1; a.typeCode = "A388"; a.registration = "A6-EEO"
        XCTAssertNil(AlertRules.reason(for: a, s))
        s.alertRare = true; XCTAssertEqual(AlertRules.reason(for: a, s), .rare)
        s.alertMilitary = true; XCTAssertEqual(AlertRules.reason(for: a, s), .military)
        s.alertWatched = true; s.watchlist = ["A6-EEO"]; XCTAssertEqual(AlertRules.reason(for: a, s), .watched)
        s.alertEmergencies = true
        if case .emergency = AlertRules.reason(for: a, s) {} else { XCTFail("emergency comes first") }
        XCTAssertNil(AlertRules.reason(for: plane(), s))
    }

    @MainActor func testLogbookCountsVisitsAndPersists() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID())/log.json"), t = Date()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let log = Logbook(url: url), far = plane(at: jfk.moved(bearing: 0, metres: 9000)), near = plane(at: jfk.moved(bearing: 0, metres: 1000), feet: 4000)
        log.record([far], from: jfk, now: t)
        log.record([near], from: jfk, now: t.addingTimeInterval(20))
        log.record([far], from: jfk, now: t.addingTimeInterval(8000))
        var demo = far; demo.id = "demo-X"; log.record([demo], from: jfk, now: t)
        let e = try XCTUnwrap(log.entries["abc123"])
        XCTAssertEqual(log.entries.count, 1); XCTAssertEqual(e.visits, 2); XCTAssertEqual(e.closestMetres, 1000, accuracy: 5); XCTAssertEqual(e.highestFeet, 10_000)
        log.save()
        XCTAssertEqual(Logbook(url: url).entries["abc123"]?.visits, 2)
        try Data("broken".utf8).write(to: url)
        XCTAssertTrue(Logbook(url: url).entries.isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path).filter { $0.contains("damaged") }.count, 1)
    }

    func testPrivateOwnersAreNotNamed() {
        var a = plane()
        a.owner = "SMITH JOHN A"; XCTAssertNil(a.publicOwner)
        a.owner = "JETBLUE AIRWAYS CORP"; XCTAssertEqual(a.publicOwner, "Jetblue Airways Corp")
    }

    func testRadioCallsigns() { XCTAssertEqual(Telephony.spoken("BAW178"), "Speedbird 178"); XCTAssertNil(Telephony.spoken("N590JB")) }
}
