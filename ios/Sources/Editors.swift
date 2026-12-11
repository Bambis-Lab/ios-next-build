import SwiftUI

struct DecimalEntry: View {
    let title: String
    let identifier: String
    @Binding var value: String
    var body: some View {
        VStack(alignment: .leading) {
            TextField(title, text: $value).keyboardType(.decimalPad).accessibilityIdentifier(identifier)
            if !value.isEmpty && InputRules.decimal(value) == nil { Text("Ungültige Zahl").foregroundStyle(.secondary).accessibilityLabel("Ungültige Zahl für " + title) }
        }
    }
}
struct SetEditor: Identifiable {
    let session: UUID
    let set: TrainingSet
    let revision: UInt64
    var id: UUID { self.set.id }
}
struct SetEditView: View {
    @EnvironmentObject private var store: TrackerStore
    @Environment(\.dismiss) private var dismiss
    let editor: SetEditor
    init(editor: SetEditor) { self.editor = editor }
    @State private var reps = ""
    @State private var weight = ""
    @State private var note = ""
    var body: some View {
        NavigationStack {
            Form {
                TextField("Wiederholungen", text: $reps).keyboardType(.numberPad)
                DecimalEntry(title: "Gewicht (kg)", identifier: "editWeight", value: $weight)
                TextField("Notiz", text: $note)
                Button("Korrektur speichern") {
                    guard let count = InputRules.repetitions(reps) else { return }
                    var set = editor.set; set.reps = count; set.weight = InputRules.decimal(weight); set.note = note
                    if store.update(expected: editor.revision, { try $0.correctSet(session: editor.session, value: set) }) { dismiss() }
                }.disabled(InputRules.repetitions(reps) == nil || (!weight.isEmpty && InputRules.decimal(weight) == nil))
                Text(store.message).font(.footnote)
            }.navigationTitle("Satz bearbeiten").onAppear { reps = String(editor.set.reps); weight = editor.set.weight.map { String($0) } ?? ""; note = editor.set.note }
        }
    }
}
struct PlanEditView: View {
    @EnvironmentObject private var store: TrackerStore
    @Environment(\.dismiss) private var dismiss
    @State var plan: TrainingPlan
    let revision: UInt64
    init(plan: TrainingPlan, revision: UInt64) { _plan = State(initialValue: plan); self.revision = revision }
    @State private var confirmDelete = false
    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $plan.name)
                Stepper("Min. Wdh.: \(plan.minReps)", value: $plan.minReps, in: 1...max(1, plan.maxReps))
                Stepper("Max. Wdh.: \(plan.maxReps)", value: $plan.maxReps, in: plan.minReps...999)
                ForEach(1...7, id: \.self) { day in
                    Toggle(["Mo","Di","Mi","Do","Fr","Sa","So"][day - 1], isOn: Binding(get: { plan.weekdays.contains(day) }, set: { enabled in
                        if enabled { plan.weekdays.append(day); plan.weekdays.sort() } else { plan.weekdays.removeAll { $0 == day } }
                    }))
                }
                Section("Reihenfolge") {
                    ForEach(plan.exerciseIDs, id: \.self) { id in
                        Text(store.snapshot.exercises.first { $0.id == id }?.name ?? "Übung")
                    }.onMove { plan.exerciseIDs.move(fromOffsets: $0, toOffset: $1) }
                    ForEach(store.snapshot.exercises.filter { !$0.archived }) { e in
                        Toggle(e.name, isOn: Binding(get: { plan.exerciseIDs.contains(e.id) }, set: { enabled in
                            if enabled { plan.exerciseIDs.append(e.id) } else { plan.exerciseIDs.removeAll { $0 == e.id } }
                        }))
                    }
                }
                Button("Speichern") {
                    if store.update(expected: revision, { s in
                        guard let i = s.plans.firstIndex(where: { $0.id == plan.id }) else { throw TrackerError.invalid }
                        s.plans[i] = plan
                    }) { dismiss() }
                }
                Button("Plan löschen", role: .destructive) { confirmDelete = true }
                Text(store.message).font(.footnote)
            }.navigationTitle("Plan bearbeiten").toolbar { EditButton() }
            .confirmationDialog("Plan löschen?", isPresented: $confirmDelete) {
                Button("Löschen", role: .destructive) {
                    if store.update(expected: revision, { s in s.plans.removeAll { $0.id == plan.id }; s.markDeleted(plan.id) }) { dismiss() }
                }
            }
        }
    }
}
struct JournalEditView: View {
    @EnvironmentObject private var store: TrackerStore
    @Environment(\.dismiss) private var dismiss
    @State var entry: JournalEntry
    let revision: UInt64
    init(entry: JournalEntry, revision: UInt64) { _entry = State(initialValue: entry); self.revision = revision }
    @State private var energy = ""
    @State private var protein = ""
    @State private var confirmDelete = false
    var body: some View {
        NavigationStack {
            Form {
                TextField("Bezeichnung", text: $entry.label)
                DecimalEntry(title: "Energie (optional)", identifier: "editEnergy", value: $energy)
                DecimalEntry(title: "Protein (optional)", identifier: "editProtein", value: $protein)
                Button("Speichern") {
                    entry.energy = InputRules.decimal(energy); entry.protein = InputRules.decimal(protein)
                    if store.update(expected: revision, { s in
                        guard let i = s.journal.firstIndex(where: { $0.id == entry.id }) else { throw TrackerError.invalid }
                        s.journal[i] = entry
                    }) { dismiss() }
                }.disabled((!energy.isEmpty && InputRules.decimal(energy) == nil) || (!protein.isEmpty && InputRules.decimal(protein) == nil))
                Button("Eintrag löschen", role: .destructive) { confirmDelete = true }
                Text(store.message).font(.footnote)
            }.navigationTitle("Journal bearbeiten")
            .onAppear { energy = entry.energy.map { String($0) } ?? ""; protein = entry.protein.map { String($0) } ?? "" }
            .confirmationDialog("Journaleintrag löschen?", isPresented: $confirmDelete) {
                Button("Löschen", role: .destructive) {
                    if store.update(expected: revision, { s in s.journal.removeAll { $0.id == entry.id }; s.markDeleted(entry.id) }) { dismiss() }
                }
            }
        }
    }
}
