import AppKit

let canvas = NSSize(width: 200, height: 250)

private func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}
private let line = rgb(0x3A2A2E), skin = rgb(0xFFE0CC), hair = rgb(0x2E2526), pink = rgb(0xFF9A9A)
private let green = rgb(0x23804F), greenDark = rgb(0x17633C), red = rgb(0xE0313F)
private let cream = rgb(0xFFF6E3), white = rgb(0xFFFFFF), gold = rgb(0xFFD15C)

private func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }

private func shape(_ fill: NSColor?, width: CGFloat = 2, _ build: (NSBezierPath) -> Void) {
    let p = NSBezierPath()
    p.lineJoinStyle = .round
    p.lineCapStyle = .round
    build(p)
    if let fill { fill.setFill(); p.fill() }
    if width > 0 { line.setStroke(); p.lineWidth = width; p.stroke() }
}

private func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: NSColor, width: CGFloat = 0) {
    shape(fill, width: width) { $0.appendOval(in: NSRect(x: x - w / 2, y: y - h / 2, width: w, height: h)) }
}

/// Tay/chân: một nét tròn đầu có viền.
private func limb(_ a: NSPoint, _ b: NSPoint, _ width: CGFloat, _ color: NSColor) {
    let p = NSBezierPath()
    p.move(to: a); p.line(to: b)
    p.lineCapStyle = .round
    line.setStroke(); p.lineWidth = width + 4; p.stroke()
    color.setStroke(); p.lineWidth = width; p.stroke()
}

/// Các mảnh ghép thành nhân vật. Nhịp tay chân tính theo bước 1/16 (lệch chưa tới nửa điểm) để số ảnh có hạn.
private enum Part: Hashable {
    case leg(Int), legTucked, seatedFeet
    case armDown(Int), armUp, armWaving(Int)
    case torso, head(Action, blink: Bool), z

    /// Vùng của mảnh trong khung `canvas`; càng khít càng ít bộ nhớ.
    var rect: NSRect {
        switch self {
        case .leg, .legTucked: NSRect(x: 77, y: 4, width: 48, height: 56)
        case .seatedFeet: NSRect(x: 58, y: 4, width: 84, height: 42)
        case .armDown: NSRect(x: 46, y: 56, width: 48, height: 44)
        case .armUp, .armWaving: NSRect(x: 16, y: 80, width: 78, height: 48)
        case .torso: NSRect(x: 54, y: 38, width: 92, height: 70)
        case .head: NSRect(x: 38, y: 92, width: 124, height: 158)
        case .z: NSRect(x: 0, y: 0, width: 24, height: 32)
        }
    }

    func draw() {
        switch self {
        case .leg(let s): drawLeg(CGFloat(s) / 16, tuck: CGFloat(max(0, s)) / 16 * 5)
        case .legTucked: drawLeg(0, tuck: 8)
        case .seatedFeet: drawSeatedFeet()
        case .armDown(let s): drawArm(to: pt(62 - CGFloat(s) / 16 * 6, 66))
        case .armUp: drawArm(to: pt(36, 112))
        case .armWaving(let s): drawArm(to: pt(32 - CGFloat(s) / 16 * 7, 118))
        case .torso: drawTorso()
        case .head(let action, let blink): drawHead(action, blink: blink)
        case .z: drawZ()
        }
    }

    /// Luôn vẽ ở 2x cho màn hình Retina; màn hình 1x tự thu nhỏ.
    func render() -> CGImage {
        // BGRA là định dạng gốc của Core Animation, nên nó không phải tạo thêm bản chuyển đổi.
        let context = CGContext(data: nil, width: Int(rect.width * 2), height: Int(rect.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.scaleBy(x: 2, y: 2)
        context.translateBy(x: -rect.minX, y: -rect.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()!
    }
}

private final class PartLayer: CALayer { var part: Part? }

/// Nhân vật ghép từ các layer: mỗi mảnh chỉ vẽ một lần thành ảnh, sau đó GPU dịch và xoay.
final class PetFigure {
    let root = CALayer()
    private let figure = CALayer()
    private let rightLeg = PartLayer(), leftLeg = PartLayer(), leftArm = PartLayer(), rightArm = PartLayer()
    private let torso = PartLayer(), feet = PartLayer(), head = PartLayer()
    private let zs = [PartLayer(), PartLayer(), PartLayer()]
    private var images: [Part: CGImage] = [:]

    init() {
        root.frame = NSRect(origin: .zero, size: canvas)
        figure.frame = root.bounds
        root.addSublayer(figure)
        for layer in [rightLeg, leftLeg, leftArm, rightArm, torso, feet, head] { figure.addSublayer(layer) }
        for z in zs { root.addSublayer(z) }
    }

    /// Chân chạm y = 8 trong khung `canvas`.
    func show(_ pet: Pet, at origin: NSPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        root.frame.origin = origin
        let t = pet.time, action = pet.action
        let seated = action == .sit || action == .sleep
        let airborne = action == .jump || action == .fall
        let armsUp = airborne || action == .held
        let step = sixteenths(action == .walk ? sin(t * 9) : action == .held ? sin(t * 6) * 0.5 : 0)
        let bob = action == .walk ? abs(cos(t * 9)) * 3 : sin(t * 2.5) * 1.2
        let lift = bob - (seated ? 26 : 8)

        figure.setAffineTransform(CGAffineTransform(scaleX: pet.facingRight ? 1 : -1, y: 1))
        rightLeg.isHidden = seated
        leftLeg.isHidden = seated
        feet.isHidden = !seated
        if seated {
            place(feet, .seatedFeet)
        } else {
            place(rightLeg, airborne ? .legTucked : .leg(-step), dx: 13)
            place(leftLeg, airborne ? .legTucked : .leg(step), dx: -13)
        }
        // Tay phải là ảnh gương của tay trái.
        place(leftArm, armsUp ? .armUp : .armDown(step), dy: lift)
        place(rightArm, armsUp ? .armUp : action == .wave ? .armWaving(sixteenths(sin(t * 10))) : .armDown(-step), dy: lift, mirrored: true)
        place(torso, .torso, dy: lift)
        // Các động tác có cùng nét mặt dùng chung ảnh.
        let face = armsUp ? .jump : action == .sit ? .idle : action
        let blink = t.truncatingRemainder(dividingBy: 3) > 2.85 && face != .sleep && face != .wave
        place(head, .head(face, blink: blink), dy: lift, degrees: action == .sleep ? -7 + sin(t * 1.5) * 2 : sin(t * 1.7) * 1.5)

        for (i, z) in zs.enumerated() {
            z.isHidden = action != .sleep
            if z.isHidden { continue }
            let p = (t * 0.4 + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
            place(z, .z)
            z.anchorPoint = .zero
            z.position = pt(96 + (pet.facingRight ? 1 : -1) * (46 + p * 24), 150 + p * 45)
            z.setAffineTransform(CGAffineTransform(scaleX: 0.5 + p / 2, y: 0.5 + p / 2))
            z.opacity = Float(1 - p)
        }
    }

    private func sixteenths(_ v: CGFloat) -> Int { Int((v * 16).rounded()) }

    /// Đặt mảnh vào layer, dịch đi (dx, dy), xoay và lật quanh cổ (100, 100).
    private func place(_ layer: PartLayer, _ part: Part, dx: CGFloat = 0, dy: CGFloat = 0, degrees: CGFloat = 0, mirrored: Bool = false) {
        if layer.part != part {
            layer.part = part
            let image = images[part] ?? part.render()
            images[part] = image
            layer.contents = image
            let rect = part.rect
            layer.bounds = NSRect(origin: .zero, size: rect.size)
            layer.anchorPoint = pt((100 - rect.minX) / rect.width, (100 - rect.minY) / rect.height)
        }
        layer.position = pt(100 + dx, 100 + dy)
        layer.setAffineTransform(CGAffineTransform(rotationAngle: degrees * .pi / 180).scaledBy(x: mirrored ? -1 : 1, y: 1))
    }
}

/// Một chân, hông ở x = 100.
private func drawLeg(_ step: CGFloat, tuck: CGFloat) {
    let foot = pt(100 + step * 10, 17 + tuck)
    limb(pt(100, 46), pt(foot.x, foot.y + 4), 15, red)
    shape(red) { $0.appendRoundedRect(NSRect(x: foot.x - 10, y: foot.y - 8, width: 23, height: 15), xRadius: 7, yRadius: 7) }
}

private func drawSeatedFeet() {
    for x in [CGFloat(76), 124] {
        limb(pt(x, 32), pt(x, 26), 15, skin)
        oval(x, 20, 25, 23, red, width: 2)
    }
}

/// Tay trái; ống tay áo dừng trước bàn tay.
private func drawArm(to hand: NSPoint) {
    let shoulder = pt(84, 90)
    oval(hand.x, hand.y, 14, 14, skin, width: 2)
    limb(shoulder, pt(shoulder.x + (hand.x - shoulder.x) * 0.75, shoulder.y + (hand.y - shoulder.y) * 0.75), 13, cream)
}

private func drawTorso() {
    // Yếm liền quần phồng
    shape(green) {
        $0.move(to: pt(84, 102))
        $0.curve(to: pt(68, 50), controlPoint1: pt(78, 84), controlPoint2: pt(64, 66))
        $0.curve(to: pt(97, 47), controlPoint1: pt(74, 42), controlPoint2: pt(92, 41))
        $0.line(to: pt(100, 52))
        $0.line(to: pt(103, 47))
        $0.curve(to: pt(132, 50), controlPoint1: pt(108, 41), controlPoint2: pt(126, 42))
        $0.curve(to: pt(116, 102), controlPoint1: pt(136, 66), controlPoint2: pt(122, 84))
        $0.close()
    }
    // Ông già Noel trên túi áo
    oval(117, 66, 13, 12, white, width: 1)
    oval(117, 69, 8, 6, skin)
    shape(red, width: 1) { $0.move(to: pt(111, 71)); $0.line(to: pt(120, 80)); $0.line(to: pt(123, 71)); $0.close() }
    oval(117, 67, 3, 3, red)
    // Cổ áo elf nhọn, gắn bông đỏ
    shape(greenDark) {
        $0.move(to: pt(82, 104))
        $0.line(to: pt(62, 84)); $0.line(to: pt(82, 86))
        $0.line(to: pt(100, 66)); $0.line(to: pt(118, 86))
        $0.line(to: pt(138, 84)); $0.line(to: pt(118, 104))
        $0.close()
    }
    for p in [pt(62, 84), pt(100, 65), pt(138, 84)] { oval(p.x, p.y, 10, 10, red, width: 1.5) }
    // Nơ đỏ và chuông vàng
    shape(red, width: 1.5) {
        $0.move(to: pt(100, 90)); $0.line(to: pt(90, 96)); $0.line(to: pt(90, 84)); $0.close()
        $0.move(to: pt(100, 90)); $0.line(to: pt(110, 96)); $0.line(to: pt(110, 84)); $0.close()
    }
    oval(100, 89, 8, 8, gold, width: 1.5)
}

private func drawHead(_ action: Action, blink: Bool) {
    for x in [CGFloat(51), 149] {
        oval(x, 128, 17, 21, skin, width: 2)
        oval(x, 128, 8, 11, pink.withAlphaComponent(0.6))
    }
    // Mặt bầu, má phính
    shape(skin) {
        $0.move(to: pt(54, 146))
        $0.curve(to: pt(100, 97), controlPoint1: pt(46, 112), controlPoint2: pt(70, 97))
        $0.curve(to: pt(146, 146), controlPoint1: pt(130, 97), controlPoint2: pt(154, 112))
        $0.curve(to: pt(54, 146), controlPoint1: pt(140, 190), controlPoint2: pt(60, 190))
    }
    let look: CGFloat = action == .walk ? 4 : 0
    for (x, side) in [(80 + look, CGFloat(-1)), (120 + look, 1)] {
        oval(x + side * 8 - look, 111, 17, 10, pink.withAlphaComponent(0.6))
        if action == .sleep || action == .wave || blink {
            // Vẫy tay thì cười tít mắt (cong lên), ngủ và chớp mắt thì cong xuống.
            let curve: CGFloat = action == .wave ? 9 : -6
            shape(nil, width: 2.8) {
                $0.move(to: pt(x - 8, 125))
                $0.curve(to: pt(x + 8, 125), controlPoint1: pt(x - 4, 125 + curve), controlPoint2: pt(x + 4, 125 + curve))
            }
        } else {
            let eye = NSBezierPath(ovalIn: NSRect(x: x - 8, y: 116, width: 16, height: 19))
            NSGradient(starting: rgb(0x9A6240), ending: rgb(0x2A1815))!.draw(in: eye, angle: 90)
            line.setStroke(); eye.lineWidth = 1.5; eye.stroke()
            oval(x, 125, 7, 9, rgb(0x1E1211))
            oval(x - 3, 130, 6, 6, white)
            oval(x + 3, 120, 3, 3, white)
            shape(nil, width: 2.5) {
                $0.move(to: pt(x - 9, 130))
                $0.curve(to: pt(x + 9, 130), controlPoint1: pt(x - 5, 138), controlPoint2: pt(x + 5, 138))
            }
        }
        // Lông mày nhạt
        let brow = NSBezierPath()
        brow.move(to: pt(x - 6, 143))
        brow.curve(to: pt(x + 6, 143), controlPoint1: pt(x - 2, 146), controlPoint2: pt(x + 2, 146))
        hair.withAlphaComponent(0.55).setStroke(); brow.lineWidth = 2.5; brow.lineCapStyle = .round; brow.stroke()
    }
    oval(100 + look, 115, 7, 4, rgb(0xF2B59B))
    if [.wave, .jump, .held, .fall].contains(action) {
        shape(rgb(0xC94B5B), width: 1.5) {
            $0.move(to: pt(92, 110))
            $0.curve(to: pt(108, 110), controlPoint1: pt(94, 98), controlPoint2: pt(106, 98))
            $0.close()
        }
    } else if action == .sleep {
        oval(100, 107, 5, 5, rgb(0xC94B5B), width: 1.5)
    } else {
        shape(nil, width: 1.8) {
            $0.move(to: pt(93 + look, 109))
            $0.curve(to: pt(107 + look, 109), controlPoint1: pt(96 + look, 103), controlPoint2: pt(104 + look, 103))
        }
    }
    // Tóc tơ ló ra dưới vành mũ
    shape(hair, width: 0) {
        $0.move(to: pt(54, 166))
        for p in [(53, 133), (60, 149), (67, 145), (73, 154), (82, 149), (90, 157), (97, 150), (104, 157),
                  (112, 149), (120, 155), (129, 146), (134, 152), (141, 147), (147, 133), (146, 166)] {
            $0.line(to: pt(CGFloat(p.0), CGFloat(p.1)))
        }
        $0.close()
    }
    drawHat()
}

/// Mũ cây thông: viền kem lượn sóng, bông màu và ngôi sao trên đỉnh.
private func drawHat() {
    shape(green) {
        $0.move(to: pt(48, 146))
        $0.curve(to: pt(112, 236), controlPoint1: pt(50, 188), controlPoint2: pt(90, 200))
        $0.curve(to: pt(152, 146), controlPoint1: pt(126, 206), controlPoint2: pt(152, 188))
        $0.curve(to: pt(48, 146), controlPoint1: pt(132, 169), controlPoint2: pt(68, 169))
        $0.close()
    }
    func trim(_ x: CGFloat) -> CGFloat { 178 - pow((x - 100) / 46, 2) * 15 }
    let wave = NSBezierPath()
    wave.move(to: pt(54, trim(54)))
    for x in stride(from: CGFloat(56), through: 146, by: 2) { wave.line(to: pt(x, trim(x) + 4 * sin((x - 54) * .pi / 9.2))) }
    wave.lineCapStyle = .round; wave.lineJoinStyle = .round
    line.setStroke(); wave.lineWidth = 6.5; wave.stroke()
    cream.setStroke(); wave.lineWidth = 4; wave.stroke()
    for (i, x) in stride(from: CGFloat(58), through: 142, by: 21).enumerated() {
        oval(x, trim(x) + 6, 9, 9, i % 2 == 0 ? red : white, width: 1.2)
    }
    for (x, y, color) in [(CGFloat(86), CGFloat(196), gold), (101, 192, red), (117, 197, white), (130, 191, gold),
                          (101, 208, white), (116, 211, red), (110, 222, gold)] {
        oval(x, y, 6, 6, color, width: 1)
    }
    shape(gold, width: 1.5) {
        for i in 0..<10 {
            let r: CGFloat = i % 2 == 0 ? 10 : 4.5, a = CGFloat(i) * .pi / 5 + .pi / 2
            let p = pt(112 + r * cos(a), 236 + r * sin(a))
            if i == 0 { $0.move(to: p) } else { $0.line(to: p) }
        }
        $0.close()
    }
}

private func drawZ() {
    ("z" as NSString).draw(at: .zero, withAttributes: [
        .font: NSFont.boldSystemFont(ofSize: 24), .foregroundColor: greenDark, .strokeColor: white, .strokeWidth: -4,
    ])
}
