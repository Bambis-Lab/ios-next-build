import SwiftUI
import UniformTypeIdentifiers

@main
struct FitnessTrackerApp: App {
    @StateObject private var store = TrackerStore()
    var body: some Scene {
        WindowGroup { TrackerView().environmentObject(store) }
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .plainText] }
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw TrackerError.invalid }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct TrackerView: View {
    @EnvironmentObject private var store: TrackerStore
    @Environment(\.scenePhase) private var scenePhase
    @SceneStorage("selectedTrackerTab") private var tab = "training"
    var body: some View {
        VStack(spacing: 0) {
            if !store.message.isEmpty {
                Text(store.message).font(.footnote).padding(8).frame(maxWidth: .infinity)
                    .background(.regularMaterial).accessibilityLabel("Speicherstatus: " + store.message)
            }
            TabView(selection: $tab) {
                NavigationStack { TrainingView() .disabled(!store.ready) }.tabItem { Label("Training", systemImage: "dumbbell") }.tag("training")
                NavigationStack { PlansView() .disabled(!store.ready) }.tabItem { Label("Plan", systemImage: "calendar") }.tag("plans")
                NavigationStack { JournalView() .disabled(!store.ready) }.tabItem { Label("Journal", systemImage: "book") }.tag("journal")
                NavigationStack { HistoryView() .disabled(!store.ready) }.tabItem { Label("Verlauf", systemImage: "chart.xyaxis.line") }.tag("history")
                NavigationStack { SettingsView() }.tabItem { Label("Einstellungen", systemImage: "gearshape") }.tag("settings")
            }
        }
        .task { if store.cloudFolderConfigured { store.backupNow() } }
        .onChange(of: scenePhase) { _, value in store.setForeground(value == .active) }
    }
}

struct TrainingView: View {
    @EnvironmentObject private var store: TrackerStore
    @State private var activeID: UUID?
    @State private var exerciseID: UUID?
    @State private var reps = ""
    @State private var weight = ""
    @State private var note = ""
    @State private var kind = SetKind.working
    @State private var planID: UUID?
    @State private var edit: SetEditor?
    private enum InputField: Hashable { case weight, reps, note }
    @FocusState private var inputFocus: InputField?
    @State private var deleteID: UUID?
    private var exercises: [Exercise] { store.snapshot.exercises.filter { !$0.archived } }
    var body: some View {
        Form {
            Section("Einheit") {
                Picker("Plan (optional)", selection: $planID) {
                    Text("Freies Training").tag(UUID?.none)
                    ForEach(store.snapshot.plans) { Text($0.name).tag(Optional($0.id)) }
                }
                Button("Neue Trainingseinheit") {
                    let plan = store.snapshot.plans.first { $0.id == planID }
                    let session = TrainingSession(zone: store.snapshot.zone, planID: plan?.id, planName: plan?.name, planMinReps: plan?.minReps, planMaxReps: plan?.maxReps)
                    if store.update({ $0.sessions.append(session) }) { activeID = session.id }
                }
                Picker("Einheit", selection: $activeID) {
                    Text("Auswählen").tag(UUID?.none)
                    ForEach(store.snapshot.sessions.reversed()) { session in Text(session.timestamp.formatted(date: .abbreviated, time: .shortened)).tag(Optional(session.id)) }
                }
            }
            Section("Satz erfassen") {
                if let exerciseID, let last = store.snapshot.sessions.sorted(by: { $0.timestamp > $1.timestamp }).flatMap({ Array($0.sets.reversed()) }).first(where: { $0.exerciseID == exerciseID && $0.effectiveKind == .working }) {
                    let plan = store.snapshot.sessions.first { $0.id == activeID }
                    let range = (plan?.planMinReps ?? 4)...(plan?.planMaxReps ?? 8)
                    Text("Letzter Arbeitssatz: \(last.reps) Wdh. · " + progression(reps: last.reps, range: range).rawValue).font(.caption)
                }
                Picker("Übung", selection: $exerciseID) {
                    Text("Auswählen").tag(UUID?.none)
                    ForEach(exercises) { Text($0.name).tag(Optional($0.id)) }
                }.accessibilityIdentifier("trainingExercisePicker")
                VStack(alignment: .leading) {
                    TextField("Gewicht (kg, optional)", text: $weight).keyboardType(.decimalPad).accessibilityIdentifier("setWeight").focused($inputFocus, equals: .weight)
                    if !weight.isEmpty && InputRules.decimal(weight) == nil { Text("Ungültige Zahl").foregroundStyle(.secondary).accessibilityLabel("Ungültige Zahl für Gewicht (kg, optional)") }
                }
                TextField("Wiederholungen", text: $reps).keyboardType(.numberPad).accessibilityIdentifier("setReps").focused($inputFocus, equals: .reps)
                if !reps.isEmpty && InputRules.repetitions(reps) == nil { Text("Wiederholungen: 1–999").foregroundStyle(.secondary) }
                Picker("Satzart", selection: $kind) { Text("Arbeit").tag(SetKind.working); Text("Aufwärmen").tag(SetKind.warmup) }
                TextField("Notiz (optional)", text: $note).focused($inputFocus, equals: .note).submitLabel(.done).onSubmit { inputFocus = nil }
                Button("Satz speichern") {
                    guard let sessionID = activeID, let ex = exerciseID, let r = InputRules.repetitions(reps),
                          weight.isEmpty || InputRules.decimal(weight) != nil else { return }
                    let set = TrainingSet(exerciseID: ex, weight: InputRules.decimal(weight), reps: r, note: note, kind: kind)
                    if store.update({ snapshot in
                        guard let idx = snapshot.sessions.firstIndex(where: { $0.id == sessionID }) else { throw TrackerError.invalid }
                        snapshot.sessions[idx].sets.append(set)
                    }) { reps = ""; weight = ""; note = ""; inputFocus = nil }
                }.disabled(activeID == nil || !exercises.contains(where: { $0.id == exerciseID }) || InputRules.repetitions(reps) == nil || (!weight.isEmpty && InputRules.decimal(weight) == nil))
            }
            if let session = store.snapshot.sessions.first(where: { $0.id == activeID }) {
                Section("Gespeicherte Sätze") {
                    ForEach(session.sets) { set in
                        VStack(alignment: .leading) {
                            Text(store.snapshot.exercises.first(where: { $0.id == set.exerciseID })?.name ?? "Übung")
                            Text("\(set.reps) Wdh. · " + (set.weight.map { $0.formatted() + " kg" } ?? "ohne Gewicht")).foregroundStyle(.secondary)
                            if set.effectiveKind == .warmup { Text("Aufwärmen").font(.caption) }
                            Button("Satz bearbeiten") { edit = SetEditor(session: session.id, set: set, revision: store.revision) }.buttonStyle(.borderless)
                            Button("Satz löschen", role: .destructive) { deleteID = set.id }.buttonStyle(.borderless)
                        }
                    }
                }
            }
        }.navigationTitle("Training")
        .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Fertig") { inputFocus = nil }.accessibilityIdentifier("trainingKeyboardDone") } }
        .sheet(item: $edit) { value in SetEditView(editor: value).environmentObject(store) }
        .confirmationDialog("Satz wirklich löschen?", isPresented: Binding(get: { deleteID != nil }, set: { if !$0 { deleteID = nil } })) {
            Button("Löschen", role: .destructive) {
                if let activeID, let deleteID { _ = store.update { try $0.deleteSet(session: activeID, set: deleteID) } }
                deleteID = nil
            }
            Button("Abbrechen", role: .cancel) { deleteID = nil }
        }
    }
}

struct PlansView: View {
    @EnvironmentObject private var store: TrackerStore
    @State private var name = ""
    @State private var planName = ""
    @State private var selected = Set<UUID>()
    @State private var editingPlan: TrainingPlan?
    private enum Field: Hashable { case exercise, plan }
    @FocusState private var focusedField: Field?

    private func addExercise() {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        if store.update({ $0.exercises.append(Exercise(name: value)) }) {
            name = ""
            focusedField = nil
        }
    }
    var body: some View {
        Form {
            Section("Übungen") {
                TextField("Neue Übung", text: $name)
                    .focused($focusedField, equals: .exercise)
                    .submitLabel(.done)
                    .onSubmit { addExercise() }
                Button("Übung hinzufügen", action: addExercise).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                ForEach(store.snapshot.exercises) { e in
                    HStack {
                        Text(e.name)
                        Spacer()
                        Button(e.archived ? "Wiederherstellen" : "Archivieren") {
                            _ = store.update { s in if let i = s.exercises.firstIndex(where: { $0.id == e.id }) { s.exercises[i].archived.toggle() } }
                        }.buttonStyle(.borderless)
                    }
                }
            }
            Section("Trainingsplan") {
                TextField("Planname", text: $planName)
                    .focused($focusedField, equals: .plan)
                    .submitLabel(.done)
                    .onSubmit { focusedField = nil }
                ForEach(store.snapshot.exercises.filter { !$0.archived }) { e in
                    Toggle(e.name, isOn: Binding(get: { selected.contains(e.id) }, set: { value in if value { selected.insert(e.id) } else { selected.remove(e.id) } }))
                }
                Button("Plan speichern") {
                    let plan = TrainingPlan(name: planName, exerciseIDs: store.snapshot.exercises.filter { selected.contains($0.id) }.map(\.id))
                    if store.update({ $0.plans.append(plan) }) { planName = ""; selected = []; focusedField = nil }
                }.disabled(planName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selected.isEmpty)
                ForEach(store.snapshot.plans) { plan in Button(plan.name) { editingPlan = plan } }
            }
        }.navigationTitle("Plan")
            .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Fertig") { focusedField = nil }.accessibilityIdentifier("planKeyboardDone") } }
            .sheet(item: $editingPlan) { PlanEditView(plan: $0, revision: store.revision).environmentObject(store) }
    }
}

struct JournalView: View {
    @EnvironmentObject private var store: TrackerStore
    @State private var label = ""
    @State private var protein = ""
    @State private var energy = ""
    @State private var editing: JournalEntry?
    var body: some View {
        Form {
            Section("Freiwilliger Eintrag") {
                TextField("Bezeichnung", text: $label)
                TextField("Energie (kcal, optional)", text: $energy).keyboardType(.decimalPad)
                TextField("Protein (g, optional)", text: $protein).keyboardType(.decimalPad)
                Button("Eintrag speichern") {
                    let entry = JournalEntry(label: label.trimmingCharacters(in: .whitespacesAndNewlines), energy: InputRules.decimal(energy), protein: InputRules.decimal(protein))
                    if store.update({ $0.journal.append(entry) }) { label = ""; energy = ""; protein = "" }
                }.disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (!energy.isEmpty && InputRules.decimal(energy) == nil) || (!protein.isEmpty && InputRules.decimal(protein) == nil))
            }
            Section("Einträge") {
                ForEach(store.snapshot.journal.reversed()) { item in
                    VStack(alignment: .leading) {
                        Button(item.label) { editing = item }.buttonStyle(.borderless)
                        Text(item.timestamp.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                        if let energy = item.energy { Text("Energie: \(energy.formatted()) kcal") }
                        if let protein = item.protein { Text("Protein: \(protein.formatted()) g") }
                    }
                }
            }
        }.navigationTitle("Journal").sheet(item: $editing) { JournalEditView(entry: $0, revision: store.revision).environmentObject(store) }
    }
}

struct HistoryView: View {
    @EnvironmentObject private var store: TrackerStore
    @State private var filter: UUID?
    @State private var recent = false
    var body: some View {
        List {
            Picker("Übung", selection: $filter) { Text("Alle").tag(UUID?.none); ForEach(store.snapshot.exercises) { Text($0.name).tag(Optional($0.id)) } }
            Toggle("Letzte 30 Tage", isOn: $recent)
            ForEach(store.snapshot.sessions.filter { !recent || $0.timestamp >= Date().addingTimeInterval(-30 * 86400) }.sorted { $0.timestamp > $1.timestamp }) { session in
                Section(session.timestamp.formatted(date: .abbreviated, time: .shortened)) {
                    if let zone = TimeZone(identifier: session.zone), let day = try? trainingDay(session.timestamp, zone: zone, boundary: store.snapshot.dayStart) { Text("Trainingstag: \(day.day ?? 0).\(day.month ?? 0).\(day.year ?? 0)").font(.caption) }
                    if let name = session.planName { Text(name).font(.headline) }
                    ForEach(session.sets.filter { filter == nil || $0.exerciseID == filter }) { set in
                        VStack(alignment: .leading) {
                            Text(store.snapshot.exercises.first(where: { $0.id == set.exerciseID })?.name ?? "Übung")
                            Text("\(set.reps) Wdh. · " + (set.weight.map { $0.formatted() + " kg" } ?? "–"))
                            if set.effectiveKind == .working, let estimate = estimatedMax(weight: set.weight, reps: set.reps) { Text("Geschätztes 1RM: \(estimate.formatted(.number.precision(.fractionLength(1)))) kg").font(.caption) }
                            if !set.note.isEmpty { Text(set.note).font(.caption) }
                        }
                    }
                }
            }
        }.navigationTitle("Verlauf")
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: TrackerStore
    @State private var exporting = false
    @State private var importing = false
    @State private var choosingFolder = false
    @State private var document = BackupDocument()
    @State private var preview: ImportPreview?
    @State private var markdown = false
    @State private var showingPreview = false
    var body: some View {
        Form {
            Section("Lokaler Speicher") {
                Text("Keine App-Anmeldung erforderlich. Daten liegen auf diesem Gerät.")
                Picker("Zeitzone", selection: Binding(get: { store.snapshot.zone }, set: { v in _ = store.update { $0.zone = v } })) { ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) } }.disabled(!store.ready)
                Stepper("Tageswechsel: \(store.snapshot.dayStart) Uhr", value: Binding(get: { store.snapshot.dayStart }, set: { v in _ = store.update { $0.dayStart = v } }), in: 0...23)
            }
            Section("iCloud Drive / Dateien") {
                Text("Wähle einen Ordner in iCloud Drive. Nach Änderungen wird eine neue geprüfte Sicherung geschrieben. iOS entscheidet, wann sie hochgeladen wird. Keine automatische Mehrgeräte-Zusammenführung.")
                Button(store.cloudFolderConfigured ? "Sicherungsordner ändern" : "Sicherungsordner auswählen") { choosingFolder = true; importing = true }
                if store.cloudFolderConfigured {
                    Button("Jetzt sichern") { store.backupNow(force: true) }
                    Button("Ordner trennen") { store.disconnectFolder() }
                }
                Button("Sicherung exportieren") {
                    do { markdown = false; document = BackupDocument(data: try SnapshotEnvelope.encode(store.snapshot)); exporting = true }
                    catch { store.message = error.localizedDescription }
                }.disabled(!store.ready)
                Button("Markdown exportieren") { markdown = true; document = BackupDocument(data: markdownExport(store.snapshot)); exporting = true }.disabled(!store.ready)
                Button("Sicherung importieren") { choosingFolder = false; importing = true }
                Text("Sicherungen enthalten persönliche Daten. Sie sind nicht zusätzlich passwortverschlüsselt; wähle nur einen eigenen privaten Ordner.").font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("Einstellungen")
        .fileExporter(isPresented: $exporting, document: document, contentType: markdown ? .plainText : .json, defaultFilename: markdown ? "FitnessTracker.md" : "FitnessTracker-Backup") { result in
            switch result { case .success: store.message = "Datei exportiert."; case .failure(let error): store.message = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: choosingFolder ? [.folder] : [.json]) { result in
            do {
                let url = try result.get()
                if choosingFolder { try store.chooseFolder(url); return }
                guard url.startAccessingSecurityScopedResource() else { throw TrackerError.unavailable }
                defer { url.stopAccessingSecurityScopedResource() }
                let coordinator = NSFileCoordinator(filePresenter: nil)
                var error: NSError?
                var data: Data?
                coordinator.coordinate(readingItemAt: url, options: [], error: &error) { selected in
                    if let info = try? selected.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]), info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize, size <= 20_000_000 { data = try? Data(contentsOf: selected) }
                }
                if let error { throw error }
                guard let data else { throw TrackerError.unavailable }
                preview = try store.prepareImport(data)
                showingPreview = true
            } catch { store.message = error.localizedDescription }
        }
        .confirmationDialog("Sicherung importieren?", isPresented: $showingPreview, titleVisibility: .visible) {
            Button(preview?.recovering == true ? "Wiederherstellen (Original behalten)" : "Einträge zusammenführen") { if let preview { _ = store.applyImport(preview) }; preview = nil }
            Button("Abbrechen", role: .cancel) { preview = nil }
        } message: {
            if let preview { Text("\(preview.exercises) Übungen, \(preview.sessions) Einheiten, \(preview.journal) Journaleinträge. Abweichende Versionen werden nicht überschrieben. \(preview.warnings.joined(separator: " "))") }
        }
    }
}
