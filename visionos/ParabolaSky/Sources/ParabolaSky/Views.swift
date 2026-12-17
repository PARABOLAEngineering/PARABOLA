import SwiftUI

struct ControlsView: View {
    @Bindable var model: SkyModel
    @Binding var style: ImmersionStyle
    @State private var city = ""
    @State private var cityMissing = false
    @State private var inSky = false
    @Environment(\.openImmersiveSpace) private var openSky
    @Environment(\.dismissImmersiveSpace) private var closeSky

    var body: some View {
        HStack(alignment: .top, spacing: 32) {
            VStack(alignment: .leading, spacing: 24) {
                moment
                time
                Divider()
                Toggle(isOn: $model.showConstellations) { Text("Constellations", bundle: .module) }
                Toggle(isOn: $model.showZodiac) { Text("Zodiac", bundle: .module) }
                Toggle(isOn: inRoom) { Text("In my room", bundle: .module) }
                enter
                Text("Pinch the sky and pull to turn the day. Turn your wrist while pinching to move through days. Look at a planet or constellation and pinch to learn about it.", bundle: .module)
                    .font(.callout).foregroundStyle(.secondary)
            }
            .frame(width: 400)
            planets.frame(width: 340)
        }
        .padding(36)
        .task { model.refresh() }
        .onOpenURL { if model.open($0) { Task { await setSky(true) } } }
    }

    private var moment: some View {
        VStack(alignment: .leading, spacing: 6) {
            DatePicker(selection: Binding { date(julianDay: model.jd) } set: { model.step(days: julianDay($0) - model.jd) }) {
                Text("Moment", bundle: .module)
            }
            .labelsHidden()
            HStack {
                TextField(text: $city, prompt: Text(model.place)) { Text("City", bundle: .module) }
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        Task {
                            cityMissing = !(await model.findPlace(city))
                            if !cityMissing { city = "" }
                        }
                    }
            }
            if cityMissing { Text("No city by that name.", bundle: .module).foregroundStyle(.orange) }
            if let failure = model.failure { Text(failure).foregroundStyle(.orange) }
        }
    }

    private var time: some View {
        HStack(spacing: 10) {
            step("gobackward", "One day back", -1)
            step("chevron.left", "One hour back", -1 / 24)
            Button { model.playing.toggle() } label: {
                Image(systemName: model.playing ? "pause.fill" : "play.fill")
            }
            .accessibilityLabel(Text(model.playing ? "Stop the sky" : "Let the sky turn", bundle: .module))
            step("chevron.right", "One hour forward", 1 / 24)
            step("goforward", "One day forward", 1)
            Spacer()
            Button { model.goHome() } label: { Text("Return", bundle: .module) }
                .accessibilityHint(Text("Goes back to the chart's moment, or to now", bundle: .module))
        }
        .buttonBorderShape(.circle)
    }

    private func step(_ icon: String, _ label: LocalizedStringKey, _ days: Double) -> some View {
        Button { model.step(days: days) } label: { Image(systemName: icon) }
            .buttonRepeatBehavior(.enabled)
            .accessibilityLabel(Text(label, bundle: .module))
    }

    private var enter: some View {
        Button { Task { await setSky(!inSky) } } label: {
            Text(inSky ? "Leave the sky" : "Step into the sky", bundle: .module)
                .font(.title3).frame(maxWidth: .infinity)
        }
        .controlSize(.extraLarge)
        .tint(inSky ? nil : .accentColor)
        .keyboardShortcut(.defaultAction)
    }

    private var inRoom: Binding<Bool> {
        Binding { style is MixedImmersionStyle } set: {
            style = $0 ? .mixed : .progressive(0.25...1, initialAmount: 1)
        }
    }

    private func setSky(_ open: Bool) async {
        guard open != inSky else { return }
        if open {
            if case .opened = await openSky(id: "sky") { inSky = true }
        } else {
            await closeSky()
            inSky = false
        }
    }

    /// The same planets as the sky, as a plain list: the whole app works from here with VoiceOver or a keyboard.
    private var planets: some View {
        List(model.frame?.bodies.filter { $0.name != "Earth" } ?? []) { body in
            Button { model.selection = model.selection == .body(body.id) ? nil : .body(body.id) } label: {
                VStack(alignment: .leading) {
                    Text(body.localizedName).font(.headline)
                    Text(verbatim: "\(body.zodiacPlace) · \(body.whereAbouts)").font(.callout).foregroundStyle(.secondary)
                }
            }
            .accessibilityAddTraits(model.selection == .body(body.id) ? .isSelected : [])
        }
        .listStyle(.plain)
    }
}

struct SelectionCard: View {
    let model: SkyModel

    var body: some View {
        Group {
            switch model.selection {
            case .body(let id):
                if let body = model.frame?.bodies.first(where: { $0.id == id }) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(body.localizedName).font(.largeTitle)
                        Text(body.zodiacPlace).font(.title2)
                        Text(body.whereAbouts)
                        Text("\(body.distAu.formatted(.number.precision(.significantDigits(3)))) times as far as the Sun's average distance", bundle: .module)
                            .foregroundStyle(.secondary)
                    }
                }
            case .constellation(let code):
                Text(constellationName(code)).font(.largeTitle)
            case nil:
                EmptyView()
            }
        }
        .padding(28)
        .frame(maxWidth: 420)
        .glassBackgroundEffect()
    }
}
