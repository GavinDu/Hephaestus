import Foundation
import Testing
@testable import Hephaestus

/// Wire contract for POST /v1/ingest. The client previously decoded
/// elements as `{name, role}` while the backend sends `{id, label, kind}`,
/// so every real ingest response failed to decode in the Create flow.
struct IngestResultContractTests {
    // Shape produced by the Go backend's model.IngestResult.
    private let backendJSON = """
    {
      "ingest_id": "a1b2c3",
      "elements": [
        {"id": "el_1", "label": "bear with crown", "kind": "character",
         "description": "a brown bear", "box": [0.1, 0.2, 0.5, 0.9], "confidence": 0.93},
        {"id": "el_2", "label": "heart", "kind": "prop", "description": "pink heart"}
      ],
      "guessed_intent": "Help the bear catch hearts",
      "keywords": [],
      "created_at": "2026-12-13T10:00:00Z",
      "has_source": true
    }
    """

    @Test func decodesBackendIngestResponse() throws {
        let result = try JSONDecoder().decode(IngestResult.self, from: Data(backendJSON.utf8))
        #expect(result.elements.count == 2)
        #expect(result.elements[0].name == "bear with crown")
        #expect(result.elements[0].role == "character")
        #expect(result.elements[0].box == [0.1, 0.2, 0.5, 0.9])
        #expect(result.elements[1].box == nil)
    }

    @Test func createBodyRoundTripsElementIdsAndBoxes() throws {
        let result = try JSONDecoder().decode(IngestResult.self, from: Data(backendJSON.utf8))
        let body = BackendAPI.CreateGameBody(ingest_id: result.ingest_id, elements: result.elements, intent: "x")
        let json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        let elements = try #require(json["elements"] as? [[String: Any]])
        #expect(elements[0]["id"] as? String == "el_1")
        #expect(elements[0]["label"] as? String == "bear with crown")
        #expect(elements[0]["kind"] as? String == "character")
        #expect((elements[0]["box"] as? [Double])?.count == 4)
        // The app builds in one request; the design review screen is gone.
        #expect(json["auto_confirm"] as? Bool == true)
    }
}
