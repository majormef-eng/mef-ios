import SwiftUI
import AuthenticationServices

/// First launch: the same living shader scenes as on Android; a swipe turns one into the next.
struct Onboarding: View {
    private struct Slide { let tag: String, title: String, text: String }
    private let slides = [
        Slide(tag: "MEF Music", title: "Вся музыка.\nБез рекламы.", text: "YouTube Music и SoundCloud в одном плеере."),
        Slide(tag: "Моя волна", title: "Бесконечная\nи твоя", text: "Подстраивается под вкус."),
        Slide(tag: "Тексты", title: "Каждое слово\nвовремя", text: "Подсветка точно по голосу."),
        Slide(tag: "Без интернета", title: "Музыка всегда\nс тобой", text: "Скачивай и слушай офлайн."),
        Slide(tag: "Твой стиль", title: "Цвет и вид\nволны", text: "Настрой под себя."),
        Slide(tag: "Поехали", title: "Аккаунт\nmef", text: "Лайки, волна и друзья те же, что на компьютере."),
    ]
    private let store = Store.shared
    @State private var born = Date.now
    @State private var page: Int? = 0
    @State private var offset: CGFloat = 0
    @State private var auth: Bool?
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.webAuthenticationSession) private var web
    private var current: Int { page ?? 0 }
    var body: some View {
        ZStack(alignment: .bottom) {
            Look.canvas.ignoresSafeArea()
            TimelineView(.animation(minimumInterval: 1 / 60, paused: still)) { c in
                Rectangle().fill(.black).colorEffect(ShaderLibrary.intro(.boundingRect, .float(Float(c.date.timeIntervalSince(born))), .float(Float(offset)), .color(store.accent)))
            }.ignoresSafeArea()
            LinearGradient(colors: [.clear, Look.canvas.opacity(0.92)], startPoint: .center, endPoint: .bottom).ignoresSafeArea()
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(slides.indices, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 13) {
                            Text(slides[i].tag).font(.semi(16)).foregroundStyle(store.accent)
                            Text(slides[i].title).font(.hero(34)).foregroundStyle(.white).minimumScaleFactor(0.7)
                            Text(slides[i].text).font(.body(17)).foregroundStyle(.white.opacity(0.78))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.horizontal, 28)
                        .padding(.bottom, i == slides.count - 1 ? 290 : 140)
                        .containerRelativeFrame(.horizontal)
                        .scrollTransition { v, p in v.opacity(1 - abs(p.value)).offset(x: p.value * -90) }
                    }
                }.scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging).scrollPosition(id: $page)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x / max($0.containerSize.width, 1) } action: { _, v in offset = v }
            VStack(spacing: 12) {
                HStack(spacing: 6) {
                    ForEach(slides.indices, id: \.self) { i in Capsule().fill(i == current ? store.accent : .white.opacity(0.3)).frame(width: i == current ? 26 : 7, height: 7) }
                    Spacer()
                }.animation(.spring(duration: 0.35), value: current).padding(.bottom, 8).accessibilityHidden(true)
                if current < slides.count - 1 {
                    wide("Дальше", prominent: true) { withAnimation(.spring(duration: 0.6)) { page = current + 1 } }
                } else {
                    wide("Продолжить с Google", prominent: true) { store.attempt { do { try await store.google(web) } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {} } }
                    wide("Создать аккаунт", prominent: false) { auth = true }
                    wide("Уже есть аккаунт", prominent: false) { auth = false }
                    Button("Позже") { store.onboarded = true }.font(.semi(15)).foregroundStyle(.white.opacity(0.7)).padding(4)
                }
            }.padding(.horizontal, 24).padding(.bottom, 12)
        }
        .sheet(isPresented: Binding(get: { auth != nil }, set: { if !$0 { auth = nil } })) { AuthView(register: auth ?? false) }
    }
    @ViewBuilder private func wide(_ title: String, prominent: Bool, _ run: @escaping () -> Void) -> some View {
        let label = Text(title).font(.semi(17)).frame(maxWidth: .infinity).padding(.vertical, 8)
        if prominent { Button(action: run) { label.foregroundStyle(Look.onAccent) }.buttonStyle(.glassProminent) }
        else { Button(action: run) { label.foregroundStyle(.white) }.buttonStyle(.glass) }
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
                Text(register ? "Аккаунт mef" : "С возвращением").font(.hero(26)).padding(.top, 34).padding(.bottom, 8)
                Picker("Вход или регистрация", selection: $register.animation(.spring(duration: 0.35))) { Text("Вход").tag(false); Text("Регистрация").tag(true) }.pickerStyle(.segmented)
                Button { run { try await store.google(web) } } label: { Text("Продолжить с Google").font(.semi(16)).frame(maxWidth: .infinity).padding(.vertical, 7) }.buttonStyle(.glass)
                Text(register ? "или с почтой" : "или по почте и паролю").font(.body(13)).foregroundStyle(Look.dim)
                if register {
                    field("Имя", $name).textContentType(.name)
                    field("Ник: латиница, цифры, точка и _", $nick).textInputAutocapitalization(.never)
                }
                field(register ? "Почта" : "Почта или ник", $login).keyboardType(.emailAddress).textInputAutocapitalization(.never).textContentType(.username)
                SecureField(register ? "Пароль, от 8 символов" : "Пароль", text: $password).textContentType(register ? .newPassword : .password).font(.body(16)).padding(16).background(Look.raised, in: .rect(cornerRadius: 16))
                if !error.isEmpty { Text(error).font(.body(14)).foregroundStyle(Color(hex: 0xFF8A8A)).multilineTextAlignment(.center) }
                Button {
                    run {
                        if register { try await store.register(email: login, username: nick.lowercased(), password: password, name: name) }
                        else { try await store.login(login, password) }
                    }
                } label: { Group { if busy { ProgressView() } else { Text(register ? "Создать аккаунт" : "Войти").font(.semi(17)).foregroundStyle(Look.onAccent) } }.frame(maxWidth: .infinity).padding(.vertical, 8) }
                    .buttonStyle(.glassProminent).disabled(!ready || busy)
            }.padding(24)
        }
        .foregroundStyle(Look.text).background(Look.surface).presentationDragIndicator(.visible)
    }
    private func field(_ hint: String, _ text: Binding<String>) -> some View {
        TextField(hint, text: text).font(.body(16)).autocorrectionDisabled().padding(16).background(Look.raised, in: .rect(cornerRadius: 16))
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
