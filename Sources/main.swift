import AppKit

final class PetView: NSView {
    var pet = Pet(x: 0)
    let figure = PetFigure()
    private var grip = NSPoint.zero

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        // Tọa độ màn hình, vì cửa sổ di chuyển theo chuột trong lúc kéo.
        let mouse = NSEvent.mouseLocation
        grip = NSPoint(x: mouse.x - pet.x, y: mouse.y - pet.y)
        pet.start(.held, in: pet.x...pet.x)
    }

    override func mouseDragged(with event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        pet.x = mouse.x - grip.x
        pet.y = max(0, mouse.y - grip.y)
    }

    override func mouseUp(with event: NSEvent) { pet.start(.fall, in: pet.x...pet.x) }

}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let view = PetView(frame: NSRect(origin: .zero, size: canvas))
    // Panel không kích hoạt app, để bấm vào nhân vật không cướp focus của app đang dùng.
    let window = NSPanel(contentRect: NSRect(origin: .zero, size: canvas), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        view.layer = CALayer()
        view.wantsLayer = true
        view.layer!.addSublayer(view.figure.root)
        window.contentView = view
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.hidesOnDeactivate = false
        // Không đặt ignoresMouseEvents: macOS tự cho bấm xuyên qua vùng trong suốt, gán false sẽ làm mất điều đó.
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        statusItem.button?.title = "💧"
        statusItem.button?.setAccessibilityLabel("Aqua Desktop")
        let menu = NSMenu()
        menu.addItem(withTitle: "Thoát", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        view.pet.x = NSScreen.screens.first?.visibleFrame.midX ?? 0
        window.delegate = self
        advance(0)
        window.orderFrontRegardless()
        schedule()
    }

    /// Khóa màn hình, tắt màn hình hoặc bị che hết thì dừng hẳn, không tốn CPU.
    func windowDidChangeOcclusionState(_ notification: Notification) { schedule() }

    private func schedule() {
        guard window.occlusionState.contains(.visible) else {
            timer?.invalidate()
            timer = nil
            return
        }
        // Đứng, ngồi, ngủ chỉ nhúc nhích dưới 1 điểm mỗi khung nên 15 hình/giây trông vẫn như 30.
        let interval = [.idle, .sit, .sleep].contains(view.pet.action) ? 1.0 / 15 : 1.0 / 30
        if timer?.timeInterval == interval { return }
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [unowned self] _ in
            advance(interval)
            schedule()
        }
        timer.tolerance = interval / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func advance(_ dt: CGFloat) {
        // shortcut: chỉ đi trên màn hình chính, mở rộng khi cần nhiều màn hình.
        guard let area = NSScreen.screens.first?.visibleFrame else { return }
        view.pet.step(dt, in: (area.minX + canvas.width / 2)...(area.maxX - canvas.width / 2))
        // Cửa sổ là một dải đứng yên dọc cạnh dưới, vì di chuyển cửa sổ tốn hơn nhiều so với di chuyển layer.
        // Chỉ khi bị nhấc hoặc đang rơi dải mới cao tới thanh menu; góc dưới trái không đổi nên hình không giật.
        let lifted = view.pet.action == .held || view.pet.action == .fall
        let strip = NSRect(x: area.minX, y: area.minY - 8, width: area.width,
                           height: lifted ? area.height + 8 : canvas.height + 90)
        if window.frame != strip { window.setFrame(strip, display: false) }
        view.figure.show(view.pet, at: NSPoint(x: (view.pet.x - canvas.width / 2 - strip.minX).rounded(), y: view.pet.y.rounded()))
    }
}

/// `--check <thư mục>`: mô phỏng 1 giờ hành vi và xuất ảnh từng động tác.
func check(_ dir: String) throws {
    let range: ClosedRange<CGFloat> = 100...900
    var pet = Pet(x: 500), seen = Set<Action>()
    for _ in 0..<(3600 * 30) {
        pet.step(1.0 / 30, in: range)
        seen.insert(pet.action)
        precondition(range.contains(pet.x) && (0...90).contains(pet.y), "ra ngoài màn hình")
    }
    precondition(seen == Set(Action.spontaneous), "có động tác không bao giờ chạy")

    pet.start(.held, in: range)
    pet.y = 500
    for _ in 0..<300 { pet.step(1.0 / 30, in: range) }
    precondition(pet.action == .held && pet.y == 500, "tự rơi khi đang bị giữ")
    pet.start(.fall, in: range)
    var last = pet.y, frames = 0
    while pet.action == .fall {
        pet.step(1.0 / 30, in: range)
        frames += 1
        precondition(pet.y <= last && frames < 60, "rơi sai")
        last = pet.y
    }
    precondition(pet.y == 0, "không chạm đất")

    for action in Action.allCases {
        var pet = Pet(x: 500)
        pet.start(action, in: range)
        pet.facingRight = true
        pet.time = 0.5
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 500, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = canvas
        let figure = PetFigure()
        figure.show(pet, at: .zero)
        figure.root.render(in: NSGraphicsContext(bitmapImageRep: rep)!.cgContext)
        precondition(rep.colorAt(x: 2, y: 2)!.alphaComponent == 0, "nền không trong suốt")
        precondition(rep.colorAt(x: 200, y: 300)!.alphaComponent == 1, "không vẽ được nhân vật")
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(action).png"))
    }
    print("OK")
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--check" {
    try check(CommandLine.arguments[2])
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
