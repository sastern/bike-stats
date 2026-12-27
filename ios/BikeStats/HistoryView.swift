import SwiftUI

/// Past rides, newest first, with all-time totals.
struct HistoryView: View {
    @Environment(RideEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    let highlighted: UUID?

    init(highlighted: UUID? = nil) {
        self.highlighted = highlighted
    }

    private var newestFirst: [Ride] { Array(engine.rides.reversed()) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    totals
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section {
                    if engine.rides.isEmpty {
                        Text("No saved rides yet. Tap New Ride, give it a name, and tap End Ride when you finish.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(newestFirst) { ride in
                        RideRow(ride: ride, highlighted: ride.id == highlighted)
                    }
                    .onDelete { offsets in
                        let list = newestFirst
                        for i in offsets { engine.delete(list[i]) }
                    }
                } header: {
                    if !engine.rides.isEmpty { Text("Swipe left on a ride to delete it") }
                }
            }
            .navigationTitle("Past Rides")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }

    private var totals: some View {
        let seconds = engine.rides.reduce(0.0) { $0 + $1.elapsed }
        let joules = engine.rides.reduce(0.0) { $0 + $1.energyJ }
        let miles = engine.rides.reduce(0.0) { $0 + $1.miles }
        return HStack(spacing: 8) {
            TotalBox(value: "\(engine.rides.count)", label: "Rides")
            TotalBox(value: String(format: "%.1f", miles), label: "Miles")
            TotalBox(value: Fmt.time(seconds), label: "Time")
            TotalBox(value: seconds > 0 ? Fmt.whole(joules / seconds) : "--", label: "Avg W")
        }
    }
}

struct TotalBox: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(.title2, design: .rounded).weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(label.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.11)))
    }
}

struct RideRow: View {
    let ride: Ride
    let highlighted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(ride.name).font(.headline).lineLimit(1)
                Spacer()
                Text(ride.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), alignment: .leading)],
                      alignment: .leading, spacing: 10) {
                RideStat(Fmt.time(ride.elapsed), "Time")
                RideStat(String(format: "%.2f", ride.miles), "Miles")
                RideStat(Fmt.whole(ride.avgW), "Avg W")
                RideStat(Fmt.whole(ride.maxW), "Max W")
                RideStat(ride.best60W > 0 ? Fmt.whole(ride.best60W) : "--", "Best 60s")
                RideStat(String(format: "%.1f", ride.avgMph), "Avg mph")
                RideStat(Fmt.whole(ride.energyJ / 1000), "kJ")
                if let avgHR = ride.avgHR {
                    RideStat(Fmt.whole(avgHR), "Avg HR")
                }
                if let maxHR = ride.maxHR, maxHR > 0 {
                    RideStat(Fmt.whole(maxHR), "Max HR")
                }
            }
        }
        .padding(.vertical, 6)
        .listRowBackground(highlighted ? Color.yellow.opacity(0.15) : nil)
    }
}

struct RideStat: View {
    let value: String
    let label: String

    init(_ value: String, _ label: String) {
        self.value = value
        self.label = label
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
            Text(label.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
    }
}
