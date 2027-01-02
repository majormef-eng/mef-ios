import SwiftUI

enum SelectionOptions {
    static let moods = [("energy","Бодрое"), ("happy","Весёлое"), ("calm","Спокойное"), ("sad","Грустное")]
    static let activity = [("wake","Просыпаюсь"),("road","В дороге"),("work","Работаю"),("sport","Тренируюсь"),("rest","Отдыхаю"),("sleep","Засыпаю")]
    static let languages = [("ru","Русский"),("kk","Казахский"),("foreign","Иностранный"),("instrumental","Без слов")]
    static let periods = [("today","Сегодня"),("month","30 дней"),("year","Год"),("all","Всё время"),("custom","Выбрать даты")]
    static let categories = [("recent","Новинки"),("repeat","На повторе"),("rap","Рэп и хип-хоп"),("rock","Рок"),("alt","Альтернатива"),("pop","Поп"),("dance","Танцевальное"),("jazz","Джаз"),("classical","Классика"),("ambient","Эмбиент")] + moods + languages
}

struct ChoiceStrip: View {
    let items: [(String,String)]
    @Binding var value: String
    var deselect = false
    var side: CGFloat = Look.side
    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(items, id: \.0) { item in
                        Button { value = value == item.0 && deselect ? "" : item.0 } label: {
                            Text(said(item.1)).font(.medium(14)).lineLimit(1).padding(.horizontal, 15).frame(height: 38).chip(value == item.0)
                        }.buttonStyle(Press()).id(item.0).accessibilityAddTraits(value == item.0 ? .isSelected : [])
                    }
                }.padding(.horizontal,side).padding(.vertical,3)
            }.onAppear { reader.scrollTo(value, anchor: .center) }
            .onChange(of: value) { withAnimation(.smooth(duration: 0.23)) { reader.scrollTo(value, anchor: .center) } }
        }
    }
}

struct WaveSettings: View {
    @Bindable private var store = Store.shared
    @State private var style = Store.shared.style
    @State private var styles: [String] = []
    @Environment(\.dismiss) private var dismiss
    private let choices = [("balanced","Баланс","equal",0x9274EF),("familiar","Знакомое","heart",0xF02D65),("fresh","Незнакомое","comet",0xF0AB25),("popular","Популярное","bolt",0x3ED894)]
    private let colors = [(0xFFCC23,0xFF482F),(0xE2FF15,0x30D759),(0x26F6A3,0x06A9EA),(0x3187FF,0x6620DF)]
    private func title(_ text: String) -> some View {
        Text(text).font(.semi(14)).foregroundStyle(Look.soft).padding(.horizontal,Look.side).padding(.top,14)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let active = choices.first(where: { $0.0 == store.discovery }) {
                        Text(said(active.1)).font(.hero(32)).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth:.infinity,alignment:.leading).padding(20)
                            .background(LinearGradient(colors:[Color(hex:active.3).opacity(0.32),.white.opacity(0.04)],startPoint:.leading,endPoint:.trailing),in:.rect(cornerRadius:24)).padding(.horizontal,Look.side)
                    }
                    title(tr("По занятию"))
                    ChoiceStrip(items: SelectionOptions.activity, value: $store.activity, deselect: true)
                    title(tr("По характеру"))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 9)],spacing: 9) {
                        ForEach(choices,id:\.0) { item in
                            let on = item.0 == store.discovery
                            Button { store.discovery = item.0 } label: {
                                HStack(spacing: 4) {
                                    Image(uiImage: UIImage(named: item.2 + ".png") ?? UIImage()).resizable().scaledToFit().frame(width: 41,height: 41)
                                    Text(said(item.1)).font(.semi(14)).lineLimit(1).minimumScaleFactor(0.72)
                                }.padding(.horizontal,4).frame(maxWidth:.infinity).frame(height:76)
                                .background(LinearGradient(colors:[Color(hex:item.3).opacity(on ? 0.4:0.13),.white.opacity(0.04)], startPoint:.topLeading,endPoint:.bottomTrailing), in:.rect(cornerRadius:18))
                                .overlay { if on { RoundedRectangle(cornerRadius:18).strokeBorder(.white.opacity(0.87),lineWidth:1.5) } }
                            }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }.padding(.horizontal,Look.side)
                    title(tr("По настроению"))
                    HStack(spacing: 5) {
                        ForEach(SelectionOptions.moods.indices,id:\.self) { i in
                            let item = SelectionOptions.moods[i], on = store.mood == item.0
                            Button { store.mood = on ? "" : item.0 } label: {
                                VStack(spacing: 8) {
                                    Circle().fill(LinearGradient(colors:[Color(hex:colors[i].0),Color(hex:colors[i].1)],startPoint:.top,endPoint:.bottom))
                                        .frame(width:47,height:47).overlay { if on { Image(systemName:"checkmark").bold().shadow(radius:3) } }
                                        .padding(3).overlay { if on { Circle().stroke(.white,lineWidth:1.5) } }
                                    Text(said(item.1)).font(.medium(13)).lineLimit(1).minimumScaleFactor(0.75)
                                }.frame(maxWidth:.infinity)
                            }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }.padding(.horizontal,Look.side)
                    title(tr("Жанр"))
                    ChoiceStrip(items: [("pop","Поп"),("rap","Рэп и хип-хоп"),("rock","Рок"),("alt","Альтернатива"),("dance","Танцевальное"),("jazz","Джаз"),("classical","Классика"),("ambient","Эмбиент")], value: $store.waveGenre, deselect: true)
                    title(tr("По языку"))
                    ChoiceStrip(items: SelectionOptions.languages, value: $store.waveLanguage, deselect: true)
                    title(tr("В стиле"))
                    if !styles.isEmpty { ChoiceStrip(items: styles.map { ($0,$0) }, value:$style, deselect:true) }
                    TextField(tr("Артисты через запятую"),text:$style).padding(14).pane(16).padding(.horizontal,Look.side)
                    Button(tr("Сбросить")) {
                        store.activity = ""; store.discovery = "balanced"; store.mood = ""; store.waveLanguage = ""; store.waveGenre = ""; style = ""
                    }.foregroundStyle(Look.soft).padding(9)
                    Button { keep(); Player.shared.playWave() } label: {
                        Label(tr("Собрать новую волну"),systemImage:"waveform").font(.semi(16)).foregroundStyle(.black)
                            .frame(maxWidth:.infinity).frame(height:50).background(store.accent,in:.capsule)
                    }.buttonStyle(Press()).padding(.horizontal,Look.side).padding(.bottom,14)
                }
            }.containerBackground(.clear, for:.navigation)
            .task { if let o = try? await API.shared.get("wave/styles") { styles = o.list.map { $0["id"].str } } }
            .navigationTitle(tr("Настроить Мою волну")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button(tr("Готово"),action:keep) } }
        }
    }
    private func keep() { store.style = String(style.trimmingCharacters(in:.whitespacesAndNewlines).prefix(100)); dismiss() }
}

struct ListeningHistory: View {
    private struct Day: Identifiable { let id: String; var tracks: [Track]; var count: Int }
    @State private var period = "all"
    @State private var start = Calendar.current.date(byAdding:.day, value:-29,to:Date()) ?? Date()
    @State private var end = Date()
    @State private var days: [Day] = []
    @State private var next = ""
    @State private var pending = false
    @State private var failed = ""
    @State private var generation = 0
    private static var formatter: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.calendar = Calendar(identifier:.gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }
    private var key: String { period + Self.formatter.string(from:start) + Self.formatter.string(from:end) }
    private func dayName(_ value: String) -> String {
        guard let day = Self.formatter.date(from:value) else { return value }
        if Calendar.current.isDateInToday(day) { return tr("Сегодня") }
        if Calendar.current.isDateInYesterday(day) { return tr("Вчера") }
        return day.formatted(.dateTime.day().month(.wide).year())
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading, spacing: 0) {
                ChoiceStrip(items: SelectionOptions.periods, value:$period).padding(.top,8)
                if period == "custom" {
                    VStack {
                        DatePicker(tr("С даты"), selection:$start, in: ...end, displayedComponents:.date)
                        DatePicker(tr("По дату"), selection:$end, in:start...Date(), displayedComponents:.date)
                    }.padding(.horizontal,Look.side).padding(.top,12)
                }
                ForEach(days) { day in
                    HStack {
                        Text(dayName(day.id)).font(.bold(21))
                        Spacer()
                        Text(plural(day.count,"прослушивание","прослушивания","прослушиваний")).font(.body(13)).foregroundStyle(Look.dim)
                    }.padding(.horizontal,Look.side).padding(.top,24).padding(.bottom,9)
                    TrackList(tracks:day.tracks)
                }
                if pending { ProgressView().frame(maxWidth:.infinity).padding(.top,22) }
                else if !failed.isEmpty {
                    Notice(icon:"wifi.slash",title:tr("Не загрузилось"),text:failed) { Task { await load(more: !days.isEmpty) } }
                } else if days.isEmpty { Text(tr("За этот период прослушиваний нет")).foregroundStyle(Look.dim).padding(24) }
                else if !next.isEmpty {
                    Button(tr("Показать ещё")) { Task { await load(more:true) } }.frame(maxWidth:.infinity).padding(24)
                }
            }.padding(.bottom,25)
        }.task(id:key) { await load() }.refreshable { await load() }
        .navigationTitle(tr("История")).navigationBarTitleDisplayMode(.inline)
    }
    private func load(more:Bool = false) async {
        if more && (next.isEmpty || pending) { return }
        generation += 1
        let token = generation, zone = TimeZone.current
        pending = true; failed = ""
        if !more { next = ""; days = [] }
        var query = ["period":period,"zone":zone.identifier,"offset":String(zone.secondsFromGMT()/60)]
        if more { query["before"] = next }
        if period == "custom" { query["from"] = Self.formatter.string(from:start); query["to"] = Self.formatter.string(from:end) }
        defer { if token == generation { pending = false } }
        do {
            let page = try await API.shared.get("me/history/days",query)
            guard token == generation, !Task.isCancelled else { return }
            var rows: [Day] = []
            for json in page["tracks"].list {
                guard let track = Track(json) else { continue }
                let day = json["day"].str
                if rows.last?.id != day { rows.append(Day(id:day, tracks:[], count:0)) }
                rows[rows.count-1].tracks.append(track)
                rows[rows.count-1].count += max(1,json["plays"].int)
            }
            days += rows; next = page["next"].str
        } catch { if token == generation && !Task.isCancelled { failed = error.localizedDescription } }
    }
}

struct QuietItem: Identifiable {
    let kind: String, key: String, label: String
    var id: String { kind + ":" + key }
    var type: String { kind == "track" ? tr("Трек") : kind == "artist" ? tr("Исполнитель") : tr("Плейлист") }
    init(_ o: JSON) { kind = o["kind"].str; key = o["id"].str; label = o["label"].str }
}

extension Store {
    func allowed(_ tracks: [Track], ranked: Bool = false) async throws -> [Track] {
        guard !tracks.isEmpty else { return [] }
        var valid = Set<String>()
        var ordered: [String] = []
        let batchSize = ranked ? 500 : 150
        for i in stride(from:0,to:tracks.count,by:batchSize) {
            let rows = tracks[i..<min(tracks.count,i+batchSize)]
            let o = try await API.shared.post("recommendations/filter",["tracks":rows.map(\.body)])
            let ids = o["ids"].list.map(\.str)
            valid.formUnion(ids)
            if ranked {
                let order = o["orderedIds"].list.map(\.str)
                ordered += order.isEmpty ? ids : order
            }
        }
        if !ranked { return tracks.filter { valid.contains($0.id) } }
        var byId: [String:Track] = [:]
        for track in tracks { byId[track.id] = track }
        return ordered.compactMap { byId.removeValue(forKey:$0) }
    }
    func dislike(_ t:Track) { silence(["kind":"track","track":t.body]) }
    func hideArtist(_ id:String, _ label:String) { silence(["kind":"artist","id":id,"name":label]) }
    func hideList(_ id:String) { silence(["kind":"playlist","id":id]) }
    func silence(_ body:[String:Any], undo:QuietItem? = nil) {
        guard let account = user?.id else { showAuth = true; return }
        attempt {
            let o: JSON
            if let undo { o = try await API.shared.call("DELETE","me/blocks",query:["kind":undo.kind,"id":undo.key]) }
            else { o = try await API.shared.call("PUT","me/blocks",body:body) }
            guard self.user?.id == account else { return }
            self.silenced = o["items"].list.map(QuietItem.init)
            self.blockRevision += 1
            self.say(undo == nil ? tr("Скрыто из рекомендаций") : tr("Блокировка снята"))
            self.mixes = []; self.forYou = []; self.chart = []; self.albums = []
            if undo == nil { await Player.shared.refineQueue() }
            await self.loadHome()
        }
    }
}

struct QuietList: View {
    private let store = Store.shared
    @State private var busy = true
    @State private var errorText = ""
    var body: some View {
        List {
            Section {
                if busy { ProgressView() }
                else if !errorText.isEmpty { Text(errorText) }
                else if store.silenced.isEmpty { Text(tr("Список пуст")).foregroundStyle(Look.soft) }
                ForEach(store.silenced) { row in
                    HStack {
                        VStack(alignment:.leading) { Text(row.label).lineLimit(2); Text(row.type).font(.caption).foregroundStyle(Look.dim) }
                        Spacer()
                        Button(tr("Вернуть")) { store.silence([:],undo:row) }.buttonStyle(.bordered)
                    }
                }
            } footer: { Text(tr("Скрытые треки, исполнители и песни из заблокированных плейлистов не попадут в рекомендации. Их можно включить вручную.")) }
        }.navigationTitle(tr("Чёрный список")).navigationBarTitleDisplayMode(.inline)
        .task {
            let revision = store.blockRevision
            do {
                let page = try await API.shared.get("me/blocks")
                if revision == store.blockRevision { store.silenced = page["items"].list.map(QuietItem.init) }
            } catch { errorText = error.localizedDescription }
            busy = false
        }
    }
}
