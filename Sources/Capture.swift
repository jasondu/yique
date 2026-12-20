import AppKit
import ScreenCaptureKit
import Vision

struct Region {
    let display: CGDirectDisplayID
    let rect: CGRect
    let scale: CGFloat
    let anchor: CGPoint
    var isolatedWindow: CGWindowID?
    static func flipped(_ rect: CGRect, height: CGFloat) -> CGRect {
        CGRect(x:rect.minX,y:height-rect.maxY,width:rect.width,height:rect.height)
    }
    func recognize() async throws -> String {
        let content = try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
        guard let screen = content.displays.first(where: { $0.displayID == display }) else {
            throw Problem("显示器已断开，请重新框选")
        }
        let filter: SCContentFilter
        if let isolatedWindow {
            guard let window = content.windows.first(where:{ $0.windowID == isolatedWindow }) else {
                throw Problem("选定窗口已关闭，请重新框选")
            }
            filter = SCContentFilter(display:screen,including:[window])
        } else {
            let excluded = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            filter = SCContentFilter(display:screen,excludingApplications:excluded,exceptingWindows:[])
        }
        let config = SCStreamConfiguration()
        config.sourceRect = rect
        config.width = Int((rect.width * scale).rounded())
        config.height = Int((rect.height * scale).rounded())
        config.showsCursor = false
        try Task.checkCancellation()
        let image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
        return try Self.ocr(image)
    }
    static func ocr(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans","en-US","zh-Hant","ja-JP","ko-KR"]
        request.automaticallyDetectsLanguage = true
        try Task.checkCancellation()
        try VNImageRequestHandler(cgImage:image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator:"\n").clean
    }
}

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { close() }
}

@MainActor final class CropView: NSView {
    var start: CGPoint?
    var crop = CGRect.zero
    var done: ((Region?) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.crosshair) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.34).setFill()
        bounds.fill()
        crop.fill(using:.clear)
        NSColor.systemTeal.setStroke()
        NSBezierPath(rect:crop).stroke()
        ("拖动框选文字    Esc 取消" as NSString).draw(at:NSPoint(x:bounds.midX-84,y:bounds.maxY-90),
            withAttributes:[.foregroundColor:NSColor.white,.font:NSFont.systemFont(ofSize:15,weight:.medium)])
    }
    override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let point = event.locationInWindow
        crop = CGRect(x:start.x,y:start.y,width:point.x-start.x,height:point.y-start.y).standardized.integral.intersection(bounds)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        mouseDragged(with:event)
        guard crop.width > 2, crop.height > 2, let screen = window?.screen,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
        else { done?(nil); return }
        done?(Region(display:id,rect:Region.flipped(crop,height:bounds.height),scale:screen.backingScaleFactor,
                     anchor:CGPoint(x:screen.frame.minX+crop.minX,y:screen.frame.minY+crop.minY)))
    }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { done?(nil) } }
    override func rightMouseDown(with event: NSEvent) { done?(nil) }
}

@MainActor final class Cropper {
    var panels: [NSPanel] = []
    func cancel() {
        panels.forEach { $0.orderOut(nil); $0.contentView = nil }
        panels.removeAll()
    }
    func begin(_ complete: @escaping (Region) -> Void) {
        cancel()
        for screen in NSScreen.screens {
            let panel = FloatingPanel(contentRect:screen.frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            panel.isReleasedWhenClosed = false
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hidesOnDeactivate = false
            let view = CropView(frame:CGRect(origin:.zero,size:screen.frame.size))
            view.done = { [weak self] region in
                self?.cancel()
                if let region { complete(region) }
            }
            panel.contentView = view
            panel.makeFirstResponder(view)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        panels.first?.makeKey()
    }
}
