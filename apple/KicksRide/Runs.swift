import SwiftUI
import KicksCore
import KicksFTMS
import KicksRecording

// MARK: - Finish sheet

/// Opens when End is tapped. The run is held (clock and distance stop) and the belt keeps going
/// until the runner picks: Save (stops the belt, keeps the run), Keep going, or Discard.
struct FinishView: View {
    @Environment(BluetoothHub.self) private var hub
    /// Keep going closes only this sheet; `close` leaves the run screen too.
    @Environment(\.dismiss) private var dismissSheet
    let session: RunSession
    let close: () -> Void
    @State private var confirmDiscard = false
    @State private var tcxURL: URL?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    RunSummaryView(recording: session.recording, live: true)
                    if session.saved { savedActions } else { endActions }
                }
                .padding()
            }
            .navigationTitle(session.saved ? "Saved" : "Finish run")
            .navigationBarTitleDisplayMode(.inline)
        }
        .confirmationDialog("Discard this run?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard run", role: .destructive) {
                session.discard(hub: hub)
                close()
            }
        } message: {
            Text("Stops the belt and deletes the recording. This can't be undone.")
        }
    }

    private var endActions: some View {
        VStack(spacing: 12) {
            Button {
                session.finish(hub: hub)
                tcxURL = try? RunStore.standard.exportTCX(session.recording)
            } label: {
                Text("Save run").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .disabled(session.recording.points.count < 2)
            Text("Saving stops the belt.").font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button {
                    session.unfreeze()
                    dismissSheet()
                } label: { Text("Keep going").frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.bordered)
                Button(role: .destructive) { confirmDiscard = true } label: {
                    Text("Discard").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var savedActions: some View {
        VStack(spacing: 12) {
            if let tcxURL {
                ShareLink(item: tcxURL) {
                    Label("Share .tcx", systemImage: "square.and.arrow.up")
                        .font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                Text("Save to Files, AirDrop it, or upload it at strava.com/upload. Direct Strava upload comes next.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Button { close() } label: { Text("Done").frame(maxWidth: .infinity, minHeight: 44) }
                .buttonStyle(.bordered)
        }
    }
}

// MARK: - Summary (Finish sheet and saved runs)

struct RunSummaryView: View {
    let recording: Recording
    /// The run on the Finish sheet (not yet saved, but not a crashed one either).
    var live = false

    var body: some View {
        let r = recording
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name).font(.title2.bold())
                Text(r.start.formatted(date: .abbreviated, time: .shortened)
                     + (r.finished || live ? "" : " · not saved (app closed mid-run)"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 12) {
                GridRow {
                    stat(Format.duration(r.movingSeconds), "time")
                    stat(Format.distanceKm(r.distance), "km")
                }
                GridRow {
                    stat(Format.pace(r.averagePace), "avg min/km")
                    stat(r.averageHeartRate.map(String.init) ?? "–", "avg bpm")
                }
            }
            let laps = r.laps
            let hasHR = r.averageHeartRate != nil
            if laps.count > 1 {
                Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                    GridRow {
                        Text("Lap").gridColumnAlignment(.leading)
                        Text("Time"); Text("m"); Text("/km")
                        if hasHR { Text("bpm") }
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Divider()
                    ForEach(Array(laps.enumerated()), id: \.offset) { _, lap in
                        GridRow {
                            Text(lap.title).gridColumnAlignment(.leading)
                                .fontWeight(lap.title.hasPrefix("Rep") ? .semibold : .regular)
                            Text(Format.duration(lap.seconds))
                            Text("\(Int(lap.metres.rounded()))")
                            Text(Format.pace(lap.pace))
                            if hasHR { Text(lap.averageHeartRate.map(String.init) ?? "–") }
                        }
                        .foregroundStyle(lap.title.hasPrefix("Rep") ? .primary : .secondary)
                    }
                }
                .font(.body)
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stat(_ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(size: 40, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5).lineLimit(1)
            Text(unit).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Saved runs

struct RunsView: View {
    @State private var runs: [Recording] = []

    var body: some View {
        List {
            ForEach(runs) { r in
                NavigationLink {
                    RunDetailView(recording: r) { runs.removeAll { $0.id == r.id } }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.name).font(.headline)
                        Text("\(r.start.formatted(date: .abbreviated, time: .shortened)) · \(Format.distanceKm(r.distance)) km · \(Format.duration(r.movingSeconds))\(r.finished ? "" : " · not saved")")
                            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
            .onDelete { idx in
                for i in idx { RunStore.standard.delete(id: runs[i].id) }
                runs.remove(atOffsets: idx)
            }
        }
        .overlay {
            if runs.isEmpty {
                ContentUnavailableView("No runs yet", systemImage: "figure.run",
                                       description: Text("Runs are kept here when you tap Save on the Finish screen."))
            }
        }
        .navigationTitle("Runs")
        .onAppear { runs = RunStore.standard.all() }
    }
}

struct RunDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let recording: Recording
    let deleted: () -> Void
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                RunSummaryView(recording: recording)
                if let url = try? RunStore.standard.exportTCX(recording) {
                    ShareLink(item: url) {
                        Label("Share .tcx", systemImage: "square.and.arrow.up")
                            .font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("Delete run", role: .destructive) { confirmDelete = true }
            }
            .padding()
        }
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete this run?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                RunStore.standard.delete(id: recording.id)
                deleted()
                dismiss()
            }
        } message: { Text("This can't be undone.") }
    }
}
