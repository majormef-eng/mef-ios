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

private struct WaveFlow: Layout {
    private func positions(_ views: Subviews, _ width: CGFloat) -> ([CGPoint],CGFloat) {
        var points=[CGPoint]()
        var x:CGFloat=0, y:CGFloat=0, height:CGFloat=0
        for view in views {
            let size=view.sizeThatFits(.unspecified)
            if x>0 && x+size.width>width { x=0; y+=height+7; height=0 }
            points.append(CGPoint(x:x,y:y))
            x+=size.width+7
            height=max(height,size.height)
        }
        return (points,y+height)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w=proposal.width ?? 320
        return CGSize(width:w,height:positions(subviews,w).1)
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        for (view,point) in zip(subviews,positions(subviews,bounds.width).0) {
            view.place(at:CGPoint(x:bounds.minX+point.x,y:bounds.minY+point.y),anchor:.topLeading,proposal:.unspecified)
        }
    }
}

private struct WaveThreads: Shape {
    var lift:CGFloat
    var animatableData:CGFloat { get { lift } set { lift=newValue } }
    func path(in rect:CGRect) -> Path {
        var p=Path()
        let w=rect.width,h=rect.height
        for k in 0...21 {
            let t=CGFloat(k)/21
            p.move(to:CGPoint(x:w*0.28,y:h*1.14))
            let a=CGPoint(x:w*0.61,y:h*(0.90-t*0.72-lift))
            let b=CGPoint(x:w*0.67,y:h*(0.04+t*1.22+lift))
            p.addCurve(to:CGPoint(x:w*1.12,y:h*(0.08-t*0.29)),control1:a,control2:b)
        }
        return p
    }
}

struct WaveSettings: View {
    @Bindable private var store = Store.shared
    @State private var style = Store.shared.style
    @State private var styles: [String] = []
    @State private var building = false
    @State private var ripple = Date.distantPast
    private var filters: [String] { [store.discovery, store.activity, store.mood, store.waveGenre, store.waveLanguage, style] }
    @Environment(\.dismiss) private var dismiss
    private let choices = [("balanced","Баланс","equal",0x9274EF),("familiar","Знакомое","heart",0xF02D65),("fresh","Незнакомое","comet",0xF0AB25),("popular","Популярное","bolt",0x3ED894)]
    private let colors = [(0xFFCC23,0xFF482F),(0xE2FF15,0x30D759),(0x26F6A3,0x06A9EA),(0x3187FF,0x6620DF)]
    private func title(_ text: String) -> some View {
        Text(text).font(.bold(17)).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,Look.side).padding(.top,12)
    }
    private func tags(_ items:[(String,String)],_ value:Binding<String>) -> some View {
        WaveFlow {
            ForEach(items,id: \.0) { item in
                Button { value.wrappedValue = value.wrappedValue == item.0 ? "" : item.0 } label: {
                    Text(said(item.1)).font(.medium(14)).padding(.horizontal,14).frame(height:38).chip(value.wrappedValue==item.0)
                }.buttonStyle(Press()).accessibilityAddTraits(value.wrappedValue==item.0 ? .isSelected : [])
            }
        }.padding(.horizontal,Look.side)
    }
    private var summary:String {
        let keys=[store.activity,store.mood,store.waveGenre,store.waveLanguage]
        let options=SelectionOptions.activity + SelectionOptions.categories
        var names=keys.compactMap { key in options.first { $0.0==key }.map { said($0.1) } }
        if !style.isEmpty { names.append(style) }
        if !names.isEmpty { return names.joined(separator:" · ") }
        let hints=["fresh":"Больше новых исполнителей","popular":"Хиты и новые релизы","familiar":"Больше любимых треков"]
        return said(hints[store.discovery] ?? "Любимое и новые открытия")
    }
    private func suggest() {
        let options=[("road","energy","rock"),("work","calm","jazz"),("sport","energy","dance"),("rest","happy","pop"),("sleep","calm","ambient"),("wake","happy","alt")]
        if let pick=options.filter({$0.0 != store.activity}).randomElement() {
            store.activity=pick.0
            store.mood=pick.1
            store.waveGenre=pick.2
        }
    }
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var banner:some View {
        let active=choices.first { $0.0==store.discovery } ?? choices[0]
        let accent=Color(hex:active.3)
        let heights: [String: CGFloat] = ["energy":0.27,"calm":-0.22,"happy":0.14,"sad":-0.12]
        let lift: CGFloat = heights[store.mood] ?? 0
        return HStack(spacing:10) {
            VStack(alignment:.leading,spacing:6) {
                Text(said(active.1)).font(.hero(29)).lineLimit(1).minimumScaleFactor(0.68)
                Text(building ? tr("Собираем волну…") : summary).font(.medium(13)).lineLimit(3).foregroundStyle(.white.opacity(0.9))
                Button(action:suggest) {
                    Text(tr("Подобрать сочетание")).font(.semi(13)).padding(.horizontal,14).frame(minHeight:38).background(.black.opacity(0.28),in:.capsule)
                }.buttonStyle(Press()).padding(.top,4)
            }
            Spacer(minLength:0)
            Button(action: assemble) { {
                Image(systemName: building ? "waveform" : "play.fill").font(.system(size:21)).foregroundStyle(.black).frame(width:50,height:50).background(.white,in:.circle)
            }.buttonStyle(Press()).disabled(building).accessibilityLabel(tr("Включить волну"))
        }.foregroundStyle(.white).padding(18)
        .background {
            ZStack {
                Color(hex:0x151322)
                LinearGradient(colors:[accent.opacity(0.27),accent.opacity(0.6)],startPoint:.leading,endPoint:.trailing)
                WaveThreads(lift:lift).stroke(LinearGradient(colors:[.clear,.clear,.white.opacity(0.48),accent],startPoint:.leading,endPoint:.trailing),lineWidth:0.9)
                TimelineView(.animation(paused: reduced)) { context in
                    let age = max(0, context.date.timeIntervalSince(ripple))
                    let phase = building ? age.truncatingRemainder(dividingBy: 0.92)/0.92 : min(1, age/0.72)
                    GeometryReader { box in
                        let crest = WaveThreads(lift:lift)
                        crest.trim(from:max(0,phase - 0.24),to:phase)
                            .stroke(.white.opacity(building ? 0.76 : 0.76*(1-phase)),lineWidth:1.3)
                            .frame(width:box.size.width,height:box.size.height)
                    }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }.clipShape(.rect(cornerRadius:24)).overlay { RoundedRectangle(cornerRadius:24).strokeBorder(.white.opacity(0.12)) }
        .animation(reduced ? nil : .smooth(duration:0.32),value:store.discovery)
        .animation(reduced ? nil : .smooth(duration:0.32),value:store.mood)
        .padding(.horizontal,Look.side)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    banner
                    title(tr("По занятию"))
                    tags(SelectionOptions.activity,$store.activity)
                    title(tr("По характеру"))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 9)],spacing: 9) {
                        ForEach(choices,id:\.0) { item in
                            let on = item.0 == store.discovery
                            Button { store.discovery = item.0 } label: {
                                VStack(spacing: 4) {
                                    Image("Wave" + item.2.capitalized).resizable().scaledToFit().frame(width: 55,height: 55)
                                    Text(said(item.1)).font(.semi(14)).lineLimit(1).minimumScaleFactor(0.72)
                                }.padding(.horizontal,4).frame(maxWidth:.infinity).frame(height:100)
                                .background(LinearGradient(colors:[Color(hex:item.3).opacity(on ? 0.50:0.23),.white.opacity(0.04)], startPoint:.topLeading,endPoint:.bottomTrailing), in:.rect(cornerRadius:18))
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
                    tags([("pop","Поп"),("rap","Рэп и хип-хоп"),("rock","Рок"),("alt","Альтернатива"),("dance","Танцевальное"),("jazz","Джаз"),("classical","Классика"),("ambient","Эмбиент")],$store.waveGenre)
                    title(tr("По языку"))
                    tags(SelectionOptions.languages,$store.waveLanguage)
                    title(tr("В стиле"))
                    if !styles.isEmpty { ChoiceStrip(items: styles.map { ($0,$0) }, value:$style, deselect:true) }
                    TextField(tr("Артисты через запятую"),text:$style).padding(14).pane(16).padding(.horizontal,Look.side)
                    Button(tr("Сбросить")) {
                        store.activity = ""; store.discovery = "balanced"; store.mood = ""; store.waveLanguage = ""; store.waveGenre = ""; style = ""
                    }.foregroundStyle(Look.soft).padding(9)
                    Button(action: assemble) { {
                        Label(tr("Собрать новую волну"),systemImage:"waveform").font(.semi(16)).foregroundStyle(.black)
                            .frame(maxWidth:.infinity).frame(height:50).background(store.accent,in:.capsule)
                    }.buttonStyle(Press()).padding(.horizontal,Look.side).padding(.bottom,14)
                }
            }.containerBackground(.clear, for:.navigation)
            .task { if let o = try? await API.shared.get("wave/styles") { styles = o.list.map { $0["id"].str } } }
            .navigationTitle(tr("Моя волна")).navigationBarTitleDisplayMode(.inline)
            .onChange(of:filters) { ripple=Date() }
            .onDisappear { store.style = String(style.trimmingCharacters(in:.whitespacesAndNewlines).prefix(100)) }
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button(tr("Готово"),action:keep) } }
        }
    }
    private func assemble() {
        guard !building else { return }
        building = true
        ripple = Date()
        store.style = String(style.trimmingCharacters(in:.whitespacesAndNewlines).prefix(100))
        Player.shared.playWave(onReady: { dismiss() }, onFinish: { building = false })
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
