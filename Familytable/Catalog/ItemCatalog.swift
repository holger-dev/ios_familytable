import Foundation

/// Ein Artikel aus dem eingebauten Katalog.
struct CatalogItem: Hashable, Sendable, Identifiable {
    var id: String { name }
    let name: String
    let emoji: String
    let category: ItemCategory
    let aliases: [String]
    /// Häufige Einheit, z. B. „l“ bei Milch (für Vorschläge mit Menge).
    let unit: String?
}

/// Eingebauter deutscher Artikelkatalog mit Symbolen und Abteilungen.
/// Eigene Zusammenstellung; Zeilenformat: abteilung;emoji;Name;synonym,synonym;einheit
enum ItemCatalog {
    static let items: [CatalogItem] = raw
        .split(separator: "\n")
        .compactMap { line -> CatalogItem? in
            let parts = line.split(separator: ";", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 3, let cat = ItemCategory(rawValue: parts[0]) else { return nil }
            let aliases = parts.count > 3 ? parts[3].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } : []
            let unit = parts.count > 4 && !parts[4].isEmpty ? parts[4] : nil
            return CatalogItem(name: parts[2], emoji: parts[1], category: cat, aliases: aliases, unit: unit)
        }

    private static let index: [String: CatalogItem] = {
        var map: [String: CatalogItem] = [:]
        for item in items {
            map[normalize(item.name)] = map[normalize(item.name)] ?? item
            for a in item.aliases where !a.isEmpty { map[normalize(a)] = map[normalize(a)] ?? item }
        }
        return map
    }()

    /// Kleinbuchstaben, ohne Akzente, ß → ss, ohne doppelte Leerzeichen.
    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "de_DE"))
            .replacingOccurrences(of: "ß", with: "ss")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// Passender Katalogeintrag für einen frei eingegebenen Namen
    /// („Milch“, „Bio-Milch“, „frische Vollmilch“ → Milch).
    static func match(_ name: String) -> CatalogItem? {
        let n = normalize(name)
        guard !n.isEmpty else { return nil }
        if let hit = index[n] { return hit }
        // Einzahl/Mehrzahl grob: „Tomaten“ ↔ „Tomate“, „Äpfel“ ↔ „Apfel“
        for suffix in ["n", "en", "e", "s"] where n.hasSuffix(suffix) {
            if let hit = index[String(n.dropLast(suffix.count))] { return hit }
        }
        // Letztes Wort bzw. Wortende: „Bio-Milch“, „Vollkornbrot“
        let words = n.split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init)
        if let last = words.last, words.count > 1, let hit = index[last] { return hit }
        let candidates = index.keys.filter { $0.count >= 4 && n.hasSuffix($0) }
        if let best = candidates.max(by: { $0.count < $1.count }) { return index[best] }
        return nil
    }

    /// Katalogeinträge, die zu einer Eingabe passen: Anfang des Namens vor Wortanfang vor „enthält“.
    static func search(_ query: String, limit: Int = 24) -> [CatalogItem] {
        let q = normalize(query)
        guard !q.isEmpty else { return [] }
        var scored: [(CatalogItem, Int)] = []
        for item in items {
            let names = [item.name] + item.aliases
            var best = 0
            for name in names {
                let n = normalize(name)
                if n == q { best = max(best, 100) }
                else if n.hasPrefix(q) { best = max(best, 80 - min(n.count - q.count, 20)) }
                else if n.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { best = max(best, 50) }
                else if q.count >= 3 && n.contains(q) { best = max(best, 30) }
            }
            if best > 0 { scored.append((item, best)) }
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name < $1.0.name }.prefix(limit).map(\.0)
    }

    private static let raw = """
    produce;🍎;Äpfel;apfel
    produce;🍌;Bananen;banane
    produce;🍐;Birnen;birne
    produce;🍊;Orangen;orange,apfelsinen
    produce;🍋;Zitronen;zitrone
    produce;🍋‍🟩;Limetten;limette
    produce;🍇;Trauben;weintrauben
    produce;🍓;Erdbeeren;erdbeere
    produce;🫐;Heidelbeeren;blaubeeren
    produce;🍒;Kirschen;kirsche
    produce;🍑;Pfirsiche;pfirsich,nektarinen
    produce;🥝;Kiwis;kiwi
    produce;🍍;Ananas
    produce;🥭;Mango
    produce;🍉;Wassermelone;melone
    produce;🥑;Avocado
    produce;🍅;Tomaten;tomate,cherrytomaten
    produce;🥒;Gurke;salatgurke
    produce;🫑;Paprika
    produce;🥕;Möhren;karotten,möhre,karotte
    produce;🥔;Kartoffeln;kartoffel;kg
    produce;🍠;Süßkartoffeln;süßkartoffel
    produce;🧅;Zwiebeln;zwiebel
    produce;🧄;Knoblauch
    produce;🥬;Salat;kopfsalat,eisbergsalat,blattsalat
    produce;🥗;Rucola
    produce;🥦;Brokkoli;broccoli
    produce;🥬;Blumenkohl
    produce;🥬;Spinat;blattspinat
    produce;🥒;Zucchini
    produce;🍆;Aubergine
    produce;🍄;Champignons;pilze
    produce;🌽;Mais
    produce;🫛;Erbsen
    produce;🫘;Bohnen;grüne bohnen
    produce;🥬;Lauch;porree
    produce;🥬;Kohlrabi
    produce;🥬;Weißkohl;kohl,rotkohl
    produce;🌿;Petersilie
    produce;🌿;Schnittlauch
    produce;🌿;Basilikum
    produce;🫚;Ingwer
    produce;🌶️;Chili;peperoni
    produce;🥬;Sellerie;staudensellerie
    produce;🥥;Kokosnuss
    bakery;🍞;Brot;vollkornbrot,mischbrot
    bakery;🥖;Baguette
    bakery;🥐;Croissants;croissant
    bakery;🥯;Brötchen;semmeln,schrippen
    bakery;🍞;Toast;toastbrot
    bakery;🫓;Wraps;tortillas
    bakery;🥨;Brezeln;brezel
    bakery;🍰;Kuchen
    bakery;🥞;Knäckebrot
    dairy;🥛;Milch;vollmilch,frischmilch;l
    dairy;🥛;Hafermilch;haferdrink,pflanzenmilch;l
    dairy;🧈;Butter
    dairy;🧀;Käse;gouda,emmentaler,käsescheiben
    dairy;🧀;Parmesan
    dairy;🧀;Mozzarella
    dairy;🧀;Feta;schafskäse
    dairy;🧀;Frischkäse
    dairy;🥣;Joghurt;naturjoghurt;g
    dairy;🥣;Quark;magerquark;g
    dairy;🥛;Sahne;schlagsahne;ml
    dairy;🥛;Schmand;saure sahne,creme fraiche
    dairy;🥚;Eier;ei
    dairy;🍮;Pudding
    meat;🥩;Hackfleisch;hack,rinderhack;g
    meat;🍗;Hähnchen;hähnchenbrust,hühnchen,huhn;g
    meat;🥩;Rindfleisch;steak;g
    meat;🥩;Schweinefleisch;schnitzel;g
    meat;🌭;Würstchen;wiener,bratwurst
    meat;🥓;Speck;bacon
    meat;🍖;Aufschnitt;wurst,salami,schinken
    meat;🐟;Fisch;lachs,fischfilet
    meat;🍤;Garnelen;shrimps
    meat;🌱;Tofu
    frozen;🍕;Tiefkühlpizza;pizza
    frozen;🐟;Fischstäbchen
    frozen;🍟;Pommes;pommes frites
    frozen;🥦;TK-Gemüse;tiefkühlgemüse,rahmspinat
    frozen;🍦;Eis;speiseeis,eiscreme
    frozen;🫐;TK-Beeren;tiefkühlbeeren
    pantry;🍝;Nudeln;spaghetti,pasta,penne,fusilli;g
    pantry;🍚;Reis;basmati,jasminreis;g
    pantry;🌾;Mehl;weizenmehl;g
    pantry;🍬;Zucker;g
    pantry;🥫;Tomatensoße;passierte tomaten,tomatensauce,dosentomaten
    pantry;🥫;Kidneybohnen;bohnen dose
    pantry;🥫;Kichererbsen
    pantry;🥣;Linsen;rote linsen
    pantry;🥣;Haferflocken
    pantry;🥣;Müsli;cornflakes
    pantry;🫒;Olivenöl;öl;ml
    pantry;🌻;Sonnenblumenöl;rapsöl;ml
    pantry;🍶;Essig;balsamico
    pantry;🍯;Honig
    pantry;🍓;Marmelade;konfitüre
    pantry;🥜;Nuss-Nougat-Creme;schokocreme
    pantry;🥜;Erdnussbutter
    pantry;🥫;Brühe;gemüsebrühe,hühnerbrühe
    pantry;🥫;Kokosmilch
    pantry;🥫;Thunfisch
    pantry;🌽;Mais (Dose);maisdose
    pantry;🍅;Tomatenmark
    pantry;🍞;Paniermehl;semmelbrösel
    pantry;🥫;Ketchup
    pantry;🥫;Senf
    pantry;🥫;Mayonnaise;mayo
    pantry;🥢;Sojasoße;sojasauce
    pantry;🥜;Nüsse;walnüsse,haselnüsse,mandeln
    spices;🧂;Salz
    spices;🧂;Pfeffer
    spices;🌶️;Paprikapulver
    spices;🌿;Oregano
    spices;🫙;Curry;currypulver
    spices;🧂;Zimt
    spices;🍮;Vanillezucker
    spices;🧁;Backpulver
    spices;🍞;Hefe;trockenhefe
    spices;🍫;Kakao;kakaopulver
    spices;🍫;Kuvertüre;backschokolade
    drinks;💧;Wasser;mineralwasser,sprudel
    drinks;🧃;Saft;apfelsaft,orangensaft
    drinks;🥤;Limo;limonade,cola,schorle
    drinks;☕;Kaffee;kaffeebohnen
    drinks;🍵;Tee
    drinks;🍺;Bier
    drinks;🍷;Wein;rotwein,weißwein
    drinks;🥂;Sekt
    sweets;🍫;Schokolade
    sweets;🍪;Kekse;plätzchen
    sweets;🍬;Gummibärchen;fruchtgummi
    sweets;🥨;Salzstangen
    sweets;🍿;Chips;knabberzeug
    sweets;🍿;Popcorn
    sweets;🍫;Müsliriegel
    household;🧻;Toilettenpapier;klopapier
    household;🧻;Küchenrolle;küchenpapier
    household;🧽;Spülmittel
    household;🧽;Schwämme;spülschwamm
    household;🫧;Spülmaschinentabs;tabs
    household;🧺;Waschmittel
    household;🧴;Weichspüler
    household;🗑️;Müllbeutel;mülltüten
    household;📦;Alufolie;frischhaltefolie,backpapier
    household;💡;Batterien
    household;🕯️;Kerzen
    care;🪥;Zahnpasta;zahncreme
    care;🪥;Zahnbürste
    care;🧴;Duschgel
    care;🧴;Shampoo
    care;🧼;Seife;handseife
    care;🧴;Deo;deodorant
    care;🧴;Sonnencreme
    care;🧻;Taschentücher
    care;🧷;Pflaster
    care;👶;Windeln
    care;👶;Feuchttücher
    other;🐱;Katzenfutter
    other;🐶;Hundefutter
    other;🌷;Blumen
    other;🎁;Geschenk
    """
}
