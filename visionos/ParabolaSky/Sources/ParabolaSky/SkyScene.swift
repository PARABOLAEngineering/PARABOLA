import RealityKit
import SwiftUI
import UIKit

extension SIMD3<Double> { var f: SIMD3<Float> { SIMD3<Float>(self) } }

/// Marks an entity as something a person can look at and pinch.
struct SkyTarget: Component { let selection: Selection }

/// Everything around the viewer. Distances are only layers: far enough away that moving your head does not shift them.
@MainActor
final class SkyScene {
    let root = Entity()
    private let equator = Entity()  // turns with sidereal time
    private let dome = Entity()
    private let ground = Entity()
    private let figures = Entity()
    private let zodiac = Entity()
    private let sunlight = DirectionalLight()
    private var bodies: [Int: Entity] = [:]
    private var builtLat: Double?
    private var placedJd: Double?
    private var labels: [Entity] = []
    private var captions: [(label: Entity, body: Entity, drop: Float)] = []
    private var uprightFor: Double?

    private static let far: Float = 500, near: Float = 440

    /// See-through things are drawn back to front in this order; the ground comes last and dims what has set.
    private enum Layer: Int32 { case stars, lines, bodies, ground, compass }
    private static let layers = ModelSortGroup(depthPass: nil)

    private static func put(_ entity: Entity, on layer: Layer) {
        entity.components.set(ModelSortGroupComponent(group: layers, order: layer.rawValue))
        for child in entity.children { put(child, on: layer) }
    }

    func build() async throws {
        root.position.y = 1.4
        root.addChild(equator)
        root.addChild(ground)

        // Star positions and the Milky Way are for the year 2000; this turns them to the date's equator.
        let p = precessionAngles(jd: julianDay(.now))
        let j2000 = Entity()
        j2000.orientation = simd_quatf(degrees: p.z, axis: [0, 0, 1])
            * simd_quatf(degrees: -p.theta, axis: [0, 1, 0]) * simd_quatf(degrees: p.zeta, axis: [0, 0, 1])
        equator.addChild(j2000)

        // Two halves: one 8192-pixel texture is more than some devices take.
        for half in 0..<2 {
            var sky = UnlitMaterial(texture: try await TextureResource(named: "milkyway-\(half)", in: .module))
            sky.faceCulling = .none
            let from = Double(half) / 2
            dome.addChild(ModelEntity(mesh: try Self.sphere(radius: Self.far, inside: true, across: from...(from + 0.5)), materials: [sky]))
        }
        j2000.addChild(dome)
        let stars = try Self.starField()
        Self.put(stars, on: .stars)
        j2000.addChild(stars)
        equator.addChild(figures)
        equator.addChild(zodiac)

        // A black room: the Moon is lit by the Sun alone, so its phase is real.
        let dark = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 32)).image {
            UIColor.black.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 64, height: 32))
        }
        root.components.set(ImageBasedLightComponent(source: .single(try await EnvironmentResource(equirectangular: dark.cgImage!))))
        sunlight.light.intensity = 22000
        equator.addChild(sunlight)

        // Catches a pinch on empty sky. Six walls, because a ray starting inside one shape never meets it.
        let d = Self.far - 20
        let walls: [(SIMD3<Float>, SIMD3<Float>)] = [
            ([2 * d, 2 * d, 2], [0, 0, d]), ([2 * d, 2 * d, 2], [0, 0, -d]),
            ([2, 2 * d, 2 * d], [d, 0, 0]), ([2, 2 * d, 2 * d], [-d, 0, 0]),
            ([2 * d, 2, 2 * d], [0, d, 0]), ([2 * d, 2, 2 * d], [0, -d, 0]),
        ]
        let catcher = Entity()
        catcher.components.set(CollisionComponent(shapes: walls.map { .generateBox(size: $0).offsetBy(translation: $1) }))
        catcher.components.set(InputTargetComponent())
        root.addChild(catcher)
    }

    // MARK: Updates

    var inRoom = false
    private var card: Entity?

    func hold(_ entity: Entity) {
        card = entity
        entity.components.set(BillboardComponent())
        root.addChild(entity)
    }

    func direction(of point: SIMD3<Float>) -> Vec {
        SIMD3<Double>(simd_normalize(root.convert(position: point, from: nil)))
    }

    /// The card floats within reach, just below whatever it describes, and follows it across the sky.
    private func placeCard(_ model: SkyModel) {
        guard let card else { return }
        var at: SIMD3<Float>?
        switch model.selection {
        case .body(let id): at = bodies[id]?.position(relativeTo: root)
        case .constellation(let code): at = figures.findEntity(named: code)?.position(relativeTo: root)
        case nil: break
        }
        card.isEnabled = at != nil
        if let at { card.position = simd_normalize(simd_normalize(at) - [0, 0.13, 0]) * 1.5 }
    }

    func update(_ model: SkyModel) {
        guard let frame = model.frame else { return }
        let turn = SkyTurn(lst: model.lst, lat: model.lat)
        equator.orientation = simd_quatf(simd_float3x3(turn.x.f, turn.y.f, turn.z.f))
        dome.isEnabled = !inRoom
        ground.isEnabled = !inRoom
        figures.isEnabled = model.showConstellations
        zodiac.isEnabled = model.showZodiac

        if placedJd != frame.jdUt || builtLat != frame.lat {
            if zodiac.children.isEmpty { buildFixedLines(frame) }
            if builtLat != frame.lat { buildGround(frame) }
            place(frame)
            (placedJd, builtLat) = (frame.jdUt, frame.lat)
            uprightFor = nil
        }
        if uprightFor != model.lst {
            uprightFor = model.lst
            var taken: [SIMD3<Float>] = []
            for c in captions {
                let at = c.body.position(relativeTo: root)
                let down = simd_normalize(simd_normalize(at) * simd_normalize(at).y - [0, 1.0001, 0])
                var spot = at + down * c.drop
                // Bodies in conjunction: each next name goes one line lower.
                while taken.contains(where: { abs(simd_dot($0 - spot, down)) < Self.near * 0.02 && simd_distance($0, spot) < Self.near * 0.07 }) {
                    spot += down * Self.near * 0.022
                }
                taken.append(spot)
                c.label.setPosition(spot, relativeTo: root)
            }
            for label in labels {
                let at = label.position(relativeTo: root)
                label.look(at: 2 * at, from: at, relativeTo: root)  // -z away, so the text faces the viewer
            }
        }
        placeCard(model)
    }

    private func place(_ frame: SkyFrame) {
        let turn = SkyTurn(lst: frame.lstDeg, lat: frame.lat)
        for body in frame.bodies where body.name != "Earth" {
            let at = turn.toSky(horizon(az: body.azimuthDeg, alt: body.altitudeDeg))
            let entity = bodies[body.id] ?? makeBody(body)
            entity.look(at: at.f * Self.far, from: at.f * Self.near, upVector: [0, 0, 1], relativeTo: equator)
            if body.name == "Sun" { sunlight.look(at: .zero, from: at.f, relativeTo: equator) }
            entity.components[AccessibilityComponent.self]?.value = "\(body.whereAbouts)"
        }
    }

    private func makeBody(_ body: SkyFrame.Body) -> Entity {
        let entity = Entity()
        let style = BodyStyle.of(body.name)
        entity.name = body.name
        // Sun and Moon are drawn about four times their true size, so they read as they feel.
        let radius = Self.near * tan(style.degrees / 2 * .pi / 180)
        if body.name == "Moon", let texture = try? TextureResource.load(named: "moon", in: .module),
           let mesh = try? Self.sphere(radius: radius, inside: false) {
            var rock = PhysicallyBasedMaterial()
            rock.baseColor = .init(texture: .init(texture))
            rock.roughness = 1.0
            rock.specular = 0.0
            // Earthshine: the night side is dim, never black.
            rock.emissiveColor = .init(color: .white, texture: .init(texture))
            rock.emissiveIntensity = 0.012
            let moon = ModelEntity(mesh: mesh, materials: [rock])
            // Texture centre, the side that always faces us, towards the viewer; lunar north up.
            moon.orientation = simd_quatf(degrees: -90, axis: [1, 0, 0]) * simd_quatf(degrees: -90, axis: [0, 0, 1])
            moon.components.set(ImageBasedLightReceiverComponent(imageBasedLight: root))
            entity.addChild(moon)
        } else {
            entity.addChild(Self.glow(width: radius * 9, color: style.color, core: 1 / 4.5))
        }
        let label = label(body.localizedName, degrees: 1.1, color: style.color)
        captions.append((label, entity, radius + Self.near * 0.022))
        entity.addChild(label)

        // At least three degrees wide: a comfortable target for eyes.
        let target = max(radius * 1.3, Self.near * 0.027)
        entity.components.set(CollisionComponent(shapes: [.generateSphere(radius: target)]))
        entity.components.set(InputTargetComponent())
        entity.components.set(HoverEffectComponent(.highlight(.init(color: style.color, strength: 1.5))))
        entity.components.set(SkyTarget(selection: .body(body.id)))
        var spoken = AccessibilityComponent()
        spoken.isAccessibilityElement = true
        spoken.label = "\(body.localizedName)"
        spoken.traits = .button
        spoken.systemActions = .activate
        entity.components.set(spoken)
        Self.put(entity, on: .bodies)
        equator.addChild(entity)
        bodies[body.id] = entity
        return entity
    }

    private func buildFixedLines(_ frame: SkyFrame) {
        let stars = Dictionary(frame.stars.map { ($0.id, equatorial(ra: $0.raDeg, dec: $0.decDeg)) }) { a, _ in a }
        for (code, lines) in Dictionary(grouping: frame.constellations, by: \.constellation) {
            let pairs = lines.compactMap { l in stars[l.aId].flatMap { a in stars[l.bId].map { (a, $0) } } }
            guard !pairs.isEmpty, let mesh = try? Self.ribbons(pairs, degrees: 0.09) else { continue }
            let name = constellationName(code)
            let figure = ModelEntity(mesh: mesh, materials: [Self.line(.init(red: 0.55, green: 0.72, blue: 1, alpha: 1), 0.28)])
            // Looking at a figure lights it up. visionOS draws that; the app is never told where anyone looks.
            figure.components.set(CollisionComponent(shapes: pairs.map(Self.bar)))
            figure.components.set(InputTargetComponent())
            figure.components.set(HoverEffectComponent(.highlight(.init(color: .white, strength: 2))))
            figure.components.set(SkyTarget(selection: .constellation(code)))
            var spoken = AccessibilityComponent()
            spoken.isAccessibilityElement = true
            spoken.label = "\(name)"
            spoken.value = LocalizedStringResource("Constellation", bundle: .atURL(Bundle.module.bundleURL))
            spoken.systemActions = .activate
            figure.components.set(spoken)
            figures.addChild(figure)

            let middle = pairs.reduce(Vec.zero) { $0 + $1.0 + $1.1 }
            let label = label(name, degrees: 1.2, color: .init(red: 0.6, green: 0.74, blue: 1, alpha: 0.6))
            label.position = simd_normalize(middle.f) * (Self.near + 10)
            label.name = code
            figures.addChild(label)
        }

        // The ecliptic, one point every five degrees, with a tick where each sign begins.
        let ring = frame.eclipticPoints.map { equatorial(ra: $0.raDeg, dec: $0.decDeg) }
        guard ring.count == 72 else { return }
        let gold = UIColor(red: 1, green: 0.8, blue: 0.42, alpha: 1)
        let north = simd_normalize(simd_cross(ring[0].f, ring[18].f))
        let ticks = stride(from: 0, to: 72, by: 6).map { i in
            (simd_normalize(SIMD3<Double>(ring[i].f - north * 0.03)), simd_normalize(SIMD3<Double>(ring[i].f + north * 0.03)))
        }
        let path = ring.indices.map { (ring[$0], ring[($0 + 1) % 72]) }
        if let mesh = try? Self.ribbons(path + ticks, degrees: 0.07) {
            zodiac.addChild(ModelEntity(mesh: mesh, materials: [Self.line(gold, 0.5)]))
        }
        for (i, glyph) in "♈♉♊♋♌♍♎♏♐♑♒♓".enumerated() {
            // U+FE0E asks for the drawn glyph, not the emoji tile.
            let sign = label("\(glyph)\u{FE0E}", degrees: 2.4, color: gold)
            sign.position = simd_normalize(ring[i * 6 + 3].f + north * 0.05) * Self.near
            zodiac.addChild(sign)
        }
        Self.put(figures, on: .lines)
        Self.put(zodiac, on: .lines)
    }

    /// The engine's own skyline for this place, over ground you can just see the lower planets through.
    private func buildGround(_ frame: SkyFrame) {
        labels.removeAll { $0.parent === ground }
        ground.children.removeAll()
        let skyline = frame.horizonScenery?.silhouetteAltDeg ?? Array(repeating: 0, count: 72)
        let r = Double(Self.near) - 20
        var points: [SIMD3<Float>] = [], indices: [UInt32] = []
        let n = skyline.count
        for i in 0...n {
            let az = 360 * Double(i) / Double(n)
            points.append((horizon(az: az, alt: max(skyline[i % n], 0)) * r).f)
            points.append((horizon(az: az, alt: -30) * r).f)
            points.append((horizon(az: az, alt: -89.9) * r).f)
            guard i < n else { break }
            let a = UInt32(i * 3), b = a + 3
            indices += [a, a + 1, b, b, a + 1, b + 1, a + 1, a + 2, b + 1, b + 1, a + 2, b + 2]
        }
        if let mesh = try? Self.mesh(points, indices) {
            ground.addChild(ModelEntity(mesh: mesh, materials: [Self.line(.init(red: 0.012, green: 0.02, blue: 0.035, alpha: 1), 0.82)]))
        }
        let ridge = (0..<n).map { i in horizon(az: 360 * Double(i) / Double(n), alt: max(skyline[i], 0)) }
        if let mesh = try? Self.ribbons((0..<n).map { (ridge[$0], ridge[($0 + 1) % n]) }, degrees: 0.12) {
            ground.addChild(ModelEntity(mesh: mesh, materials: [Self.line(.init(red: 0.45, green: 0.62, blue: 0.85, alpha: 1), 0.35)]))
        }
        Self.put(ground, on: .ground)
        for (az, name) in [(0.0, String(localized: "N", bundle: .module)), (90, String(localized: "E", bundle: .module)), (180, String(localized: "S", bundle: .module)), (270, String(localized: "W", bundle: .module))] {
            let label = label(name, degrees: 2, color: .init(white: 1, alpha: 0.7))
            label.position = (horizon(az: az, alt: max(skyline[Int(az) * n / 360], 0) + 1.6) * (r - 10)).f
            Self.put(label, on: .compass)
            ground.addChild(label)
        }
    }

    // MARK: Parts

    private static func line(_ color: UIColor, _ opacity: Float) -> UnlitMaterial {
        var m = UnlitMaterial(color: color)
        m.blending = .transparent(opacity: .init(floatLiteral: opacity))
        m.faceCulling = .none
        m.writesDepth = false  // or a see-through corner hides whatever is drawn after it
        return m
    }

    private static func mesh(_ points: [SIMD3<Float>], _ indices: [UInt32], uv: [SIMD2<Float>]? = nil,
                             normals: [SIMD3<Float>]? = nil) throws -> MeshResource {
        var d = MeshDescriptor()
        d.positions = .init(points)
        if let uv { d.textureCoordinates = .init(uv) }
        if let normals { d.normals = .init(normals) }
        d.primitives = .triangles(indices)
        return try .generate(from: [d])
    }

    /// A sphere mapped in right ascension and declination (or lunar longitude and latitude), pole on z.
    /// `across` is the part of the map's width to cover, stretched over the whole texture.
    private static func sphere(radius: Float, inside: Bool, across: ClosedRange<Double> = 0...1) throws -> MeshResource {
        let cols = 128, rows = 64
        var points: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], indices: [UInt32] = []
        for r in 0...rows {
            for c in 0...cols {
                let u = across.lowerBound + (across.upperBound - across.lowerBound) * Double(c) / Double(cols)
                let v = Double(r) / Double(rows)
                // A sky map has RA 0h in the middle, growing to the left; a globe's longitude grows to the right.
                points.append(equatorial(ra: (inside ? 180 - 360 * u : 360 * u - 180), dec: 180 * v - 90).f)
                uv.append([Float(c) / Float(cols), Float(v)])
                guard r < rows, c < cols else { continue }
                let a = UInt32(r * (cols + 1) + c), b = a + UInt32(cols) + 1
                indices += [a, a + 1, b, b, a + 1, b + 1]
            }
        }
        return try mesh(points.map { $0 * radius }, indices, uv: uv, normals: points)
    }

    private static func ribbons(_ pairs: [(Vec, Vec)], degrees: Double) throws -> MeshResource {
        var points: [SIMD3<Float>] = [], indices: [UInt32] = []
        for (a, b) in pairs {
            let side = simd_normalize(simd_cross(a.f, b.f)) * Float(degrees * .pi / 360)
            let i = UInt32(points.count)
            points += [a.f - side, a.f + side, b.f - side, b.f + side].map { $0 * (near + 15) }
            indices += [i, i + 1, i + 2, i + 2, i + 1, i + 3]
        }
        return try mesh(points, indices)
    }

    /// A bar two degrees thick along one line, for eyes to land on.
    private static func bar(_ a: Vec, _ b: Vec) -> ShapeResource {
        let r = near + 15, along = (b.f - a.f) * r
        let box = ShapeResource.generateBox(size: [near * 0.035, near * 0.035, simd_length(along)])
        return box.offsetBy(rotation: simd_quatf(from: [0, 0, 1], to: simd_normalize(along)), translation: (a.f + b.f) / 2 * r)
    }

    private func label(_ text: String, degrees: Float, color: UIColor) -> Entity {
        let size = Self.near * tan(degrees * .pi / 180)
        // Text is laid out at 10 cm and scaled up: a 10-metre font would be one enormous mesh.
        let mesh = MeshResource.generateText(text, extrusionDepth: 0.0005, font: .systemFont(ofSize: 0.1, weight: .medium))
        let model = ModelEntity(mesh: mesh, materials: [Self.line(color.withAlphaComponent(1), Float(color.cgColor.alpha) * 0.9)])
        model.scale = .init(repeating: size / 0.1)
        model.position = -mesh.bounds.center * model.scale
        let holder = Entity()
        holder.addChild(model)
        labels.append(holder)
        return holder
    }

    /// Light as the eye sees it: a white-hot centre, then the colour, then a long faint halo.
    private static func glowMaterial(_ color: UIColor, _ opacity: Float, core: CGFloat) -> UnlitMaterial {
        let size = CGSize(width: 256, height: 256), centre = CGPoint(x: 128, y: 128)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        func picture(_ stops: [(at: CGFloat, color: UIColor)]) -> CGImage {
            UIGraphicsImageRenderer(size: size, format: format).image { c in
                let g = CGGradient(colorsSpace: nil, colors: stops.map(\.color.cgColor) as CFArray, locations: stops.map(\.at))!
                c.cgContext.drawRadialGradient(g, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: 128,
                                               options: .drawsAfterEndLocation)
            }.cgImage!
        }
        func grey(_ v: CGFloat) -> UIColor { .init(red: v, green: v, blue: v, alpha: 1) }
        // Colour and coverage are separate pictures: the opacity input reads brightness, not alpha.
        let tint = picture([(0, .white), (core * 0.55, .white), (core * 1.1, color), (1, color)])
        let cover = picture([(0, grey(1)), (core * 0.7, grey(1)), (core * 1.15, grey(0.42)), (core * 1.9, grey(0.16)),
                             (core + (1 - core) * 0.6, grey(0.035)), (1, grey(0))])
        var m = UnlitMaterial(color: color)
        if let t = try? TextureResource(image: tint, options: .init(semantic: .color)),
           let o = try? TextureResource(image: cover, options: .init(semantic: .raw)) {
            m.color = .init(tint: .white, texture: .init(t))
            m.blending = .transparent(opacity: .init(scale: opacity, texture: .init(o)))
        }
        m.faceCulling = .none
        m.writesDepth = false
        return m
    }

    private static func glow(width: Float, color: UIColor, core: CGFloat) -> Entity {
        ModelEntity(mesh: .generatePlane(width: width, height: width), materials: [glowMaterial(color, 1, core: core)])
    }

    /// Every star the naked eye can see, from the Yale Bright Star Catalogue: right ascension, declination, magnitude, colour.
    private static func starField() throws -> Entity {
        guard let url = Bundle.module.url(forResource: "stars", withExtension: "dat") else { throw CocoaError(.fileNoSuchFile) }
        let raw = try Data(contentsOf: url)
        let values = raw.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        // UnlitMaterial has no per-vertex colour, so stars share one mesh per colour and brightness step.
        struct Step: Hashable { let color, light: Int }
        var groups: [Step: (points: [SIMD3<Float>], uv: [SIMD2<Float>], indices: [UInt32])] = [:]
        let colors: [(Float, UIColor)] = [
            (0.0, .init(red: 0.67, green: 0.77, blue: 1, alpha: 1)), (0.35, .init(red: 0.85, green: 0.9, blue: 1, alpha: 1)),
            (0.75, .init(red: 1, green: 0.96, blue: 0.9, alpha: 1)), (1.25, .init(red: 1, green: 0.85, blue: 0.68, alpha: 1)),
            (.infinity, .init(red: 1, green: 0.72, blue: 0.5, alpha: 1)),
        ]
        for i in stride(from: 0, to: values.count, by: 4) {
            let (mag, bv) = (values[i + 2], values[i + 3])
            let at = equatorial(ra: Double(values[i]), dec: Double(values[i + 1])).f
            let step = Step(color: colors.firstIndex { bv < $0.0 } ?? 4, light: min(max(Int(mag), 0), 6))
            let degrees = max(0.16, 0.75 - 0.11 * mag)
            let half = (far - 10) * tan(degrees / 2 * .pi / 180)
            let right = simd_normalize(simd_cross([0, 0, 1], at)) * half
            let up = simd_normalize(simd_cross(at, right)) * half
            let centre = at * (far - 10)
            var g = groups[step] ?? ([], [], [])
            let n = UInt32(g.points.count)
            g.points += [centre - right - up, centre + right - up, centre - right + up, centre + right + up]
            g.uv += [[0, 0], [1, 0], [0, 1], [1, 1]]
            g.indices += [n, n + 1, n + 2, n + 2, n + 1, n + 3]
            groups[step] = g
        }
        let field = Entity()
        for (step, g) in groups {
            let light = [1, 1, 0.95, 0.85, 0.65, 0.45, 0.3][step.light]
            field.addChild(ModelEntity(mesh: try mesh(g.points, g.indices, uv: g.uv),
                                       materials: [glowMaterial(colors[step.color].1, Float(light), core: 0.3)]))
        }
        return field
    }
}

private extension simd_quatf {
    init(degrees: Double, axis: SIMD3<Float>) { self.init(angle: Float(degrees * .pi / 180), axis: axis) }
}

struct BodyStyle {
    let degrees: Float
    let color: UIColor

    static func of(_ name: String) -> BodyStyle {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor { .init(red: r, green: g, blue: b, alpha: 1) }
        return switch name {
        case "Sun": .init(degrees: 2.2, color: c(1, 0.89, 0.6))
        case "Moon": .init(degrees: 2.2, color: c(0.9, 0.92, 0.96))
        case "Mercury": .init(degrees: 0.45, color: c(0.85, 0.82, 0.76))
        case "Venus": .init(degrees: 0.75, color: c(1, 0.97, 0.85))
        case "Mars": .init(degrees: 0.6, color: c(1, 0.55, 0.36))
        case "Jupiter": .init(degrees: 0.7, color: c(1, 0.88, 0.72))
        case "Saturn": .init(degrees: 0.6, color: c(0.96, 0.85, 0.6))
        case "Uranus": .init(degrees: 0.4, color: c(0.62, 0.92, 0.95))
        case "Neptune": .init(degrees: 0.4, color: c(0.48, 0.62, 1))
        default: .init(degrees: 0.35, color: c(0.8, 0.76, 0.86))
        }
    }
}
