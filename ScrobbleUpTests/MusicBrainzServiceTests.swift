import Foundation
import Testing
@testable import scrobble_up

/// Answers 503 for the first request and a single recording after that.
final class BusyThenOKProtocol: URLProtocol {
	nonisolated(unsafe) static var requests = 0

	override class func canInit(with request: URLRequest) -> Bool { true }
	override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

	override func startLoading() {
		Self.requests += 1
		let status = Self.requests == 1 ? 503 : 200
		let body = status == 200 ? #"{"recordings":[{"id":"mbid-1","title":"Song"}]}"# : ""
		let response = HTTPURLResponse(
			url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
		client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
		client?.urlProtocol(self, didLoad: Data(body.utf8))
		client?.urlProtocolDidFinishLoading(self)
	}

	override func stopLoading() {}
}

struct MusicBrainzServiceTests {
	@Test func busyServerIsRetriedNotTreatedAsNotFound() async throws {
		let configuration = URLSessionConfiguration.ephemeral
		configuration.protocolClasses = [BusyThenOKProtocol.self]
		let http = HTTPHelper(userAgent: "tests", session: URLSession(configuration: configuration))
		let service = MusicBrainzService(http: http)

		let mbid = try await service.lookupRecordingMBID(artist: "Artist", track: "Song")

		#expect(mbid == "mbid-1")
		#expect(BusyThenOKProtocol.requests == 2)
	}
}
