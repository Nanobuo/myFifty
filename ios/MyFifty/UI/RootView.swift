import SwiftUI
import MyFiftyCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            switch model.gate {
            case .loading: LoadingView()
            case .notConfigured: NotConfiguredView()
            case .signedOut: AuthView()
            case .noHousehold: HouseholdSetupView(isSheet: false)
            case .ready: MainView()
            }
        }
        .overlay(alignment: .bottom) { ToastView() }
        .task { await model.checkForUpdates(manual: false) }
        .task(id: model.gate == .ready) {
            // chiede una volta il permesso per le notifiche, quando l'app è pronta
            guard model.gate == .ready, !model.isDemo, !UserDefaults.standard.bool(forKey: "asked_notifications") else { return }
            UserDefaults.standard.set(true, forKey: "asked_notifications")
            _ = await Notifications.requestAuthorization()
            Notifications.scheduleBackgroundRefresh()
        }
        .alert("Entrare nella casa?", isPresented: inviteShown) {
            Button("Entra") { Task { await model.acceptInvite() } }
            Button("Annulla", role: .cancel) { model.pendingInvite = nil }
        } message: {
            let c = model.pendingInvite ?? ""
            Text("Hai aperto un invito a una casa su myFifty (codice \(c.prefix(4)) \(c.dropFirst(4))). Vuoi unirti?")
        }
        .alert(updateTitle, isPresented: updateAlertShown) {
            if case .available(let r) = model.update {
                Button("Apri la pagina") { if let u = URL(string: r.pageURL) { openURL(u) }; model.update = .idle }
                Button("Più tardi", role: .cancel) { model.update = .idle }
            } else {
                Button("OK", role: .cancel) { model.update = .idle }
            }
        } message: {
            Text(updateMessage)
        }
    }

    /// L'invito si mostra dopo il login (prima resta in attesa).
    private var inviteShown: Binding<Bool> {
        Binding(
            get: { model.pendingInvite != nil && (model.gate == .ready || model.gate == .noHousehold) },
            set: { if !$0 { model.pendingInvite = nil } }
        )
    }

    private var updateAlertShown: Binding<Bool> {
        Binding(
            get: { switch model.update { case .available, .upToDate, .failed: true; default: false } },
            set: { if !$0 { model.update = .idle } }
        )
    }

    private var updateTitle: String {
        switch model.update {
        case .available(let r): "Nuova versione \(r.version)"
        case .upToDate: "Nessun aggiornamento"
        case .failed: "Aggiornamento non riuscito"
        default: ""
        }
    }

    private var updateMessage: String {
        switch model.update {
        case .available(let r):
            (r.notes.isEmpty ? "" : r.notes.replacingOccurrences(of: "## ", with: "").replacingOccurrences(of: "**", with: "") + "\n\n")
                + "Installata: \(AppModel.appVersion)"
        case .upToDate: "Stai usando l'ultima versione (\(AppModel.appVersion))."
        case .failed(let m): m
        default: ""
        }
    }
}

private struct LoadingView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 16) {
            LogoView(size: 120)
            if let e = model.loadError {
                Text(e).multilineTextAlignment(.center)
                Button("Riprova") { model.retryLoad() }.buttonStyle(.borderedProminent)
                Button("Esci dall'account") { Task { await model.signOut() } }
            } else {
                ProgressView()
            }
        }
        .padding(32)
    }
}

private struct NotConfiguredView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 16) {
            LogoView(size: 120)
            Text("Configurazione non valida").font(.title2.weight(.semibold))
            Text(model.initError ?? "").multilineTextAlignment(.center)
            Text("Controlla i secret SUPABASE_URL e SUPABASE_ANON_KEY (o supabase.properties) e ricompila.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(32)
    }
}

private struct ToastView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Group {
            if let t = model.toast {
                Text(t)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 16).padding(.bottom, 90)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { model.toast = nil }
                    .task(id: t) {
                        try? await Task.sleep(for: .seconds(3.5))
                        if model.toast == t { withAnimation { model.toast = nil } }
                    }
            }
        }
        .animation(.spring(duration: 0.3), value: model.toast)
    }
}
