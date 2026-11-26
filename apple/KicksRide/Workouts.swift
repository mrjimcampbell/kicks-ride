import SwiftUI
import KicksCore

/// The workout library: built-in presets plus the runner's own, saved on the phone.
@MainActor @Observable
final class WorkoutLibrary {
    private static let key = "kr.workouts"
    private(set) var own: [Workout] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let list = try? JSONDecoder().decode([Workout].self, from: data) { own = list }
    }

    var all: [Workout] { Workout.presets + own }
    func workout(id: String) -> Workout? { all.first { $0.id == id } }

    /// Adds, or replaces a saved one with the same id. Editing a preset saves a copy.
    @discardableResult
    func save(_ w: Workout) -> Workout {
        var w = w
        if w.isPreset { w.id = "u-" + UUID().uuidString }
        if let i = own.firstIndex(where: { $0.id == w.id }) { own[i] = w } else { own.append(w) }
        persist()
        return w
    }

    func delete(id: String) { own.removeAll { $0.id == id }; persist() }

    private func persist() {
        if let data = try? JSONEncoder().encode(own) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

// MARK: - Library

/// Pick the workout for the next run (or freestyle). Swipe to edit / delete; + builds a new one.
struct WorkoutsView: View {
    @Environment(WorkoutLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.workout) private var selectedID = ""
    @State private var editing: Workout?

    var body: some View {
        List {
            Section {
                row(name: "Freestyle", detail: "No workout: you set the speed", id: "", chart: nil)
            }
            Section("Workouts") {
                ForEach(library.all) { w in
                    row(name: w.name, detail: w.summary, id: w.id, chart: w)
                        .swipeActions {
                            if !w.isPreset {
                                Button("Delete", role: .destructive) {
                                    if selectedID == w.id { selectedID = "" }
                                    library.delete(id: w.id)
                                }
                            }
                            Button(w.isPreset ? "Copy" : "Edit") { editing = w }.tint(.blue)
                        }
                }
            }
        }
        .navigationTitle("Workout")
        .toolbar {
            Button("New", systemImage: "plus") {
                editing = Workout(name: "", plan: .intervals(IntervalPlan()))
            }
        }
        .sheet(item: $editing) { w in
            NavigationStack {
                WorkoutBuilderView(workout: w) { saved in
                    selectedID = library.save(saved).id
                    editing = nil
                }
            }
        }
    }

    private func row(name: String, detail: String, id: String, chart: Workout?) -> some View {
        Button {
            selectedID = id
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(name).font(.headline).foregroundStyle(.primary)
                    Spacer()
                    if id == selectedID { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                if let chart { WorkoutChart(blocks: chart.blocks).frame(height: 28) }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Builder

/// The quick builder (intervals or steady), like the web app's Build tab, with a live preview.
struct WorkoutBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    let onSave: (Workout) -> Void
    @State private var name: String
    @State private var steady: Bool
    @State private var ip: IntervalPlan
    @State private var sp: SteadyPlan
    private let original: Workout

    init(workout: Workout, onSave: @escaping (Workout) -> Void) {
        self.original = workout
        self.onSave = onSave
        _name = State(initialValue: workout.isPreset ? "" : workout.name)
        switch workout.plan {
        case .steady(let p):
            _steady = State(initialValue: true); _sp = State(initialValue: p); _ip = State(initialValue: IntervalPlan())
        case .intervals(let p):
            _steady = State(initialValue: false); _ip = State(initialValue: p); _sp = State(initialValue: SteadyPlan())
        case .blocks:
            _steady = State(initialValue: false); _ip = State(initialValue: IntervalPlan()); _sp = State(initialValue: SteadyPlan())
        }
    }

    private var built: Workout {
        let auto = steady ? "Steady \(Int(sp.minutes)) min" : "\(ip.reps) × \(Int(ip.repMetres)) m"
        return Workout(id: original.id, name: name.trimmingCharacters(in: .whitespaces).isEmpty ? auto : name,
                       plan: steady ? .steady(sp) : .intervals(ip))
    }

    var body: some View {
        Form {
            Section {
                Picker("Type", selection: $steady) {
                    Text("Intervals").tag(false)
                    Text("Steady / easy").tag(true)
                }
                .pickerStyle(.segmented)
                TextField("Name (optional)", text: $name)
            }
            if steady {
                Section {
                    Stepper(value: $sp.minutes, in: 1...240, step: 5) { LabeledContent("Duration", value: "\(Int(sp.minutes)) min") }
                    PaceField(label: "Pace", seconds: $sp.pace)
                    InclineStepper(value: $sp.incline)
                } footer: { Text("The app holds the belt at this pace.") }
            } else {
                Section("Reps") {
                    Stepper(value: $ip.reps, in: 1...40) { LabeledContent("Reps", value: "\(ip.reps)") }
                    Stepper(value: $ip.repMetres, in: 100...5000, step: 100) { LabeledContent("Distance", value: "\(Int(ip.repMetres)) m") }
                    PaceField(label: "Pace", seconds: $ip.repPace)
                    InclineStepper(value: $ip.repIncline)
                }
                Section("Recovery") {
                    Stepper(value: $ip.recoverySeconds, in: 0...600, step: 15) { LabeledContent("Time", value: "\(Int(ip.recoverySeconds)) s") }
                    Stepper(value: $ip.recoveryKmh, in: 1...12, step: 0.5) { LabeledContent("Speed", value: "\(Format.speed(ip.recoveryKmh)) km/h") }
                    InclineStepper(value: $ip.recoveryIncline)
                }
                Section {
                    Stepper(value: $ip.warmupMinutes, in: 0...60) { LabeledContent("Warm-up", value: "\(Int(ip.warmupMinutes)) min") }
                    PaceField(label: "Warm-up pace", seconds: $ip.warmupPace)
                    Stepper(value: $ip.cooldownMinutes, in: 0...60) { LabeledContent("Cool-down", value: "\(Int(ip.cooldownMinutes)) min") }
                    PaceField(label: "Cool-down pace", seconds: $ip.cooldownPace)
                } footer: { Text("Warm-up and cool-down use the recovery incline. Reps end on distance, recoveries on time.") }
            }
            Section {
                WorkoutChart(blocks: built.blocks).frame(height: 44)
                Text(built.summary).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(original.isPreset || original.name.isEmpty ? "New workout" : "Edit workout")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(built) } }
        }
    }
}

/// A min:sec per km field with ±5 s steppers; typed text like "4:15" is accepted on submit.
struct PaceField: View {
    let label: String
    @Binding var seconds: Double
    @State private var text = ""

    var body: some View {
        Stepper {
            HStack {
                Text(label)
                Spacer()
                TextField("4:15", text: $text)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.numbersAndPunctuation)
                    .frame(width: 64)
                    .onSubmit { if let s = Format.parsePace(text) { seconds = s } else { text = Format.pace(seconds) } }
                Text("/km").foregroundStyle(.secondary)
            }
        } onIncrement: { seconds = min(900, seconds + 5) } onDecrement: { seconds = max(120, seconds - 5) }
        .onAppear { text = Format.pace(seconds) }
        .onChange(of: seconds) { _, s in text = Format.pace(s) }
        .monospacedDigit()
    }
}

struct InclineStepper: View {
    @Binding var value: Double
    var body: some View {
        Stepper(value: $value, in: 0...15, step: 0.5) { LabeledContent("Incline", value: "\(Format.incline(value)) %") }
    }
}

// MARK: - Chart and strip

/// Bars sized by each block's estimated time, height by target speed; work blocks in the accent
/// colour (as in the web app's library).
struct WorkoutChart: View {
    let blocks: [StripBlock]
    var current: Int? = nil
    /// 0…1 through the current block (draws a marker).
    var progress: Double? = nil

    init(blocks: [Block], current: Int? = nil, progress: Double? = nil) {
        self.blocks = blocks.map(StripBlock.init); self.current = current; self.progress = progress
    }
    init(strip: [StripBlock], current: Int?, progress: Double?) {
        self.blocks = strip; self.current = current; self.progress = progress
    }

    var body: some View {
        Canvas { ctx, size in
            let total = max(1, blocks.reduce(0) { $0 + $1.seconds })
            var x = 0.0
            for (i, b) in blocks.enumerated() {
                let w = b.seconds / total * size.width
                let h = (0.15 + b.intensity * 0.85) * size.height
                let rect = CGRect(x: x + 0.5, y: size.height - h, width: max(1, w - 1), height: h)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(colour(b.kind, done: current.map { i < $0 } ?? false, now: i == current)))
                if i == current, let p = progress {
                    let mx = x + w * p
                    ctx.fill(Path(CGRect(x: mx - 1, y: 0, width: 2, height: size.height)), with: .color(.primary))
                }
                x += w
            }
        }
    }

    private func colour(_ kind: String, done: Bool, now: Bool) -> Color {
        let base: Color = switch kind {
        case "work": .orange
        case "recovery": .gray.opacity(0.5)
        default: .orange.opacity(0.45)
        }
        return done ? base.opacity(0.35) : now ? base : base.opacity(0.85)
    }
}
