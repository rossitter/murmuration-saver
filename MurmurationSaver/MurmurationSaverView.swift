import AppKit
import ScreenSaver

private enum BehaviorMode: String, CaseIterable {
    case flocking = "Flocking"
    case swarming = "Swarming"
    case schooling = "Schooling"
    case murmuration = "Murmuration"
    case predatorPanic = "Predator Panic"
    case vortexRing = "Vortex Ring"
    case splitMerge = "Split/Merge"
}

private enum IntensityKind: String, CaseIterable {
    case flow = "Flow"
    case chaos = "Chaos"
    case special = "Special"
}

private struct ModeParameters {
    let separation: CGFloat
    let alignment: CGFloat
    let cohesion: CGFloat
    let wander: CGFloat
    let centerBias: CGFloat
    let maxSpeed: CGFloat
    let maxForce: CGFloat
    let neighborRadius: CGFloat
    let separationRadius: CGFloat
    let predatorAvoidance: CGFloat
    let vortexStrength: CGFloat
}

private struct Boid {
    var position: CGPoint
    var velocity: CGVector
    var hue: CGFloat
    var size: CGFloat
}

@objc(MurmurationSaverView)
final class MurmurationSaverView: ScreenSaverView {
    private let defaultsKeyMode = "mode"
    private let defaultsKeyCount = "boidCount"
    private let defaultsKeyCameraIntensity = "cameraIntensity"

    private var boids: [Boid] = []
    private var mode: BehaviorMode = .murmuration
    private var boidCount: Int = 250
    private var lastBounds: CGRect = .zero
    private var simulationTime: CGFloat = 0

    private var showDebugHUD = true
    private var cameraIntensity: CGFloat = 1.0
    private var modeIntensities: [BehaviorMode: [IntensityKind: CGFloat]] = [:]

    private var configSheet: NSWindow?
    private var modePopup: NSPopUpButton?
    private var countSlider: NSSlider?
    private var countLabel: NSTextField?
    private var cameraSlider: NSSlider?
    private var cameraLabel: NSTextField?
    private var flowSlider: NSSlider?
    private var flowLabel: NSTextField?
    private var chaosSlider: NSSlider?
    private var chaosLabel: NSTextField?
    private var specialSlider: NSSlider?
    private var specialLabel: NSTextField?

    required init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / 60.0
        loadDefaults()
        if isPreview {
            boidCount = min(boidCount, 120)
            showDebugHUD = false
            cameraIntensity = min(cameraIntensity, 0.8)
        }
        initializeBoids(in: bounds)
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func startAnimation() {
        super.startAnimation()
        if boids.isEmpty {
            initializeBoids(in: bounds)
        }
    }

    override func animateOneFrame() {
        if bounds != lastBounds {
            lastBounds = bounds
            clampAllBoidsToBounds(bounds)
        }

        let dt = CGFloat(animationTimeInterval)
        simulationTime += dt
        stepSimulation(dt: dt)
        setNeedsDisplay(bounds)
    }

    override func draw(_ rect: NSRect) {
        drawBackground(in: bounds)

        let camera = currentCameraTransform(in: bounds)
        NSGraphicsContext.saveGraphicsState()
        camera.transform.concat()
        drawBoids(zoom: camera.zoom)
        if mode == .predatorPanic {
            drawPredatorMarker(cameraZoom: camera.zoom)
        }
        NSGraphicsContext.restoreGraphicsState()

        if showDebugHUD {
            drawDebugHUD()
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let chars = event.charactersIgnoringModifiers?.lowercased() else { return }

        switch chars {
        case "d":
            showDebugHUD.toggle()
        case "m":
            mode = nextMode(after: mode)
            initializeBoids(in: bounds)
            saveDefaults()
        case "n":
            mode = previousMode(before: mode)
            initializeBoids(in: bounds)
            saveDefaults()
        case "+", "=":
            boidCount = min(900, boidCount + 25)
            initializeBoids(in: bounds)
            saveDefaults()
        case "-", "_":
            boidCount = max(60, boidCount - 25)
            initializeBoids(in: bounds)
            saveDefaults()
        case "r":
            initializeBoids(in: bounds)
        case "[":
            cameraIntensity = max(0, cameraIntensity - 0.1)
            saveDefaults()
        case "]":
            cameraIntensity = min(2.0, cameraIntensity + 0.1)
            saveDefaults()
        default:
            super.keyDown(with: event)
        }
    }

    override var hasConfigureSheet: Bool { true }

    override var configureSheet: NSWindow? {
        if configSheet == nil {
            configSheet = buildConfigureSheet()
        }
        refreshControls()
        return configSheet
    }

    private func defaultIntensityMap() -> [BehaviorMode: [IntensityKind: CGFloat]] {
        var map: [BehaviorMode: [IntensityKind: CGFloat]] = [:]
        for m in BehaviorMode.allCases {
            map[m] = [.flow: 1.0, .chaos: 1.0, .special: 1.0]
        }
        return map
    }

    private func intensity(for mode: BehaviorMode, kind: IntensityKind) -> CGFloat {
        modeIntensities[mode]?[kind] ?? 1.0
    }

    private func setIntensity(_ value: CGFloat, for mode: BehaviorMode, kind: IntensityKind) {
        var entry = modeIntensities[mode] ?? [.flow: 1.0, .chaos: 1.0, .special: 1.0]
        entry[kind] = min(max(value, 0.2), 2.2)
        modeIntensities[mode] = entry
    }

    private func nextMode(after current: BehaviorMode) -> BehaviorMode {
        guard let idx = BehaviorMode.allCases.firstIndex(of: current) else { return .murmuration }
        let nextIdx = (idx + 1) % BehaviorMode.allCases.count
        return BehaviorMode.allCases[nextIdx]
    }

    private func previousMode(before current: BehaviorMode) -> BehaviorMode {
        guard let idx = BehaviorMode.allCases.firstIndex(of: current) else { return .murmuration }
        let prevIdx = (idx - 1 + BehaviorMode.allCases.count) % BehaviorMode.allCases.count
        return BehaviorMode.allCases[prevIdx]
    }

    private func params(for mode: BehaviorMode) -> ModeParameters {
        switch mode {
        case .flocking:
            return .init(
                separation: 1.8, alignment: 1.0, cohesion: 0.95, wander: 0.1, centerBias: 0.08,
                maxSpeed: 170, maxForce: 100, neighborRadius: 72, separationRadius: 20,
                predatorAvoidance: 0, vortexStrength: 0
            )
        case .swarming:
            return .init(
                separation: 0.7, alignment: 0.35, cohesion: 1.55, wander: 0.28, centerBias: 0.16,
                maxSpeed: 220, maxForce: 140, neighborRadius: 88, separationRadius: 16,
                predatorAvoidance: 0, vortexStrength: 0
            )
        case .schooling:
            return .init(
                separation: 1.1, alignment: 1.6, cohesion: 0.9, wander: 0.08, centerBias: 0.05,
                maxSpeed: 190, maxForce: 110, neighborRadius: 82, separationRadius: 18,
                predatorAvoidance: 0, vortexStrength: 0
            )
        case .murmuration:
            return .init(
                separation: 0.9, alignment: 1.2, cohesion: 1.2, wander: 0.42, centerBias: 0.1,
                maxSpeed: 250, maxForce: 160, neighborRadius: 96, separationRadius: 20,
                predatorAvoidance: 0.2, vortexStrength: 0
            )
        case .predatorPanic:
            return .init(
                separation: 1.4, alignment: 0.9, cohesion: 0.72, wander: 0.24, centerBias: 0.03,
                maxSpeed: 320, maxForce: 220, neighborRadius: 96, separationRadius: 24,
                predatorAvoidance: 2.2, vortexStrength: 0
            )
        case .vortexRing:
            return .init(
                separation: 0.8, alignment: 1.0, cohesion: 0.85, wander: 0.12, centerBias: 0.06,
                maxSpeed: 230, maxForce: 150, neighborRadius: 84, separationRadius: 18,
                predatorAvoidance: 0, vortexStrength: 1.55
            )
        case .splitMerge:
            return .init(
                separation: 1.05, alignment: 1.3, cohesion: 1.1, wander: 0.18, centerBias: 0.02,
                maxSpeed: 210, maxForce: 130, neighborRadius: 92, separationRadius: 20,
                predatorAvoidance: 0, vortexStrength: 0.25
            )
        }
    }

    private func predatorPosition(in rect: CGRect) -> CGPoint {
        let orbitX = rect.width * 0.3
        let orbitY = rect.height * 0.23
        return CGPoint(
            x: rect.midX + cos(simulationTime * 0.8) * orbitX,
            y: rect.midY + sin(simulationTime * 1.25) * orbitY
        )
    }

    private func splitMergeTargets(in rect: CGRect) -> (CGPoint, CGPoint) {
        let spread = 0.12 + (sin(simulationTime * 0.55) + 1) * 0.24
        let dy = cos(simulationTime * 0.9) * rect.height * 0.1
        let offset = rect.width * spread
        let left = CGPoint(x: rect.midX - offset, y: rect.midY + dy)
        let right = CGPoint(x: rect.midX + offset, y: rect.midY - dy)
        return (left, right)
    }

    private func currentCameraTransform(in rect: CGRect) -> (transform: AffineTransform, zoom: CGFloat) {
        let intensity = cameraIntensity
        let driftX = sin(simulationTime * 0.17) * rect.width * 0.018 * intensity
        let driftY = cos(simulationTime * 0.14) * rect.height * 0.014 * intensity
        let zoom = 1.0 + sin(simulationTime * 0.22) * 0.022 * intensity

        var t = AffineTransform.identity
        t.translate(x: rect.midX + driftX, y: rect.midY + driftY)
        t.scale(zoom)
        t.translate(x: -rect.midX, y: -rect.midY)
        return (t, zoom)
    }

    private func stepSimulation(dt: CGFloat) {
        guard !boids.isEmpty else { return }
        var p = params(for: mode)
        let flow = intensity(for: mode, kind: .flow)
        let chaos = intensity(for: mode, kind: .chaos)
        let special = intensity(for: mode, kind: .special)

        p = ModeParameters(
            separation: p.separation * (0.85 + chaos * 0.55),
            alignment: p.alignment * (0.7 + flow * 0.6),
            cohesion: p.cohesion * (0.7 + flow * 0.6),
            wander: p.wander * (0.65 + chaos * 0.7),
            centerBias: p.centerBias * (0.7 + flow * 0.6),
            maxSpeed: p.maxSpeed * (0.9 + flow * 0.12 + chaos * 0.08),
            maxForce: p.maxForce * (0.9 + flow * 0.1 + chaos * 0.1),
            neighborRadius: p.neighborRadius,
            separationRadius: p.separationRadius,
            predatorAvoidance: p.predatorAvoidance * special,
            vortexStrength: p.vortexStrength * special
        )

        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let predator = predatorPosition(in: bounds)
        let splitTargets = splitMergeTargets(in: bounds)

        var next = boids

        for i in boids.indices {
            let b = boids[i]
            var separation = CGVector.zero
            var alignment = CGVector.zero
            var cohesion = CGPoint.zero
            var neighbors = 0
            var closeNeighbors = 0

            for j in boids.indices where i != j {
                let o = boids[j]
                let dx = o.position.x - b.position.x
                let dy = o.position.y - b.position.y
                let d = sqrt(dx * dx + dy * dy)
                if d <= 0.0001 { continue }

                if d < p.neighborRadius {
                    neighbors += 1
                    alignment.dx += o.velocity.dx
                    alignment.dy += o.velocity.dy
                    cohesion.x += o.position.x
                    cohesion.y += o.position.y
                }

                if d < p.separationRadius {
                    closeNeighbors += 1
                    separation.dx -= dx / d
                    separation.dy -= dy / d
                }
            }

            var steer = CGVector.zero

            if closeNeighbors > 0 {
                separation.dx /= CGFloat(closeNeighbors)
                separation.dy /= CGFloat(closeNeighbors)
                separation = normalized(separation) * p.maxSpeed - b.velocity
                steer += limit(separation, max: p.maxForce) * p.separation
            }

            if neighbors > 0 {
                alignment.dx /= CGFloat(neighbors)
                alignment.dy /= CGFloat(neighbors)
                alignment = normalized(alignment) * p.maxSpeed - b.velocity
                steer += limit(alignment, max: p.maxForce) * p.alignment

                cohesion.x /= CGFloat(neighbors)
                cohesion.y /= CGFloat(neighbors)

                if mode == .splitMerge {
                    let leftDistance = distance(b.position, splitTargets.0)
                    let rightDistance = distance(b.position, splitTargets.1)
                    cohesion = leftDistance < rightDistance ? splitTargets.0 : splitTargets.1
                }

                var toward = CGVector(dx: cohesion.x - b.position.x, dy: cohesion.y - b.position.y)
                toward = normalized(toward) * p.maxSpeed - b.velocity
                steer += limit(toward, max: p.maxForce) * p.cohesion
            }

            steer += randomUnitVector() * (p.wander * p.maxForce)

            let centerPull = CGVector(dx: center.x - b.position.x, dy: center.y - b.position.y)
            steer += limit(centerPull, max: p.maxForce) * p.centerBias

            if p.predatorAvoidance > 0 {
                let away = CGVector(dx: b.position.x - predator.x, dy: b.position.y - predator.y)
                let d = max(18, magnitude(away))
                let panicScale = (1.0 / d) * p.maxForce * 120
                steer += limit(normalized(away) * panicScale, max: p.maxForce * 1.8) * p.predatorAvoidance
            }

            if p.vortexStrength > 0 {
                let radial = CGVector(dx: b.position.x - center.x, dy: b.position.y - center.y)
                let tangential = normalized(CGVector(dx: -radial.dy, dy: radial.dx))
                let ringTargetRadius = min(bounds.width, bounds.height) * 0.29
                let radialError = ringTargetRadius - magnitude(radial)
                let ringCorrect = normalized(radial) * radialError * 0.7
                let swirl = tangential * (p.maxForce * p.vortexStrength)
                steer += limit(swirl + ringCorrect, max: p.maxForce * 1.3)
            }

            var velocity = b.velocity + (steer * dt)
            velocity = limit(velocity, max: p.maxSpeed)

            var position = CGPoint(
                x: b.position.x + velocity.dx * dt,
                y: b.position.y + velocity.dy * dt
            )
            position = wrap(position, in: bounds)

            let speedNorm = min(1, magnitude(velocity) / p.maxSpeed)
            var hue = b.hue
            hue += 0.0015 + speedNorm * 0.007
            if mode == .predatorPanic {
                hue += 0.002 * special
            }
            if hue > 1 { hue -= 1 }

            next[i] = Boid(position: position, velocity: velocity, hue: hue, size: b.size)
        }

        boids = next
    }

    private func drawBackground(in rect: CGRect) {
        let bg = NSColor(calibratedWhite: 0.03, alpha: 1)
        bg.setFill()
        rect.fill()

        let cameraSway = sin(simulationTime * 0.12) * 0.2 * cameraIntensity
        let glowRect = rect.insetBy(dx: -rect.width * (0.12 + cameraSway * 0.05), dy: -rect.height * 0.15)
        let gradient = NSGradient(
            colors: [
                NSColor(calibratedRed: 0.02, green: 0.09, blue: 0.16, alpha: 0.85),
                NSColor(calibratedRed: 0.01, green: 0.01, blue: 0.02, alpha: 0.0)
            ]
        )
        gradient?.draw(in: glowRect, relativeCenterPosition: NSPoint(x: cameraSway, y: -0.1))
    }

    private func drawPredatorMarker(cameraZoom: CGFloat) {
        let predator = predatorPosition(in: bounds)
        let radius = 9 / max(cameraZoom, 0.75)
        NSColor(calibratedRed: 1.0, green: 0.24, blue: 0.17, alpha: 0.3).setFill()
        let marker = NSBezierPath(ovalIn: CGRect(x: predator.x - radius, y: predator.y - radius, width: radius * 2, height: radius * 2))
        marker.fill()
    }

    private func drawBoids(zoom: CGFloat) {
        let trailAlpha = min(0.2, 0.07 + 0.07 * cameraIntensity)

        for boid in boids {
            let speed = magnitude(boid.velocity)
            let brightness = min(1.0, 0.55 + speed / 300.0)
            let dir = normalized(boid.velocity)
            let angle = atan2(dir.dy, dir.dx)
            let length = boid.size * 2.3
            let width = boid.size

            let drift = CGVector(dx: -dir.dx * 3.5 * cameraIntensity, dy: -dir.dy * 3.5 * cameraIntensity)
            let trailColor = NSColor(calibratedHue: boid.hue, saturation: 0.28, brightness: brightness * 0.8, alpha: trailAlpha)
            trailColor.setFill()
            drawBoidTriangle(at: CGPoint(x: boid.position.x + drift.dx, y: boid.position.y + drift.dy), angle: angle, length: length, width: width)

            let color = NSColor(calibratedHue: boid.hue, saturation: 0.45, brightness: brightness, alpha: 0.86)
            color.setFill()
            drawBoidTriangle(at: boid.position, angle: angle, length: length / max(zoom, 0.9), width: width / max(zoom, 0.9))
        }
    }

    private func drawBoidTriangle(at origin: CGPoint, angle: CGFloat, length: CGFloat, width: CGFloat) {
        let path = NSBezierPath()
        let p1 = rotatedPoint(x: length, y: 0, angle: angle, origin: origin)
        let p2 = rotatedPoint(x: -length * 0.55, y: width, angle: angle, origin: origin)
        let p3 = rotatedPoint(x: -length * 0.55, y: -width, angle: angle, origin: origin)
        path.move(to: p1)
        path.line(to: p2)
        path.line(to: p3)
        path.close()
        path.fill()
    }

    private func drawDebugHUD() {
        let hudRect = CGRect(x: 14, y: bounds.height - 98, width: 430, height: 84)
        NSColor(calibratedWhite: 0.0, alpha: 0.45).setFill()
        NSBezierPath(roundedRect: hudRect, xRadius: 8, yRadius: 8).fill()

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor(calibratedWhite: 0.97, alpha: 0.95),
            .paragraphStyle: paragraph
        ]

        let flow = intensity(for: mode, kind: .flow)
        let chaos = intensity(for: mode, kind: .chaos)
        let special = intensity(for: mode, kind: .special)
        let text = "Mode: \(mode.rawValue)  Count: \(boidCount)  Cam: \(cameraIntensity.formatted(.number.precision(.fractionLength(2))))\nFlow: \(flow.formatted(.number.precision(.fractionLength(2))))  Chaos: \(chaos.formatted(.number.precision(.fractionLength(2))))  Special: \(special.formatted(.number.precision(.fractionLength(2))))\nKeys: M/N mode  +/- count  [/] camera  R reset  D hud"
        (text as NSString).draw(in: hudRect.insetBy(dx: 10, dy: 10), withAttributes: attrs)
    }

    private func rotatedPoint(x: CGFloat, y: CGFloat, angle: CGFloat, origin: CGPoint) -> NSPoint {
        let cs = cos(angle)
        let sn = sin(angle)
        let rx = x * cs - y * sn
        let ry = x * sn + y * cs
        return NSPoint(x: origin.x + rx, y: origin.y + ry)
    }

    private func initializeBoids(in rect: CGRect) {
        lastBounds = rect
        simulationTime = 0
        boids.removeAll(keepingCapacity: true)
        boids.reserveCapacity(boidCount)
        for _ in 0..<boidCount {
            let pos = CGPoint(
                x: CGFloat.random(in: rect.minX...rect.maxX),
                y: CGFloat.random(in: rect.minY...rect.maxY)
            )
            let vel = randomUnitVector() * CGFloat.random(in: 70...180)
            let hue = CGFloat.random(in: 0...1)
            let size = CGFloat.random(in: 1.2...2.8)
            boids.append(Boid(position: pos, velocity: vel, hue: hue, size: size))
        }
    }

    private func clampAllBoidsToBounds(_ rect: CGRect) {
        for i in boids.indices {
            boids[i].position.x = min(max(boids[i].position.x, rect.minX), rect.maxX)
            boids[i].position.y = min(max(boids[i].position.y, rect.minY), rect.maxY)
        }
    }

    private func wrap(_ point: CGPoint, in rect: CGRect) -> CGPoint {
        var x = point.x
        var y = point.y
        if x < rect.minX { x = rect.maxX }
        if x > rect.maxX { x = rect.minX }
        if y < rect.minY { y = rect.maxY }
        if y > rect.maxY { y = rect.minY }
        return CGPoint(x: x, y: y)
    }

    private func defaultsKey(for mode: BehaviorMode, kind: IntensityKind) -> String {
        "intensity.\(mode.rawValue).\(kind.rawValue)"
    }

    private func loadDefaults() {
        modeIntensities = defaultIntensityMap()

        let moduleName = Bundle.main.bundleIdentifier ?? "MurmurationSaver"
        let d = ScreenSaverDefaults(forModuleWithName: moduleName)
        d?.register(defaults: [
            defaultsKeyMode: BehaviorMode.murmuration.rawValue,
            defaultsKeyCount: 250,
            defaultsKeyCameraIntensity: 1.0
        ])

        if let raw = d?.string(forKey: defaultsKeyMode), let parsed = BehaviorMode(rawValue: raw) {
            mode = parsed
        }

        let count = d?.integer(forKey: defaultsKeyCount) ?? 250
        boidCount = min(max(count, 60), 900)
        let cam = CGFloat(d?.double(forKey: defaultsKeyCameraIntensity) ?? 1.0)
        cameraIntensity = min(max(cam, 0), 2.0)

        for m in BehaviorMode.allCases {
            for kind in IntensityKind.allCases {
                let key = defaultsKey(for: m, kind: kind)
                if let value = d?.object(forKey: key) as? NSNumber {
                    setIntensity(CGFloat(value.doubleValue), for: m, kind: kind)
                }
            }
        }
    }

    private func saveDefaults() {
        let moduleName = Bundle.main.bundleIdentifier ?? "MurmurationSaver"
        let d = ScreenSaverDefaults(forModuleWithName: moduleName)
        d?.set(mode.rawValue, forKey: defaultsKeyMode)
        d?.set(boidCount, forKey: defaultsKeyCount)
        d?.set(Double(cameraIntensity), forKey: defaultsKeyCameraIntensity)

        for m in BehaviorMode.allCases {
            for kind in IntensityKind.allCases {
                let key = defaultsKey(for: m, kind: kind)
                d?.set(Double(intensity(for: m, kind: kind)), forKey: key)
            }
        }

        d?.synchronize()
    }

    private func buildConfigureSheet() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 340),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "MurmurationSaver Options"

        let content = NSView(frame: window.contentView?.bounds ?? .zero)
        content.autoresizingMask = [.width, .height]
        window.contentView = content

        let behaviorTitle = NSTextField(labelWithString: "Behavior")
        behaviorTitle.frame = NSRect(x: 24, y: 280, width: 120, height: 24)
        content.addSubview(behaviorTitle)

        let popup = NSPopUpButton(frame: NSRect(x: 132, y: 276, width: 220, height: 28), pullsDown: false)
        BehaviorMode.allCases.forEach { popup.addItem(withTitle: $0.rawValue) }
        popup.target = self
        popup.action = #selector(modeChanged(_:))
        content.addSubview(popup)
        modePopup = popup

        let countTitle = NSTextField(labelWithString: "Boid Count")
        countTitle.frame = NSRect(x: 24, y: 242, width: 100, height: 24)
        content.addSubview(countTitle)

        let slider = NSSlider(value: 250, minValue: 60, maxValue: 900, target: self, action: #selector(sliderChanged(_:)))
        slider.frame = NSRect(x: 132, y: 240, width: 260, height: 24)
        content.addSubview(slider)
        countSlider = slider

        let countValue = NSTextField(labelWithString: "250")
        countValue.frame = NSRect(x: 398, y: 242, width: 70, height: 24)
        content.addSubview(countValue)
        countLabel = countValue

        let cameraTitle = NSTextField(labelWithString: "Camera")
        cameraTitle.frame = NSRect(x: 24, y: 204, width: 100, height: 24)
        content.addSubview(cameraTitle)

        let camSlider = NSSlider(value: 1.0, minValue: 0.0, maxValue: 2.0, target: self, action: #selector(cameraChanged(_:)))
        camSlider.frame = NSRect(x: 132, y: 202, width: 260, height: 24)
        content.addSubview(camSlider)
        cameraSlider = camSlider

        let camValue = NSTextField(labelWithString: "1.00")
        camValue.frame = NSRect(x: 398, y: 204, width: 70, height: 24)
        content.addSubview(camValue)
        cameraLabel = camValue

        let sectionTitle = NSTextField(labelWithString: "Per-Mode Intensity")
        sectionTitle.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        sectionTitle.frame = NSRect(x: 24, y: 166, width: 180, height: 24)
        content.addSubview(sectionTitle)

        let flowTitle = NSTextField(labelWithString: "Flow")
        flowTitle.frame = NSRect(x: 24, y: 138, width: 100, height: 20)
        content.addSubview(flowTitle)

        let flow = NSSlider(value: 1.0, minValue: 0.2, maxValue: 2.2, target: self, action: #selector(flowChanged(_:)))
        flow.frame = NSRect(x: 132, y: 134, width: 260, height: 24)
        content.addSubview(flow)
        flowSlider = flow

        let flowValue = NSTextField(labelWithString: "1.00")
        flowValue.frame = NSRect(x: 398, y: 138, width: 70, height: 20)
        content.addSubview(flowValue)
        flowLabel = flowValue

        let chaosTitle = NSTextField(labelWithString: "Chaos")
        chaosTitle.frame = NSRect(x: 24, y: 106, width: 100, height: 20)
        content.addSubview(chaosTitle)

        let chaos = NSSlider(value: 1.0, minValue: 0.2, maxValue: 2.2, target: self, action: #selector(chaosChanged(_:)))
        chaos.frame = NSRect(x: 132, y: 102, width: 260, height: 24)
        content.addSubview(chaos)
        chaosSlider = chaos

        let chaosValue = NSTextField(labelWithString: "1.00")
        chaosValue.frame = NSRect(x: 398, y: 106, width: 70, height: 20)
        content.addSubview(chaosValue)
        chaosLabel = chaosValue

        let specialTitle = NSTextField(labelWithString: "Special")
        specialTitle.frame = NSRect(x: 24, y: 74, width: 100, height: 20)
        content.addSubview(specialTitle)

        let special = NSSlider(value: 1.0, minValue: 0.2, maxValue: 2.2, target: self, action: #selector(specialChanged(_:)))
        special.frame = NSRect(x: 132, y: 70, width: 260, height: 24)
        content.addSubview(special)
        specialSlider = special

        let specialValue = NSTextField(labelWithString: "1.00")
        specialValue.frame = NSRect(x: 398, y: 74, width: 70, height: 20)
        content.addSubview(specialValue)
        specialLabel = specialValue

        let hint = NSTextField(labelWithString: "Runtime keys: M/N mode, +/- boids, [/] camera, R reset, D HUD")
        hint.frame = NSRect(x: 24, y: 46, width: 450, height: 20)
        hint.textColor = NSColor.secondaryLabelColor
        content.addSubview(hint)

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelConfig))
        cancel.frame = NSRect(x: 310, y: 10, width: 90, height: 30)
        content.addSubview(cancel)

        let ok = NSButton(title: "OK", target: self, action: #selector(applyConfig))
        ok.frame = NSRect(x: 406, y: 10, width: 70, height: 30)
        content.addSubview(ok)

        return window
    }

    private func refreshControls() {
        modePopup?.selectItem(withTitle: mode.rawValue)
        countSlider?.integerValue = boidCount
        countLabel?.stringValue = "\(boidCount)"
        cameraSlider?.doubleValue = Double(cameraIntensity)
        cameraLabel?.stringValue = cameraIntensity.formatted(.number.precision(.fractionLength(2)))
        refreshModeIntensityControls()
    }

    private func refreshModeIntensityControls() {
        let flow = intensity(for: mode, kind: .flow)
        let chaos = intensity(for: mode, kind: .chaos)
        let special = intensity(for: mode, kind: .special)

        flowSlider?.doubleValue = Double(flow)
        flowLabel?.stringValue = flow.formatted(.number.precision(.fractionLength(2)))

        chaosSlider?.doubleValue = Double(chaos)
        chaosLabel?.stringValue = chaos.formatted(.number.precision(.fractionLength(2)))

        specialSlider?.doubleValue = Double(special)
        specialLabel?.stringValue = special.formatted(.number.precision(.fractionLength(2)))
    }

    @objc
    private func modeChanged(_ sender: NSPopUpButton) {
        if let selected = sender.titleOfSelectedItem, let parsed = BehaviorMode(rawValue: selected) {
            mode = parsed
            refreshModeIntensityControls()
        }
    }

    @objc
    private func sliderChanged(_ sender: NSSlider) {
        countLabel?.stringValue = "\(sender.integerValue)"
    }

    @objc
    private func cameraChanged(_ sender: NSSlider) {
        cameraLabel?.stringValue = CGFloat(sender.doubleValue).formatted(.number.precision(.fractionLength(2)))
    }

    @objc
    private func flowChanged(_ sender: NSSlider) {
        let value = CGFloat(sender.doubleValue)
        setIntensity(value, for: mode, kind: .flow)
        flowLabel?.stringValue = value.formatted(.number.precision(.fractionLength(2)))
    }

    @objc
    private func chaosChanged(_ sender: NSSlider) {
        let value = CGFloat(sender.doubleValue)
        setIntensity(value, for: mode, kind: .chaos)
        chaosLabel?.stringValue = value.formatted(.number.precision(.fractionLength(2)))
    }

    @objc
    private func specialChanged(_ sender: NSSlider) {
        let value = CGFloat(sender.doubleValue)
        setIntensity(value, for: mode, kind: .special)
        specialLabel?.stringValue = value.formatted(.number.precision(.fractionLength(2)))
    }

    @objc
    private func applyConfig() {
        if let selected = modePopup?.titleOfSelectedItem, let parsed = BehaviorMode(rawValue: selected) {
            mode = parsed
        }

        boidCount = countSlider?.integerValue ?? boidCount
        boidCount = min(max(boidCount, 60), 900)

        cameraIntensity = CGFloat(cameraSlider?.doubleValue ?? Double(cameraIntensity))
        cameraIntensity = min(max(cameraIntensity, 0), 2.0)

        setIntensity(CGFloat(flowSlider?.doubleValue ?? 1), for: mode, kind: .flow)
        setIntensity(CGFloat(chaosSlider?.doubleValue ?? 1), for: mode, kind: .chaos)
        setIntensity(CGFloat(specialSlider?.doubleValue ?? 1), for: mode, kind: .special)

        saveDefaults()
        initializeBoids(in: bounds)

        guard let sheet = configSheet else { return }
        NSApplication.shared.endSheet(sheet, returnCode: .OK)
        sheet.orderOut(nil)
    }

    @objc
    private func cancelConfig() {
        loadDefaults()
        refreshControls()
        guard let sheet = configSheet else { return }
        NSApplication.shared.endSheet(sheet, returnCode: .cancel)
        sheet.orderOut(nil)
    }
}

private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = a.x - b.x
    let dy = a.y - b.y
    return sqrt(dx * dx + dy * dy)
}

private func magnitude(_ v: CGVector) -> CGFloat {
    sqrt(v.dx * v.dx + v.dy * v.dy)
}

private func normalized(_ v: CGVector) -> CGVector {
    let m = magnitude(v)
    if m < 0.0001 { return .zero }
    return CGVector(dx: v.dx / m, dy: v.dy / m)
}

private func randomUnitVector() -> CGVector {
    let angle = CGFloat.random(in: 0...(2 * .pi))
    return CGVector(dx: cos(angle), dy: sin(angle))
}

private func limit(_ v: CGVector, max maxMagnitude: CGFloat) -> CGVector {
    let m = magnitude(v)
    if m <= maxMagnitude { return v }
    let scale = maxMagnitude / Swift.max(m, 0.0001)
    return CGVector(dx: v.dx * scale, dy: v.dy * scale)
}

private func +(lhs: CGVector, rhs: CGVector) -> CGVector {
    CGVector(dx: lhs.dx + rhs.dx, dy: lhs.dy + rhs.dy)
}

private func -(lhs: CGVector, rhs: CGVector) -> CGVector {
    CGVector(dx: lhs.dx - rhs.dx, dy: lhs.dy - rhs.dy)
}

private func *(lhs: CGVector, rhs: CGFloat) -> CGVector {
    CGVector(dx: lhs.dx * rhs, dy: lhs.dy * rhs)
}

private func +=(lhs: inout CGVector, rhs: CGVector) {
    lhs = lhs + rhs
}
