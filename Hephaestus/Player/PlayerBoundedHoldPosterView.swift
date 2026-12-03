import CoreGraphics
import Foundation
import SwiftUI

/// Stable identity includes the owning launch, even when two games use
/// the same poster URL. The identity is local-only, never logged.
struct PlayerHoldPosterViewIdentity: Hashable {
    let gameID: String
    let attempt: Int
    let url: URL
}

/// Cancellation alone is not authority to publish an asynchronous result.
struct PlayerHoldPosterLoadLease {
    private var active: UUID?

    mutating func begin() -> UUID {
        let token = UUID()
        active = token
        return token
    }

    mutating func revoke() { active = nil }

    func accepts(_ token: UUID, cancelled: Bool) -> Bool {
        !cancelled && active == token
    }
}

/// Decorative only: does not modify player readiness, input or telemetry.
/// The existing decoder is still main-actor isolated; scheduling and
/// transient ImageIO allocation acceptance remain separate work.
@MainActor
struct PlayerBoundedHoldPosterView: View {
    let url: URL
    let backendOrigin: URL
    @State private var lease = PlayerHoldPosterLoadLease()
    @State private var raster: CGImage?

    var body: some View {
        Group {
            if let raster {
                Image(decorative: raster, scale: 1, orientation: .up)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.black
            }
        }
        .task {
            guard !Task.isCancelled else { return }
            let token = lease.begin()
            raster = nil
            guard let bytes = await PlayerBoundedHoldPosterTransport.fetch(
                original: url, backendOrigin: backendOrigin
            ), lease.accepts(token, cancelled: Task.isCancelled) else { return }
            let decoded = PlayerHoldPosterRasterDecoder.decode(
                bytes, maximumDimension: PlayerHoldPosterRasterDecoder.maximumDisplayDimension
            )
            guard lease.accepts(token, cancelled: Task.isCancelled) else { return }
            raster = decoded
        }
        .onDisappear {
            lease.revoke()
            raster = nil
        }
    }
}
