import SwiftUI

struct AuthView: View {
    @Environment(AppModel.self) private var model
    @State private var register = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""

    private var emailOK: Bool { email.contains("@") && email.contains(".") }
    private var canSubmit: Bool { emailOK && password.count >= 6 && (!register || !name.trimmingCharacters(in: .whitespaces).isEmpty) && !model.busy }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                LogoView(size: 150).padding(.top, 32)
                Text("myFifty").font(.largeTitle.weight(.semibold))
                Text("Le spese di casa, divise in modo semplice.").foregroundStyle(.secondary)

                Picker("", selection: $register) {
                    Text("Accedi").tag(false)
                    Text("Registrati").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.top, 8)

                VStack(spacing: 12) {
                    if register {
                        field("Il tuo nome", text: $name, hint: "È il nome che vedranno gli altri membri")
                            .textContentType(.name)
                    }
                    field("Email", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    VStack(alignment: .leading, spacing: 4) {
                        SecureField("Password", text: $password)
                            .textContentType(register ? .newPassword : .password)
                            .padding(14)
                            .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
                        if register { Text("Almeno 6 caratteri").font(.caption).foregroundStyle(.secondary) }
                    }
                }

                Button {
                    Task {
                        if register { await model.signUp(name: name, email: email, password: password) }
                        else { await model.signIn(email: email, password: password) }
                    }
                } label: {
                    Group {
                        if model.busy { ProgressView() } else { Text(register ? "Crea account" : "Accedi") }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSubmit)

                if !register {
                    Button("Password dimenticata?") { Task { await model.resetPassword(email: email) } }
                        .disabled(!emailOK || model.busy)
                }
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func field(_ title: String, text: Binding<String>, hint: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(title, text: text)
                .padding(14)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
            if let hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

/// Crea una nuova casa o entra con un codice invito.
struct HouseholdSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let isSheet: Bool
    @State private var name = ""
    @State private var code = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !isSheet {
                        LogoView(size: 110)
                        Text("Configura la tua casa").font(.title2.weight(.semibold))
                        Text("Crea una casa e condividi il codice invito con chi vive con te, oppure inserisci il codice che ti hanno mandato.")
                            .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    }
                    CardView(title: "Crea una nuova casa") {
                        TextField("Nome (es. Casa Via Roma)", text: $name)
                            .padding(12).background(Color.appBackground, in: RoundedRectangle(cornerRadius: 10))
                        Button {
                            Task { if await model.createHousehold(name: name), isSheet { dismiss() } }
                        } label: { Text("Crea casa").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent)
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || model.busy)
                    }
                    CardView(title: "Entra con un codice invito") {
                        TextField("Codice di 8 caratteri", text: $code)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.system(.body, design: .monospaced))
                            .padding(12).background(Color.appBackground, in: RoundedRectangle(cornerRadius: 10))
                            .onChange(of: code) { _, v in
                                let clean = String(v.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(8))
                                if clean != v { code = clean }
                            }
                        Button {
                            Task { if await model.joinHousehold(code: code), isSheet { dismiss() } }
                        } label: { Text("Entra").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered)
                            .disabled(code.count != 8 || model.busy)
                    }
                }
                .padding(20)
            }
            .background(Color.appBackground)
            .navigationTitle(isSheet ? "Aggiungi una casa" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isSheet {
                    ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } }
                } else {
                    ToolbarItem(placement: .topBarTrailing) { Button("Esci") { Task { await model.signOut() } } }
                }
            }
        }
    }
}
