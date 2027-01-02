import Cocoa

@MainActor
enum GlassSurface {
    static func install(in root: NSView) {
        if #available(macOS 26, *) {
            #if compiler(>=6.2)
            let glass = NSGlassEffectView()
            glass.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(glass, positioned: .below, relativeTo: nil)
            NSLayoutConstraint.activate([
                glass.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                glass.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                glass.topAnchor.constraint(equalTo: root.topAnchor),
                glass.bottomAnchor.constraint(equalTo: root.bottomAnchor)
            ])
            #else
            installMaterial(in: root)
            #endif
        } else {
            installMaterial(in: root)
        }
    }

    private static func installMaterial(in root: NSView) {
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(effect, positioned: .below, relativeTo: nil)
        NSLayoutConstraint.activate([
            effect.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            effect.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            effect.topAnchor.constraint(equalTo: root.topAnchor),
            effect.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
    }
}
