import SwiftUI

/// Lists nearby sensors of one kind (bike power meter or heart rate).
/// Connects automatically to the one used last time.
struct SensorPicker: View {
    let link: SensorLink
    let title: String
    let searchingText: String
    let listHeader: String
    let icon: String
    let iconColor: Color
    let help: String
    let guideTitle: String
    let guide: [GuideStep]

    @Environment(\.dismiss) private var dismiss

    init(link: SensorLink, title: String, searchingText: String, listHeader: String,
         icon: String, iconColor: Color, help: String,
         guideTitle: String = "", guide: [GuideStep] = []) {
        self.link = link
        self.title = title
        self.searchingText = searchingText
        self.listHeader = listHeader
        self.icon = icon
        self.iconColor = iconColor
        self.help = help
        self.guideTitle = guideTitle
        self.guide = guide
    }

    var body: some View {
        NavigationStack {
            List {
                if let problem = link.problem {
                    Section { Text(problem).foregroundStyle(.red) }
                }
                if link.isBusy, let name = link.deviceName {
                    // Already connected (or reconnecting): offer to disconnect.
                    Section {
                        HStack {
                            Image(systemName: icon).foregroundStyle(iconColor)
                            Text(name)
                            Spacer()
                            Text(link.isConnected ? "Connected" : "Connecting…").foregroundStyle(.secondary)
                        }
                        Button("Disconnect", role: .destructive) {
                            link.disconnect()
                            dismiss()
                        }
                    }
                } else {
                    Section {
                        if link.found.isEmpty {
                            HStack(spacing: 12) {
                                ProgressView()
                                Text(searchingText).foregroundStyle(.secondary)
                            }
                        }
                        ForEach(link.found) { device in
                            Button {
                                link.connect(to: device.id)
                            } label: {
                                HStack {
                                    Image(systemName: icon).foregroundStyle(iconColor)
                                    Text(device.name).foregroundStyle(.primary)
                                    Spacer()
                                    SignalBars(rssi: device.rssi)
                                }
                            }
                        }
                    } header: {
                        Text(listHeader)
                    } footer: {
                        Text(help)
                    }
                    if !guide.isEmpty {
                        Section {
                            WatchGuideSection(steps: guide)
                        } header: {
                            Text(guideTitle)
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(link.isBusy ? "Done" : "Cancel") { dismiss() }
                }
            }
        }
        .onAppear {
            if !link.isBusy { link.startScan(autoConnectLast: true) }
        }
        .onDisappear { link.stopScan() }
        .onChange(of: link.isBusy) { wasBusy, busy in
            if busy && !wasBusy { dismiss() }
        }
    }
}

struct SignalBars: View {
    let rssi: Int

    private var bars: Int {
        switch rssi {
        case (-60)...: return 3
        case (-75)...: return 2
        default: return 1
        }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(1...3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i <= bars ? Color.primary : Color.secondary.opacity(0.3))
                    .frame(width: 4, height: CGFloat(4 + i * 4))
            }
        }
        .accessibilityLabel("Signal \(bars) of 3")
    }
}

/// Names and starts a ride.
struct NewRideSheet: View {
    @Environment(RideEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Ride · " + Date().formatted(.dateTime.month(.abbreviated).day())
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ride name", text: $name)
                        .focused($focused)
                        .submitLabel(.go)
                        .onSubmit(start)
                } header: {
                    Text("Name this ride")
                } footer: {
                    Text("Distance and averages reset to zero. Tap End Ride when you're done to save it to History.")
                }
            }
            .navigationTitle("New Ride")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start", action: start).fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { focused = true }
    }

    private func start() {
        engine.startRide(named: name)
        dismiss()
    }
}

/// Rider weight, used to estimate speed from power.
struct SettingsSheet: View {
    @Environment(RideEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @State private var weight: Double = 185

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Your weight")
                        Spacer()
                        TextField("lb", value: $weight, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                        Text("lb").foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("The bike only measures power, so speed and distance are estimated from your watts the way Zwift does it: a rider of your weight on a road bike on flat ground. Heavier riders go a little slower on the same watts.")
                }
                Section {
                    Text("Rides are saved on this iPhone.").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if (60...400).contains(weight) { engine.riderLb = weight }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { weight = engine.riderLb }
    }
}
