import Cocoa
import SwiftUI

/// Shared macOS 14 glass backdrop for AppKit-owned controls.
@MainActor
enum GlassSurface {
    static func install(in root: NSView) {
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.translatesAutoresizingMaskIntoConstraints = false

        let material = NSHostingView(rootView: Rectangle().fill(.ultraThinMaterial).allowsHitTesting(false))
        material.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(material)
        NSLayoutConstraint.activate([
            material.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            material.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            material.topAnchor.constraint(equalTo: effect.topAnchor),
            material.bottomAnchor.constraint(equalTo: effect.bottomAnchor)
        ])
        root.addSubview(effect, positioned: .below, relativeTo: nil)
        NSLayoutConstraint.activate([
            effect.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            effect.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            effect.topAnchor.constraint(equalTo: root.topAnchor),
            effect.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
    }
}
