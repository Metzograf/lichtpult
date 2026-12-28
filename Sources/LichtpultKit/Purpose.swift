import Accelerate
import Foundation

/// Ein Motiv, das man meist nur festhält, um sich kurz etwas zu merken.
public struct Motif: Identifiable, Hashable, Sendable {
    public enum Area: String, CaseIterable, Sendable, Identifiable {
        case car, shopping, home, notes, travel, chance
        public var id: String { rawValue }
        public var title: String {
            switch self { case .car: L("Car"); case .shopping: L("Shopping and parcels"); case .home: L("Home and tech"); case .notes: L("Notes and texts"); case .travel: L("On the go"); case .chance: L("Accidents and forwards") }
        }
    }
    public let id: String
    public let title: String
    public let area: Area
    /// So viele Monate bleibt ein Bild unangetastet, weil es noch als Nachweis dienen könnte.
    public let holdMonths: Int
    /// Von Anfang an eingeschaltet. Aus sind Motive, an denen oft doch Erinnerungen hängen.
    public let standard: Bool
    /// Zusätzlicher Abstand für Motive, die leicht mit Erinnerungen verwechselt werden.
    let extra: Float
    let prompts: [String]
    init(_ id: String, _ title: String, _ area: Area, hold: Int = 1, extra: Float = 0, standard: Bool = true, _ prompts: [String]) {
        self.extra = extra; self.id = id; self.title = title; self.area = area; holdMonths = hold; self.standard = standard; self.prompts = prompts
    }

    // Englische Sätze, weil SigLIP 2 darauf überwiegend trainiert wurde.
    public static let all: [Motif] = [
        .init("mietwagen", L("Rental cars and car damage"), .car, hold: 12, ["a close-up photo of a scratch or dent on a car", "a photo of a car bumper documenting damage", "a photo of a car door and side panel in a rental car parking lot", "a close-up photo of a car wheel rim with scratches"]),
        .init("kennzeichen", L("License plates"), .car, hold: 12, ["a close-up photo of a car license plate", "a photo of the rear of a parked car showing its license plate"]),
        .init("tacho", L("Odometer and fuel gauge"), .car, hold: 12, ["a photo of a car dashboard showing the odometer and fuel gauge", "a close-up photo of a speedometer display"]),
        .init("parkplatz", L("Parking spots"), .car, ["a photo of a parking garage level sign", "a photo of a numbered parking space in a parking garage", "a photo of a parking ticket machine or parking ticket"]),
        .init("autoteile", L("Engine and car parts"), .car, hold: 12, ["a photo of a car engine bay", "a photo of a tire sidewall with size markings", "a photo of a car part or fuse box"]),

        .init("preisschild", L("Price tags and shelves"), .shopping, ["a photo of a price tag in a store", "a photo of products on a supermarket shelf", "a photo of a store shelf with price labels"]),
        .init("produkt", L("Products and packaging"), .shopping, ["a photo of a product package with label", "a close-up photo of an ingredients list on food packaging", "a photo of a bottle label", "a photo of a product box in a store"]),
        .init("paket", L("Parcels and shipping labels"), .shopping, hold: 3, ["a photo of a cardboard shipping box", "a photo of a shipping label with barcode on a parcel", "a photo of a damaged parcel"]),
        .init("beleg", L("Receipts and invoices"), .shopping, hold: 36, ["a photo of a store receipt", "a photo of a printed invoice"]),
        .init("moebel", L("Furniture and goods in stores"), .shopping, ["a photo of furniture on display in a furniture store", "a photo of a lamp or household item for sale in a store"]),
        .init("verkauf", L("Photos for selling things"), .shopping, hold: 6, ["a photo of a used item for sale in an online classified ad", "a photo of clothes laid flat on the floor for selling online", "a photo of a pair of shoes on the floor for sale"]),

        .init("zaehler", L("Meter readings"), .home, hold: 24, ["a close-up photo of an electricity meter", "a photo of a water meter or gas meter reading"]),
        .init("typenschild", L("Type plates and serial numbers"), .home, hold: 24, ["a photo of a serial number label on a device", "a close-up photo of an appliance rating plate", "a photo of a barcode sticker"]),
        .init("technik", L("Cables, routers and ports"), .home, ["a photo of cables plugged into a router", "a photo of electrical wiring in a wall or a fuse box", "a photo of a circuit board", "a photo of the back of a device with ports and cables"]),
        .init("handwerk", L("Repairs and construction"), .home, hold: 36, extra: 0.01, ["a photo of plumbing pipes under a sink", "a photo of a crack or mold or water damage on a wall", "a photo of a construction site inside an apartment", "a photo of screws, tools and spare parts", "a photo of an empty room in an apartment under renovation"]),
        .init("geraet", L("Displays and error messages"), .home, ["a photo of an error message on a screen", "a photo of a thermostat or heating control display", "a photo of a washing machine control panel"]),
        .init("anleitung", L("Manuals"), .home, ["a photo of an assembly instruction manual page", "a photo of a page of an instruction manual with diagrams"]),

        .init("whiteboard", L("Whiteboards and flipcharts"), .notes, hold: 3, ["a photo of a whiteboard with handwriting and diagrams", "a photo of a flipchart with notes", "a photo of sticky notes on a wall"]),
        .init("notiz", L("Handwritten notes"), .notes, hold: 3, ["a photo of a handwritten note on paper", "a photo of a handwritten shopping list"]),
        .init("dokument", L("Letters and forms"), .notes, hold: 36, ["a photo of a printed letter or form on a table", "a photo of a page of printed text"]),
        .init("bildschirm", L("Photos of screens"), .notes, ["a photo of a computer monitor screen taken with a phone", "a photo of a laptop screen showing text", "a photo of a TV screen"]),
        .init("folie", L("Presentation slides"), .notes, hold: 3, ["a photo of a presentation slide projected on a screen", "a photo of a powerpoint slide at a conference talk"]),
        .init("buchseite", L("Book and magazine pages"), .notes, ["a photo of an open book page with text", "a photo of a magazine page", "a photo of a book cover in a bookstore"]),
        .init("rezept", L("Photos of recipes"), .notes, standard: false, ["a photo of a recipe in a cookbook", "a photo of a printed recipe with ingredients and instructions"]),
        .init("code", L("QR codes, Wi-Fi and business cards"), .notes, ["a photo of a QR code", "a photo of a wifi password on a sign", "a photo of a business card"]),

        .init("aushang", L("Notices and opening hours"), .travel, ["a photo of an opening hours sign on a door", "a photo of a notice on a bulletin board", "a photo of an information board with text", "a photo of an advertising poster or flyer"]),
        .init("fahrplan", L("Timetables and site maps"), .travel, ["a photo of a train timetable", "a photo of a departure board at a station or airport", "a photo of a map on a sign", "a photo of a street sign or direction sign"]),
        .init("ticket", L("Tickets and boarding passes"), .travel, hold: 6, standard: false, ["a photo of a boarding pass", "a photo of a paper ticket"]),
        .init("speisekarte", L("Menus"), .travel, ["a photo of a restaurant menu", "a photo of a menu board in a cafe"]),
        .init("schluessel", L("Lockers, room numbers, luggage"), .travel, ["a photo of a hotel room number on a door", "a photo of a locker number or key box", "a photo of a suitcase on the floor"]),
        .init("essen", L("Food and drinks"), .travel, standard: false, ["a photo of a plate of food in a restaurant", "a photo of a drink on a table"]),

        .init("versehen", L("Floor, pocket, by mistake"), .chance, extra: 0.02, ["an accidental photo of the floor", "an accidental photo of the inside of a pocket", "a photo of an empty floor with nothing else", "a photo of a blank wall or ceiling"]),
        .init("meme", L("Memes and quotes"), .chance, ["a funny meme with text", "a greeting image with text and flowers sent in a chat", "an image with a quote text", "a screenshot of a social media post"]),
        .init("grafik", L("Logos, ads and graphics"), .chance, ["a digital advertisement banner", "a logo on a white background", "an infographic or chart"]),
    ]
    public static func named(_ id: String) -> Motif? { all.first { $0.id == id } }

    /// Dagegen muss sich jedes Motiv durchsetzen. Hier stehen Erinnerungen und alles, was nie vorgeschlagen werden soll.
    static let memories = [
        "a photo of a person", "a portrait of a smiling person", "a group photo of friends", "a family photo", "a photo of a baby", "a photo of children playing", "a selfie", "a photo of people from behind", "a photo of a hand holding something", "a wedding photo", "a birthday party with cake", "a christmas tree with presents",
        "a photo of a dog", "a photo of a cat", "a photo of a wild animal", "a photo of a bird", "a photo of a horse",
        "a landscape photo of mountains", "a photo of a beach and the sea", "a photo of a sunset", "a photo of a forest", "a photo of a lake or river", "a photo of a garden with flowers", "a close-up photo of a flower", "a photo of snow in winter", "a photo of the night sky", "a photo of clouds in the sky",
        "a travel photo of a famous landmark", "a photo of a historic building", "a photo of a church", "a photo of a city street", "a city skyline", "a photo of a bridge", "a photo of a house", "a cozy living room", "a photo of a hotel room", "a photo of a swimming pool", "a photo taken from an airplane window",
        "a photo of a classic car at a car show", "a photo of a new car in front of a house", "a scenic road seen from inside a car", "a photo of a motorcycle", "a photo of a bicycle", "a photo of a boat", "a photo of a train", "a photo of an airplane",
        "a concert with stage lights", "a sports event in a stadium", "fireworks", "a museum exhibit", "a painting on a wall", "a sculpture", "a child's drawing", "a handmade craft project", "a homemade cake", "a homemade meal", "a photo of toys", "an old printed family photograph", "a handwritten love letter or greeting card", "an ultrasound image of a baby",
        "a photo of a passport or identity card", "a medical photo of a skin rash or wound", "an x-ray image", "a photo of a medical document or vaccination card", "a certificate or diploma",
    ]
}

/// Die Beschreibungen aller Motive als Vektoren, einmal je Modell berechnet.
public struct PurposeTexts: Sendable {
    let owner: [Int]        // Zeile → Motiv, -1 = Erinnerung
    let matrix: [Float]     // dim × Anzahl, transponiert für das Matrixprodukt
    let dim: Int
    public init(dim: Int, embed: (String) throws -> [Float]) rethrows {
        var o: [Int] = [], rows: [[Float]] = []
        for (n, m) in Motif.all.enumerated() { for p in m.prompts { o.append(n); rows.append(try embed(p)) } }
        for p in Motif.memories { o.append(-1); rows.append(try embed(p)) }
        owner = o; self.dim = dim; matrix = VectorMath.transposed(rows, dim: dim)
    }
}

/// Eine frühere Entscheidung: dieses Bild kam weg oder sollte bleiben.
public struct Lesson: Sendable { public var id: String; public var keep: Bool; public var vector: [Float]; public init(id: String, keep: Bool, vector: [Float]) { self.id = id; self.keep = keep; self.vector = vector } }

/// Zweckfotos, die zusammengehören: derselbe Anlass oder einzelne Bilder eines Motivs aus demselben Jahr.
public struct Occasion: Identifiable, Hashable, Sendable {
    public var motif: String
    public var ids: [String]          // nach Aufnahmezeit
    /// Gesetzt, wenn hier nur Einzelbilder eines Jahres gesammelt sind
    public var year: Int?
    public var id: String { ids[0] + (year == nil ? "" : "#\(motif)") }
}

public struct PurposeResult: Sendable {
    public var occasions: [Occasion] = []
    /// Motiv je vorgeschlagenem Bild
    public var motif: [String: String] = [:]
    /// Passt zum Motiv, ist aber noch zu jung
    public var held: Set<String> = []
    public init() {}
}

public enum Purpose {
    public struct Options: Equatable, Codable, Sendable {
        /// 0 = nur klare Fälle, 1 = auch Grenzfälle
        public var strictness = 0.5
        public var enabled = Set(Motif.all.filter(\.standard).map(\.id))
        public init() {}
        var limit: Float { Float(0.045 - 0.04 * strictness) }
    }
    /// Bilder mit weniger Abstand gehören zu demselben Anlass.
    static let gap: TimeInterval = 600

    /// `pinned`: gerade bearbeitete Bilder, die unabhängig von der Bewertung stehen bleiben.
    public static func find(_ items: [Item], _ vectors: VectorIndex, _ texts: PurposeTexts, lessons: [Lesson] = [], keep: Set<String> = [], pinned: Set<String> = [],
                            _ o: Options = .init(), now: Date = Date()) -> PurposeResult {
        var result = PurposeResult()
        guard vectors.dim == texts.dim, vectors.count > 0 else { return result }
        let candidates = items.filter { i in
            i.kind == .photo && i.state == .analyzed && !i.screenshot && !i.favorite && (i.metrics?.faces ?? 1) == 0 && vectors.row[i.id] != nil && (!keep.contains(i.id) || pinned.contains(i.id))
        }.sorted { ($0.created ?? .distantPast, $0.id) < ($1.created ?? .distantPast, $1.id) }
        let rows = candidates.map { vectors.row[$0.id]! }, k = texts.owner.count
        let scores = vectors.products(rows: rows, transposed: texts.matrix, count: k)
        let used = lessons.filter { $0.vector.count == vectors.dim }
        let echo = used.isEmpty ? [] : vectors.products(rows: rows, transposed: VectorMath.transposed(used.map(\.vector), dim: vectors.dim), count: used.count)

        struct Hit { var item: Item; var motif: Int; var score: Float }
        var hits: [Hit] = []
        for (r, i) in candidates.enumerated() {
            if Task.isCancelled { return result }
            var best: Float = -1, at = 0, memory: Float = -1
            for j in 0..<k { let s = scores[r * k + j]; if texts.owner[j] < 0 { memory = max(memory, s) } else if s > best { best = s; at = texts.owner[j] } }
            let m = Motif.all[at], margin = best - memory
            guard o.enabled.contains(m.id) else { continue }
            if pinned.contains(i.id) { hits.append(.init(item: i, motif: at, score: 1)); continue }
            // Ist eine Erinnerung die bessere Beschreibung, hilft auch kein Lernen: Das Bild wird nicht vorgeschlagen.
            guard margin > 0 else { continue }
            var gone: Float = 0, stays: Float = 0
            for (n, l) in used.enumerated() where l.id != i.id { let s = max(0, echo[r * used.count + n] - 0.8) * 5; if l.keep { stays = max(stays, s) } else { gone = max(gone, s) } }
            // Apples Modell für Gebrauchsfotos urteilt unabhängig von SigLIP und dient als zweites Indiz.
            let score = margin - m.extra + (i.metrics?.utility == true ? 0.01 : 0) + 0.04 * (gone - stays)
            guard score > o.limit - 0.02 else { continue }
            hits.append(.init(item: i, motif: at, score: score))
        }

        // Zeitlich zusammenhängende Treffer eines Bereichs. Schwache Treffer zählen nur neben mindestens zwei klaren.
        var open: [Motif.Area: [Hit]] = [:], stacks: [[Hit]] = [], singles: [Hit] = []
        func close(_ h: [Hit]) {
            let strong = h.filter { $0.score > o.limit }
            guard !strong.isEmpty else { return }
            if strong.count >= 2 { stacks.append(h) } else { singles += strong }
        }
        for h in hits {
            let a = Motif.all[h.motif].area
            let hold = Calendar.current.date(byAdding: .month, value: -Motif.all[h.motif].holdMonths, to: now)!
            guard let t = h.item.created, t < hold else { if h.score > o.limit { result.held.insert(h.item.id) }; continue }
            if let last = open[a]?.last?.item.created, t.timeIntervalSince(last) > gap { close(open[a]!); open[a] = [] }
            open[a, default: []].append(h)
        }
        for h in open.values { close(h) }

        for s in stacks {
            var n: [Int: Int] = [:]; for h in s { n[h.motif, default: 0] += 1 }
            let main = n.max { ($0.value, -$0.key) < ($1.value, -$1.key) }!.key
            result.occasions.append(.init(motif: Motif.all[main].id, ids: s.map(\.item.id)))
            for h in s { result.motif[h.item.id] = Motif.all[main].id }
        }
        var byYear: [String: Occasion] = [:]
        for h in singles.sorted(by: { ($0.item.created!, $0.item.id) < ($1.item.created!, $1.item.id) }) {
            let y = Calendar.current.component(.year, from: h.item.created!), m = Motif.all[h.motif].id
            byYear["\(y) \(m)", default: .init(motif: m, ids: [], year: y)].ids.append(h.item.id); result.motif[h.item.id] = m
        }
        // Echte Anlässe zuerst, die größten oben. Danach die Einzelbilder, neueste Jahre zuerst.
        result.occasions.sort { ($0.ids.count, $0.id) > ($1.ids.count, $1.id) }
        result.occasions += byYear.values.sorted { ($0.year!, $0.ids.count, $0.motif) > ($1.year!, $1.ids.count, $1.motif) }
        return result
    }
}
