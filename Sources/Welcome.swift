import SwiftUI
import AuthenticationServices

/// First launch: a wall of the covers people listen to right now, and one decision under it.
struct Onboarding: View {
    private let store = Store.shared
    @State private var auth: Bool?
    @State private var shown = false
    @Environment(\.webAuthenticationSession) private var web
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            Wall(covers: store.chart.map(\.cover)).ignoresSafeArea().opacity(store.chart.isEmpty ? 0 : 1).animation(.easeOut(duration: 1), value: store.chart.isEmpty)
            LinearGradient(stops: [.init(color: .black.opacity(0.15), location: 0), .init(color: .black.opacity(0.35), location: 0.35), .init(color: .black, location: 0.66)], startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 0) {
                Text("Вся музыка.\nБез рекламы.").font(.hero(42)).tracking(-1.3).foregroundStyle(.white)
                Text("YouTube Music и SoundCloud в одном плеере. Лайки, плейлисты и друзья общие с компьютером.").font(.body(17)).lineSpacing(2).foregroundStyle(Look.soft).padding(.top, 12).padding(.bottom, 28)
                VStack(spacing: 10) {
                    wide("Продолжить с Google", main: true) { store.attempt { do { try await store.google(web) } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {} } }
                    HStack(spacing: 10) {
                        wide("Создать аккаунт", main: false) { auth = true }
                        wide("Войти", main: false) { auth = false }
                    }
                    Button { store.onboarded = true } label: { Text("Слушать без аккаунта").font(.medium(15)).foregroundStyle(Look.soft).padding(.vertical, 10).padding(.horizontal, 20).contentShape(.rect) }.buttonStyle(Press())
                }
            }.padding(.horizontal, 24).padding(.bottom, 4).opacity(shown ? 1 : 0).offset(y: shown ? 0 : 24)
        }
        .onAppear { withAnimation(.smooth(duration: 0.8).delay(0.5)) { shown = true } }
        .sheet(isPresented: Binding(get: { auth != nil }, set: { if !$0 { auth = nil } })) { AuthView(register: auth ?? false).presentationDetents([.tall]).sheetBack() }
    }
    private func wide(_ title: String, main: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Text(title).font(.semi(17)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(main ? .black : .white).frame(maxWidth: .infinity).frame(height: 52).background(main ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.16)), in: .capsule).contentShape(.capsule) }.buttonStyle(Press())
    }
}

/// Four columns of covers glide past each other, up and down, without an end.
private struct Wall: View {
    let covers: [String]
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        GeometryReader { g in
            let side = g.size.width * 0.36, step = side + 10, rows = 6
            HStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { c in
                    let up = c % 2 == 0, long = CGFloat(rows) * step
                    VStack(spacing: 10) {
                        // the same six twice: when the first six are gone the column begins again unseen
                        ForEach(0..<rows * 2, id: \.self) { r in
                            Cover(url: covers.isEmpty ? "" : covers[(c * rows + r % rows) % covers.count], size: 300, corner: 10).frame(width: side, height: side)
                        }
                    }.fixedSize().offset(y: up == on ? -long : 0).animation(still ? nil : .linear(duration: 60 + Double(c) * 9).repeatForever(autoreverses: false), value: on)
                }
            }.fixedSize().frame(width: g.size.width, height: g.size.height, alignment: .top).rotationEffect(.degrees(-9)).offset(y: -side * 0.9)
        }.allowsHitTesting(false).accessibilityHidden(true)
            // only when everything has its size: otherwise the endless motion would take the sizes along
            .task { try? await Task.sleep(for: .milliseconds(400)); on = true }
    }
}

struct AuthView: View {
    @State var register = false
    @State private var login = ""
    @State private var nick = ""
    @State private var name = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var web
    private let store = Store.shared
    private var ready: Bool { register ? login.contains("@") && nick.count >= 3 && password.count >= 8 : !login.isEmpty && !password.isEmpty }
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text(register ? "Новый аккаунт" : "С возвращением").font(.hero(30)).tracking(-0.8).padding(.top, 34).padding(.bottom, 8)
                Picker("Вход или регистрация", selection: $register.animation(.spring(duration: 0.35))) { Text("Вход").tag(false); Text("Регистрация").tag(true) }.pickerStyle(.segmented)
                Button { run { try await store.google(web) } } label: { Text("Продолжить с Google").font(.semi(16)).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 9) }.soft()
                Text(register ? "или с почтой" : "или по почте и паролю").font(.body(13)).foregroundStyle(Look.dim)
                if register {
                    field("Имя", $name).textContentType(.name)
                    field("Ник: латиница, цифры, точка и _", $nick).textInputAutocapitalization(.never)
                }
                field(register ? "Почта" : "Почта или ник", $login).keyboardType(.emailAddress).textInputAutocapitalization(.never).textContentType(.username)
                SecureField(register ? "Пароль, от 8 символов" : "Пароль", text: $password).textContentType(register ? .newPassword : .password).font(.body(16)).padding(.horizontal, 16).frame(height: 52).pane(12)
                if !error.isEmpty { Text(error).font(.body(14)).foregroundStyle(Color(hex: 0xFF8A8A)).multilineTextAlignment(.center) }
                Button {
                    run {
                        if register { try await store.register(email: login, username: nick.lowercased(), password: password, name: name) }
                        else { try await store.login(login, password) }
                    }
                } label: { Group { if busy { ProgressView() } else { Text(register ? "Создать аккаунт" : "Войти").font(.semi(17)).foregroundStyle(Look.onAccent) } }.frame(maxWidth: .infinity).padding(.vertical, 8) }
                    .main().disabled(!ready || busy)
            }.padding(24)
        }
        .foregroundStyle(Look.text).presentationDragIndicator(.visible).toasts()
    }
    private func field(_ hint: String, _ text: Binding<String>) -> some View {
        TextField(hint, text: text).font(.body(16)).autocorrectionDisabled().padding(.horizontal, 16).frame(height: 52).pane(12)
    }
    private func run(_ work: @escaping () async throws -> Void) {
        busy = true; error = ""
        Task {
            defer { busy = false }
            do { try await work(); dismiss() }
            catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {}
            catch { self.error = error.localizedDescription }
        }
    }
}
