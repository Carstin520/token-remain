import Darwin
import Foundation

/// TokenRemain spends nearly all of its life as a menu-bar title. Once the last
/// window is gone, hand back what drawing it needed.
@MainActor
enum BackgroundMemory {
    private static var pending: DispatchWorkItem?

    /// Runs shortly after the surface is released, because AppKit and SwiftUI
    /// finish tearing a window down over the next few run-loop turns. Opening
    /// another surface first cancels it.
    static func trimAfterClosingSurface() {
        cancelPendingTrim()
        let work = DispatchWorkItem {
            pending = nil
            BrandIcon.releaseLoadedArtwork()
            returnFreedPages()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    /// Freed blocks stay charged to the process until malloc is asked to return
    /// their pages to the system. Each refresh parses far more than it keeps.
    static func returnFreedPages() {
        malloc_zone_pressure_relief(nil, 0)
    }

    static func cancelPendingTrim() {
        pending?.cancel()
        pending = nil
    }
}
