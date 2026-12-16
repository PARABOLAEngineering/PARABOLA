import RealityKit
import SwiftUI

@main
struct ParabolaSkyApp: App {
    @State private var model = SkyModel()
    @State private var roomStyle: ImmersionStyle = .progressive(0.25...1, initialAmount: 1)

    var body: some SwiftUI.Scene {
        WindowGroup(id: "controls") {
            ControlsView(model: model, style: $roomStyle)
        }
        .windowResizability(.contentSize)

        ImmersiveSpace(id: "sky") {
            SkyView(model: model, inRoom: roomStyle is MixedImmersionStyle)
        }
        // Progressive puts how much of the room you still see on the Digital Crown.
        .immersionStyle(selection: $roomStyle, in: .mixed, .progressive(0.25...1, initialAmount: 1))
    }
}

struct SkyView: View {
    let model: SkyModel
    let inRoom: Bool
    @State private var scene = SkyScene()
    @State private var grabbed: Double?
    @State private var grabbedAt: Double?
    @State private var twistedFrom: Double?
    @State private var lastTurn: (lst: Double, time: Date, speed: Double)?
    @State private var subscriptions: [EventSubscription] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RealityView { content, attachments in
            do { try await scene.build() } catch { model.fail() }
            content.add(scene.root)
            if let card = attachments.entity(for: "card") { scene.hold(card) }
            subscriptions = [
                content.subscribe(to: SceneEvents.Update.self) { event in
                    model.tick(event.deltaTime)
                    scene.update(model)
                },
                // VoiceOver's double tap.
                content.subscribe(to: AccessibilityEvents.Activate.self) { event in
                    model.selection = event.entity.components[SkyTarget.self]?.selection
                },
            ]
        } attachments: {
            Attachment(id: "card") { SelectionCard(model: model) }
        }
        .gesture(tap)
        .gesture(drag.simultaneously(with: twist))
        .onChange(of: reduceMotion, initial: true) { model.reduceMotion = reduceMotion }
        .onChange(of: inRoom, initial: true) { scene.inRoom = inRoom }
    }

    /// Look and pinch: a planet or a constellation. On empty sky, puts the card away.
    private var tap: some Gesture {
        SpatialTapGesture().targetedToAnyEntity().onEnded { value in
            let hit = value.entity.components[SkyTarget.self]?.selection
            model.selection = hit == model.selection ? nil : hit
        }
    }

    /// Pinch the sky and pull. The place you took hold of stays under your hand, so the day turns with it.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 12).targetedToAnyEntity()
            .onChanged { value in
                guard twistedFrom == nil else { return }
                let hand = scene.direction(of: value.convert(value.location3D, from: .local, to: .scene))
                if grabbed == nil {
                    model.grab()
                    grabbed = rightAscension(SkyTurn(lst: model.lst, lat: model.lat).toSky(hand))
                    grabbedAt = model.jd
                    lastTurn = (model.lst, .now, 0)
                }
                model.turn(bringing: grabbed!, to: hand)
                if let last = lastTurn, case let dt = Date.now.timeIntervalSince(last.time), dt > 0.02 {
                    let speed = wrap180(model.lst - last.lst) / dt
                    lastTurn = (model.lst, .now, last.speed * 0.6 + speed * 0.4)
                }
            }
            .onEnded { _ in
                if twistedFrom == nil, let lastTurn, Date.now.timeIntervalSince(lastTurn.time) < 0.1 {
                    model.letGo(speed: lastTurn.speed)
                }
                (grabbed, grabbedAt, lastTurn) = (nil, nil, nil)
            }
    }

    /// Turn a pinched hand, or both hands like a wheel: days pass, the stars stand still and the planets travel.
    private var twist: some Gesture {
        RotateGesture3D(constrainedToAxis: .z, minimumAngleDelta: .degrees(12)).targetedToAnyEntity()
            .onChanged { value in
                if twistedFrom == nil {
                    // The drag that came with the pinch was not meant: start from where it began.
                    twistedFrom = grabbedAt ?? model.jd
                    model.grab()
                }
                let turn = value.rotation
                // Clockwise, as the viewer sees it, is forward.
                model.travel(from: twistedFrom!, turned: -turn.angle.degrees * (turn.axis.z < 0 ? -1 : 1))
            }
            .onEnded { _ in twistedFrom = nil }
    }
}
