import Foundation

enum Action: CaseIterable {
    case idle, walk, jump, wave, sit, sleep
    case held, fall

    /// Các động tác nhân vật tự chọn; held và fall chỉ xảy ra khi người dùng kéo thả.
    static let spontaneous: [Action] = [.idle, .walk, .jump, .wave, .sit, .sleep]
}

/// Vị trí và hành vi của nhân vật; x là tâm nhân vật, y là độ cao so với mặt đất.
struct Pet {
    var x: CGFloat
    var y: CGFloat = 0
    var facingRight = true
    var action = Action.idle
    var time: CGFloat = 0
    private var duration: CGFloat = 2
    private var targetX: CGFloat = 0

    init(x: CGFloat) { self.x = x }

    mutating func step(_ dt: CGFloat, in range: ClosedRange<CGFloat>) {
        time += dt
        var done = time >= duration
        switch action {
        case .walk:
            let distance = 70 * dt
            // Màn hình có thể nhỏ lại khi đang đi, nên giới hạn lại đích mỗi bước.
            targetX = clamp(targetX, range)
            done = abs(targetX - x) <= distance
            x = done ? targetX : x + (facingRight ? distance : -distance)
        case .jump:
            let p = min(time / duration, 1)
            y = 4 * 90 * p * (1 - p)
            x += (facingRight ? 60 : -60) * dt
        case .held: done = false
        case .fall:
            y = max(0, y - 1800 * time * dt)
            done = y == 0
        default: break
        }
        x = clamp(x, range)
        if done { start(Action.spontaneous.filter { $0 != action }.randomElement()!, in: range) }
    }

    mutating func start(_ next: Action, in range: ClosedRange<CGFloat>) {
        action = next
        time = 0
        if next != .held && next != .fall { y = 0 }
        switch next {
        case .walk:
            targetX = .random(in: range)
            facingRight = targetX > x
        case .jump: duration = 0.7
        case .idle, .wave: duration = .random(in: 2...4)
        case .sit: duration = .random(in: 4...8)
        case .sleep: duration = .random(in: 8...15)
        case .held, .fall: break
        }
    }

    private func clamp(_ v: CGFloat, _ r: ClosedRange<CGFloat>) -> CGFloat {
        min(max(v, r.lowerBound), r.upperBound)
    }
}
