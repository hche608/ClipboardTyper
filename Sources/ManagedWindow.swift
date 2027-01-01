import Cocoa

// MARK: - Managed Window Base Class

class ManagedWindow: NSWindow, NSWindowDelegate {
    var onClose: (() -> Void)?
    
    init(size: NSSize, title: String, styleMask: NSWindow.StyleMask = [.titled, .closable]) {
        let rect = NSRect(origin: .zero, size: size)
        super.init(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
        
        self.title = title
        self.center()
        self.isReleasedWhenClosed = false
        self.delegate = self
        self.level = .floating
    }
    
    /// Override in subclasses to release non-UI resources (event monitors, timers, callbacks).
    func releaseResources() {}
    
    // MARK: - NSWindowDelegate
    
    func windowWillClose(_ notification: Notification) {
        releaseResources()
        self.delegate = nil
        self.contentView = nil
        // Async: ensures NSWindow's internal close() stack fully unwinds before
        // the external reference is nilled (which may dealloc self).
        DispatchQueue.main.async { [weak self] in
            self?.onClose?()
            self?.onClose = nil
        }
    }
    
    func showWindow() {
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
