import SwiftUI
import UIKit

/// Which sensor the Connect sheet is for.
enum SensorTarget: String, Identifiable {
    case bike, heart
    var id: String { rawValue }
}

/// The ride screen: five big numbers plus ride and connection controls.
struct ContentView: View {
    @Environment(RideEngine.self) private var engine
    @Environment(\.scenePhase) private var scenePhase

    @State private var picker: SensorTarget?
    @State private var showNewRide = false
    @State private var showEndRide = false
    @State private var showHistory = false
    @State private var showSettings = false
    @State private var highlightedRide: UUID?

    var body: some View {
        VStack(spacing: 12) {
            header
            if let problem = engine.bike.problem {
                Banner(text: problem)
            }
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    StatTile(label: "Power",
                             value: engine.power.map(Fmt.whole) ?? "--",
                             unit: "watts", color: .yellow)
                    StatTile(label: "Avg Power · 60s",
                             value: engine.avg60.map(Fmt.whole) ?? "--",
                             unit: "watts")
                }
                HStack(spacing: 12) {
                    StatTile(label: "Distance",
                             value: String(format: "%.2f", engine.distanceM / Physics.metersPerMile),
                             unit: "miles")
                    StatTile(label: "Speed",
                             value: String(format: "%.1f", engine.speedMps * Physics.mpsToMph),
                             unit: "mph")
                }
                StatTile(label: "Heart Rate",
                         value: engine.heartRate.map(Fmt.whole) ?? "--",
                         unit: heartUnit, color: .red)
                    .contentShape(Rectangle())
                    .onTapGesture { picker = .heart }
            }
        }
        .padding(12)
        .background(Color.black.ignoresSafeArea())
        .sheet(item: $picker) { target in
            switch target {
            case .bike:
                SensorPicker(link: engine.bike,
                             title: "Connect Bike",
                             searchingText: "Pedal to wake the power meter…",
                             listHeader: "Power meters nearby",
                             icon: "bolt.circle.fill",
                             iconColor: .yellow,
                             help: "If two Stages meters show up, pick the one whose number matches the label inside the left crank arm. The right one only sends half your power.")
            case .heart:
                SensorPicker(link: engine.heart,
                             title: "Connect Heart Rate",
                             searchingText: "Looking for your watch or heart-rate strap…",
                             listHeader: "Heart-rate devices nearby",
                             icon: "heart.circle.fill",
                             iconColor: .red,
                             help: "Garmin Forerunner 165: hold UP, select Health & Wellness → Wrist Heart Rate → Broadcast Heart Rate, then press START. Or set it to broadcast during an activity: press START, pick an activity, press UP, open the activity settings and turn on Broadcast Heart Rate. Other Garmin watches have Broadcast Heart Rate under a similar menu. Chest straps and arm bands just need to be worn.")
            }
        }
        .sheet(isPresented: $showNewRide) {
            NewRideSheet().environment(engine)
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet().environment(engine)
        }
        .fullScreenCover(isPresented: $showHistory) {
            HistoryView(highlighted: highlightedRide).environment(engine)
        }
        .confirmationDialog("End this ride?", isPresented: $showEndRide, titleVisibility: .visible) {
            Button("Save Ride") {
                if let saved = engine.endRide(save: true) {
                    highlightedRide = saved.id
                    // Let the dialog finish closing before showing History.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showHistory = true }
                }
            }
            Button("Discard Ride", role: .destructive) { _ = engine.endRide(save: false) }
            Button("Keep Riding", role: .cancel) {}
        } message: {
            if let r = engine.ride {
                Text("\(r.name): \(Fmt.time(r.elapsed)), \(String(format: "%.2f", engine.distanceM / Physics.metersPerMile)) mi, \(Fmt.whole(r.avgW)) W average.")
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { engine.saveProgress() }
        }
        .onChange(of: keepAwake, initial: true) { _, awake in
            // Keep the screen on while connected or riding.
            UIApplication.shared.isIdleTimerDisabled = awake
        }
    }

    private var keepAwake: Bool {
        engine.bike.isBusy || engine.heart.isBusy || engine.ride != nil
    }

    private var heartUnit: String {
        switch engine.heart.state {
        case .connected: return "bpm"
        case .connecting: return "connecting…"
        case .reconnecting: return "lost watch, reconnecting…"
        default: return "tap to connect watch"
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(engine.bike.isConnected ? Color.green : Color.red)
                    .frame(width: 12, height: 12)
                VStack(alignment: .leading, spacing: 2) {
                    if let r = engine.ride {
                        HStack(spacing: 0) {
                            Text(r.name + " · ").lineLimit(1)
                            Text(Fmt.time(r.elapsed)).foregroundStyle(.yellow).monospacedDigit()
                        }
                        .font(.headline)
                    } else {
                        Text("Free ride, not saved").font(.headline).foregroundStyle(.secondary)
                    }
                    Text(statusText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    picker = .heart
                } label: {
                    Image(systemName: engine.heart.isConnected ? "heart.fill" : "heart")
                        .foregroundStyle(engine.heart.isBusy ? Color.red : Color.primary)
                        .accessibilityLabel("Heart rate")
                }
                Button {
                    highlightedRide = nil
                    showHistory = true
                } label: {
                    Image(systemName: "list.bullet").accessibilityLabel("History")
                }
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape").accessibilityLabel("Settings")
                }
            }
            HStack(spacing: 10) {
                Button {
                    if engine.ride == nil { showNewRide = true } else { showEndRide = true }
                } label: {
                    Text(engine.ride == nil ? "New Ride" : "End Ride").frame(maxWidth: .infinity)
                }
                .tint(engine.ride == nil ? Color.white : Color.red)

                Button {
                    if engine.bike.isBusy { engine.bike.disconnect() } else { picker = .bike }
                } label: {
                    Text(engine.bike.isBusy ? "Disconnect Bike" : "Connect Bike")
                        .frame(maxWidth: .infinity)
                }
                .tint(engine.bike.isBusy ? Color.white : Color.yellow)
            }
            .controlSize(.large)
            .fontWeight(.semibold)
        }
        .buttonStyle(.bordered)
    }

    private var statusText: String {
        switch engine.bike.state {
        case .off: return "Bluetooth unavailable"
        case .idle: return "Bike not connected"
        case .scanning: return "Looking for power meters…"
        case .connecting(let name): return "Connecting to \(name)…"
        case .connected(let name): return "Bike: \(name)"
        case .reconnecting(let name): return "Lost \(name). Pedal to wake it…"
        }
    }
}

// MARK: - Pieces

struct StatTile: View {
    let label: String
    let value: String
    let unit: String
    var color: Color = .white

    var body: some View {
        VStack(spacing: 4) {
            Text(label.uppercased())
                .font(.system(size: 15, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(value)
                .font(.system(size: 220, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.1)
                .foregroundStyle(color)
            Text(unit)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.09)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color(white: 0.17), lineWidth: 1))
    }
}

struct Banner: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.2)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.red, lineWidth: 1))
    }
}
