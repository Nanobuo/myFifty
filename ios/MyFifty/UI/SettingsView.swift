import SwiftUI
import UniformTypeIdentifiers
import MyFiftyCore

/// Documento per il pannello "Esporta" di iOS.
struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Binding var addHousehold: Bool

    @State private var renaming = false
    @State private var editingName = false
    @State private var textValue = ""
    @State private var confirmRegen = false
    @State private var confirmLeave = false
    @State private var editCategory: MyFiftyCore.Category?
    @State private var newCategory = false
    @State private var exportDoc: ExportDocument?
    @State private var exportType: UTType = .json
    @State private var exportName = ""
    @State private var importing = false
    @State private var importPreview: ImportExport.ImportResult?
    @State private var confirmSignOut = false
    @State private var notificationsAllowed = true

    var body: some View {
        Group {
            if let d = model.data { form(d) } else { ProgressView() }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func form(_ d: HouseholdData) -> some View {
        let me = model.myId
        let usage = Dictionary(grouping: d.expenses, by: \.category).mapValues(\.count)
        let safeName = d.household.name.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "_")
        let stamp = model.today().description

        return Form {
            Section("Casa") {
                HStack {
                    Text(d.household.name).font(.title3.weight(.semibold))
                    Spacer()
                    Button { textValue = d.household.name; renaming = true } label: { Image(systemName: "pencil") }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Codice invito").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text(spaced(d.household.inviteCode)).font(.system(.title2, design: .monospaced).weight(.bold))
                        Spacer()
                        Button { UIPasteboard.general.string = d.household.inviteCode; model.show("Codice copiato") } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                        ShareLink(item: inviteMessage(d.household)) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .buttonStyle(.borderless)
                        Button { confirmRegen = true } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless)
                    }
                    Text("Condividi il link: chi lo apre con myFifty installato entra subito nella casa. In alternativa può inserire il codice a mano.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Membri (\(d.members.count))") {
                ForEach(d.members) { m in
                    HStack(spacing: 12) {
                        AvatarView(name: m.name)
                        VStack(alignment: .leading) {
                            Text(m.name + (m.id == me ? " (tu)" : ""))
                            if m.role == "owner" { Text("Ha creato la casa").font(.caption2).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if m.id == me {
                            Button { textValue = model.myName; editingName = true } label: { Image(systemName: "pencil") }.buttonStyle(.borderless)
                        }
                    }
                }
                Button("Crea o entra in un'altra casa") { addHousehold = true }
            }

            Section("Categorie") {
                ForEach(d.categories) { c in
                    Button { editCategory = c } label: {
                        HStack(spacing: 12) {
                            CategoryBadge(category: c, size: 34)
                            VStack(alignment: .leading) {
                                Text(c.name).foregroundStyle(.primary)
                                let n = usage[c.key] ?? 0
                                Text(n == 1 ? "1 movimento" : "\(n) movimenti").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Button { newCategory = true } label: { Label("Aggiungi categoria", systemImage: "plus") }
            }

            Section {
                Toggle(isOn: Binding(get: { model.notifyActivity }, set: { model.notifyActivity = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Attività dei coinquilini")
                        Text("Spese aggiunte, modificate o eliminate dagli altri (controllate quando iOS lo consente)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: Binding(get: { model.notifyReminders }, set: { model.notifyReminders = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Promemoria")
                        Text("Saldo negli ultimi giorni del mese e spese ricorrenti da aggiungere a inizio mese")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !notificationsAllowed {
                    Button("Le notifiche sono disattivate: apri le impostazioni") {
                        if let u = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(u) }
                    }
                }
            } header: { Text("Notifiche") }
            .task { notificationsAllowed = await Notifications.isAuthorized() }

            Section("Aspetto") {
                Picker("Tema", selection: Binding(get: { model.theme }, set: { model.theme = $0 })) {
                    ForEach(ThemeMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Button {
                    if let data = try? model.exportJSON() {
                        exportType = .json; exportName = "myfifty_\(safeName)_\(stamp).json"; exportDoc = ExportDocument(data: data)
                    }
                } label: { action("square.and.arrow.down", "Backup completo (JSON)", "Reimportabile senza creare duplicati") }
                Button {
                    exportType = .commaSeparatedText; exportName = "myfifty_\(safeName)_\(stamp).csv"
                    exportDoc = ExportDocument(data: model.exportCSV())
                } label: { action("tablecells", "Esporta in CSV", "Per Excel o Numbers") }
                Button { importing = true } label: {
                    action("square.and.arrow.up.on.square", "Importa da file", "JSON di myFifty (anche da Android) o CSV")
                }
            } header: { Text("Importa ed esporta") }

            Section("Aggiornamenti") {
                LabeledContent("Versione installata", value: AppModel.appVersion)
                Button {
                    Task { await model.checkForUpdates(manual: true) }
                } label: {
                    if model.update == .checking { HStack { ProgressView(); Text("Controllo…") } }
                    else { Label("Controlla aggiornamenti", systemImage: "arrow.down.circle") }
                }
                .disabled(model.update == .checking)
            }

            Section("Account") {
                VStack(alignment: .leading) {
                    Text(model.myName.isEmpty ? "—" : model.myName).font(.headline)
                    Text(model.myEmail ?? "").font(.caption).foregroundStyle(.secondary)
                }
                Button("Esci") {
                    if model.pending.isEmpty { Task { await model.signOut() } } else { confirmSignOut = true }
                }
                Button("Lascia la casa", role: .destructive) { confirmLeave = true }
            }

            Section {
                VStack(spacing: 6) {
                    LogoView(size: 56)
                    Text("myFifty \(AppModel.appVersion)").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.appBackground)
        .refreshable { await model.refresh() }
        .alert("Nome della casa", isPresented: $renaming) {
            TextField("Nome", text: $textValue)
            Button("Salva") { Task { await model.renameHousehold(textValue) } }
            Button("Annulla", role: .cancel) {}
        }
        .alert("Il tuo nome", isPresented: $editingName) {
            TextField("Nome", text: $textValue)
            Button("Salva") { Task { await model.updateName(textValue) } }
            Button("Annulla", role: .cancel) {}
        }
        .confirmationDialog("Uscire dall'account?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Esci comunque", role: .destructive) { Task { await model.signOut() } }
        } message: {
            Text("Ci sono \(model.pending.count) modifiche non ancora sincronizzate (sei offline). Se esci adesso andranno perse.")
        }
        .confirmationDialog("Generare un nuovo codice?", isPresented: $confirmRegen, titleVisibility: .visible) {
            Button("Genera") { Task { await model.regenerateInvite() } }
        } message: { Text("Il codice attuale smetterà di funzionare. I membri già presenti non vengono toccati.") }
        .confirmationDialog("Lasciare \"\(d.household.name)\"?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Lascia", role: .destructive) { Task { await model.leaveHousehold() } }
        } message: {
            Text("Non vedrai più le spese di questa casa. Se sei l'ultimo membro la casa e tutti i suoi movimenti verranno eliminati definitivamente. Ti consigliamo di esportare un backup prima.")
        }
        .sheet(item: $editCategory) { c in
            CategoryEditorView(initial: c, existingNames: d.categories.map(\.name))
        }
        .sheet(isPresented: $newCategory) {
            CategoryEditorView(initial: nil, existingNames: d.categories.map(\.name))
        }
        .fileExporter(isPresented: Binding(get: { exportDoc != nil }, set: { if !$0 { exportDoc = nil } }),
                      document: exportDoc, contentType: exportType, defaultFilename: exportName) { result in
            if case .success = result { model.show("File esportato") }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .commaSeparatedText, .plainText, .data]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { model.show("Impossibile leggere il file"); return }
            do { importPreview = try model.prepareImport(text) } catch { model.show("File non valido: \(error.localizedDescription)") }
        }
        .sheet(isPresented: Binding(get: { importPreview != nil }, set: { if !$0 { importPreview = nil } })) {
            if let r = importPreview { ImportPreviewView(result: r) { importPreview = nil } }
        }
    }

    private func inviteMessage(_ h: Household) -> String {
        let base = Bundle.main.object(forInfoDictionaryKey: "InviteURL") as? String ?? "https://nanobuo.github.io/myFifty/invito/"
        return "Unisciti alla casa \"\(h.name)\" su myFifty per dividere le spese! Apri questo link: \(base)?c=\(h.inviteCode)\n(oppure inserisci il codice \(h.inviteCode) nell'app)"
    }

    private func spaced(_ code: String) -> String {
        code.count == 8 ? String(code.prefix(4)) + " " + String(code.suffix(4)) : code
    }

    private func action(_ symbol: String, _ title: String, _ subtitle: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: symbol) }
    }
}

private struct ImportPreviewView: View {
    @Environment(AppModel.self) private var model
    let result: ImportExport.ImportResult
    let close: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Nuovi", value: "\(result.newCount)")
                    LabeledContent("Da aggiornare", value: "\(result.updatedCount)")
                    if !result.newCategories.isEmpty {
                        LabeledContent("Nuove categorie", value: result.newCategories.map(\.name).joined(separator: ", "))
                    }
                }
                if !result.skipped.isEmpty {
                    Section("Scartati (\(result.skipped.count))") {
                        ForEach(Array(result.skipped.prefix(50).enumerated()), id: \.offset) { item in
                            Text(item.element).font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("Importare i movimenti?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla", action: close) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Importa") { Task { await model.applyImport(result); close() } }.disabled(result.toWrite.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
