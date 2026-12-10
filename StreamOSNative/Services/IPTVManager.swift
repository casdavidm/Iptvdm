import SwiftUI
import Combine

// MARK: - Tipos de contenido

enum MediaKind: String {
    case live, movie, series, episode
}

/// Secciones principales de la app: TV en vivo, películas y series
enum ContentSection: String, CaseIterable, Identifiable {
    case live = "En vivo"
    case movies = "Películas"
    case series = "Series"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .live: return "dot.radiowaves.left.and.right"
        case .movies: return "film"
        case .series: return "rectangle.stack"
        }
    }

    var streamsAction: String {
        switch self {
        case .live: return "get_live_streams"
        case .movies: return "get_vod_streams"
        case .series: return "get_series"
        }
    }

    var categoriesAction: String {
        switch self {
        case .live: return "get_live_categories"
        case .movies: return "get_vod_categories"
        case .series: return "get_series_categories"
        }
    }

    /// Nombre en plural para mensajes ("21000 películas cargadas")
    var itemNoun: String {
        switch self {
        case .live: return "canales"
        case .movies: return "películas"
        case .series: return "series"
        }
    }
}

// MARK: - Modelo (canal, película, serie o episodio)
struct XtreamChannel: Identifiable, Equatable {
    let id: String
    let streamId: String
    let name: String
    let category: String
    let hlsUrl: String
    let tsUrl: String
    let logoUrl: String?
    var kind: MediaKind = .live
    var seriesId: String? = nil
    var plot: String? = nil

    var isLive: Bool { kind == .live }
    var isVOD: Bool { kind == .movie || kind == .episode }

    /// Clave estable para favoritos y recientes. Un episodio cuenta como su serie.
    var libraryKey: String {
        if kind == .episode, let sid = seriesId { return "series-\(sid)" }
        return streamId.isEmpty ? id : streamId
    }
}

// MARK: - Series: temporadas y episodios
struct SeriesEpisode: Identifiable, Equatable {
    let id: String
    let season: Int
    let number: Int
    let title: String
    let plot: String?
    let duration: String?
    let imageUrl: String?
    let containerExtension: String
}

struct SeriesDetail {
    let plot: String?
    let cover: String?
    let genre: String?
    let releaseDate: String?
    let seasons: [Int]
    let episodes: [Int: [SeriesEpisode]]
}

// MARK: - Filter Tabs
enum FilterTab: String, CaseIterable {
    case all = "Todos"
    case favorites = "Favoritos"
    case recent = "Recientes"
}

// MARK: - Network Session
class InsecureSessionDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

// MARK: - IPTV Manager (State, Data, Favorites & History)
class IPTVManager: ObservableObject {
    /// Elementos de la sección activa (canales, películas o series)
    @Published var channels: [XtreamChannel] = []
    @Published var filteredChannels: [XtreamChannel] = []
    @Published var selectedChannel: XtreamChannel?
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil
    @Published var statusMessage: String = "Listo"

    @Published private(set) var section: ContentSection = .live

    @Published var searchText: String = "" {
        didSet { filterChannels() }
    }
    @Published var selectedCategory: String = "Todas" {
        didSet { filterChannels() }
    }
    @Published var categories: [String] = ["Todas"]
    @Published private(set) var categoryCounts: [String: Int] = [:]

    @Published var activeTab: FilterTab = .all {
        didSet { filterChannels() }
    }
    @Published var isGridView: Bool = UserDefaults.standard.bool(forKey: "xc_grid_view") {
        didSet { UserDefaults.standard.set(isGridView, forKey: "xc_grid_view") }
    }

    // Favoritos persistentes
    @Published var favoriteIds: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "xc_favorites") ?? []) {
        didSet {
            UserDefaults.standard.set(Array(favoriteIds), forKey: "xc_favorites")
            if activeTab == .favorites { filterChannels() }
        }
    }

    // Historial reciente persistente
    @Published var recentIds: [String] = UserDefaults.standard.stringArray(forKey: "xc_recents") ?? [] {
        didSet {
            UserDefaults.standard.set(recentIds, forKey: "xc_recents")
            if activeTab == .recent { filterChannels() }
        }
    }

    @Published var serverUrl: String = UserDefaults.standard.string(forKey: "xc_server") ?? "http://bestpmp.cloud:2052" {
        didSet { UserDefaults.standard.set(serverUrl, forKey: "xc_server") }
    }
    @Published var username: String = UserDefaults.standard.string(forKey: "xc_user") ?? "" {
        didSet { UserDefaults.standard.set(username, forKey: "xc_user") }
    }
    @Published var password: String = UserDefaults.standard.string(forKey: "xc_pass") ?? "" {
        didSet { UserDefaults.standard.set(password, forKey: "xc_pass") }
    }

    // Caché por sección para no volver a descargar al cambiar de sección
    private struct SectionData {
        let items: [XtreamChannel]
        let categories: [String]
        let counts: [String: Int]
    }
    private var sectionCache: [ContentSection: SectionData] = [:]
    private var sectionErrors: [ContentSection: String] = [:]
    private var loadingSections: Set<ContentSection> = []
    /// Aumenta al recargar con credenciales nuevas: descarta respuestas de cargas anteriores
    private var loadGeneration: Int = 0

    init() {
        URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0, diskPath: nil)
    }

    private lazy var customSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 45.0
        config.timeoutIntervalForResource = 90.0
        return URLSession(configuration: config, delegate: InsecureSessionDelegate(), delegateQueue: nil)
    }()

    private let userAgent = "IPTVSmartersPro/3.1.5"

    // MARK: - Favoritos y recientes

    func isFavorite(_ channel: XtreamChannel) -> Bool {
        favoriteIds.contains(channel.libraryKey) || favoriteIds.contains(channel.id)
    }

    func toggleFavorite(_ channel: XtreamChannel) {
        let key = channel.libraryKey
        if isFavorite(channel) {
            favoriteIds.remove(key)
            favoriteIds.remove(channel.id)
        } else {
            favoriteIds.insert(key)
        }
    }

    func recordWatched(_ channel: XtreamChannel) {
        let key = channel.libraryKey
        var recents = recentIds.filter { $0 != key && $0 != channel.id }
        recents.insert(key, at: 0)
        if recents.count > 60 { recents = Array(recents.prefix(60)) }
        recentIds = recents
    }

    func clearRecents() {
        recentIds.removeAll()
    }

    func clearFavorites() {
        favoriteIds.removeAll()
    }

    func count(for category: String) -> Int {
        if category == "Todas" {
            return channels.count
        }
        return categoryCounts[category] ?? 0
    }

    // MARK: - URLs

    func cleanServerUrl(_ url: String) -> String {
        var cleaned = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasSuffix("/") { cleaned.removeLast() }
        if !cleaned.lowercased().hasPrefix("http://") && !cleaned.lowercased().hasPrefix("https://") {
            cleaned = "http://" + cleaned
        }
        return cleaned
    }

    func buildUrl(base: String, endpoint: String, queryItems: [URLQueryItem]) -> URL? {
        let baseClean = cleanServerUrl(base)
        guard var components = URLComponents(string: baseClean) else { return nil }
        let currentPath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        let cleanEndpoint = endpoint.hasPrefix("/") ? endpoint : "/" + endpoint
        components.path = currentPath + cleanEndpoint
        components.queryItems = queryItems
        return components.url
    }

    /// Codifica usuario/contraseña para usarlos dentro de la ruta (p. ej. "ñ" → "%C3%B1")
    private static func pathSafe(_ value: String) -> String {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private var credentials: (base: String, user: String, pass: String) {
        (cleanServerUrl(serverUrl),
         username.trimmingCharacters(in: .whitespacesAndNewlines),
         password.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func streamUrl(_ kind: String, id: String, ext: String) -> String {
        let c = credentials
        return Self.streamUrl(base: c.base, user: c.user, pass: c.pass, kind: kind, id: id, ext: ext)
    }

    private static func streamUrl(base: String, user: String, pass: String, kind: String, id: String, ext: String) -> String {
        "\(base)/\(kind)/\(pathSafe(user))/\(pathSafe(pass))/\(id).\(ext)"
    }

    private func apiRequest(_ extra: [URLQueryItem]) -> URLRequest? {
        let c = credentials
        let items = [URLQueryItem(name: "username", value: c.user), URLQueryItem(name: "password", value: c.pass)] + extra
        guard let url = buildUrl(base: c.base, endpoint: "player_api.php", queryItems: items) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 45.0
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        return request
    }

    // MARK: - Secciones

    /// Cambia entre En vivo, Películas y Series. Descarga la sección la primera vez.
    func switchSection(_ newSection: ContentSection) {
        guard newSection != section else { return }
        section = newSection
        searchText = ""
        selectedCategory = "Todas"

        if let cached = sectionCache[newSection] {
            showSection(cached)
            errorMessage = nil
            isLoading = false
        } else {
            channels = []
            categories = ["Todas"]
            categoryCounts = [:]
            filterChannels()
            errorMessage = sectionErrors[newSection]
            isLoading = loadingSections.contains(newSection)
            if !isLoading && errorMessage == nil {
                loadSection(newSection)
            }
        }
    }

    /// Recarga todo con las credenciales actuales (botón "Guardar y conectar")
    func fetchChannels() {
        loadGeneration += 1
        sectionCache.removeAll()
        sectionErrors.removeAll()
        loadingSections.removeAll()
        loadSection(section)
    }

    /// Reintenta la sección activa tras un error
    func retryCurrentSection() {
        sectionErrors[section] = nil
        loadSection(section)
    }

    private func showSection(_ data: SectionData) {
        channels = data.items
        categories = ["Todas"] + data.categories
        categoryCounts = data.counts
        filterChannels()
    }

    private func loadSection(_ target: ContentSection) {
        let c = credentials
        guard !c.pass.isEmpty else {
            fail("La contraseña está vacía. Abre Ajustes e ingrésala.", for: target)
            return
        }

        loadingSections.insert(target)
        sectionErrors[target] = nil
        if target == section {
            isLoading = true
            errorMessage = nil
            statusMessage = "Cargando \(target.itemNoun)…"
        }

        let generation = loadGeneration
        fetchCategoryNames(for: target) { [weak self] names, order in
            guard let self = self, generation == self.loadGeneration else { return }
            switch target {
            case .live:
                self.fetchLive(categoryNames: names, categoryOrder: order, generation: generation)
            case .movies, .series:
                self.fetchLibrary(target, categoryNames: names, categoryOrder: order, generation: generation)
            }
        }
    }

    /// Guarda los datos de una sección y los muestra si sigue siendo la activa
    private func finish(_ target: ContentSection, items: [XtreamChannel], categoryOrder: [String], generation: Int) {
        guard generation == loadGeneration else { return }
        loadingSections.remove(target)

        var counts: [String: Int] = [:]
        for item in items { counts[item.category, default: 0] += 1 }
        // Orden del servidor primero; las categorías desconocidas al final
        var ordered = categoryOrder.filter { counts[$0] != nil }
        let known = Set(ordered)
        ordered += counts.keys.filter { !known.contains($0) }.sorted()

        let data = SectionData(items: items, categories: ordered, counts: counts)
        sectionCache[target] = data

        if target == .live && selectedChannel == nil {
            selectedChannel = items.first
        }

        guard target == section else { return }
        isLoading = false
        errorMessage = nil
        showSection(data)
        statusMessage = "\(items.count) \(target.itemNoun) cargados"
    }

    private func fail(_ message: String, for target: ContentSection, generation: Int? = nil) {
        if let g = generation, g != loadGeneration { return }
        loadingSections.remove(target)
        sectionErrors[target] = message
        guard target == section else { return }
        isLoading = false
        errorMessage = message
    }

    /// Descarga los nombres de categoría (id → nombre) y su orden. Si falla, sigue sin ellos.
    private func fetchCategoryNames(for target: ContentSection, completion: @escaping ([String: String], [String]) -> Void) {
        guard let request = apiRequest([URLQueryItem(name: "action", value: target.categoriesAction)]) else {
            completion([:], [])
            return
        }
        customSession.dataTask(with: request) { data, _, _ in
            var names: [String: String] = [:]
            var order: [String] = []
            if let data = data, let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                for cat in array {
                    guard let id = Self.string(cat["category_id"]),
                          let name = (cat["category_name"] as? String)?.trimmingCharacters(in: .whitespaces),
                          !name.isEmpty else { continue }
                    names[id] = name
                    if !order.contains(name) { order.append(name) }
                }
            }
            DispatchQueue.main.async { completion(names, order) }
        }.resume()
    }

    /// Lee un id que puede venir como número o como texto
    private static func string(_ value: Any?) -> String? {
        if let s = value as? String, !s.isEmpty { return s }
        if let i = value as? Int { return String(i) }
        if let d = value as? Double { return String(Int(d)) }
        return nil
    }

    // MARK: - TV en vivo

    private func fetchLive(categoryNames: [String: String], categoryOrder: [String], generation: Int) {
        let (base, cleanUser, cleanPass) = credentials

        guard let request = apiRequest([URLQueryItem(name: "action", value: "get_live_streams")]) else {
            fail("URL de servidor inválida.", for: .live, generation: generation)
            return
        }

        customSession.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }

            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

            func fallback(_ reason: String) {
                DispatchQueue.main.async {
                    self.fetchM3uFallback(base: base, user: cleanUser, pass: cleanPass, previousErr: reason, generation: generation)
                }
            }

            if let err = error {
                fallback("Error de red: \(err.localizedDescription)")
                return
            }

            guard let rawData = data, !rawData.isEmpty else {
                fallback("Respuesta vacía del servidor (Código \(statusCode))")
                return
            }

            if statusCode != 200 && statusCode != 0 {
                fallback("Servidor respondió con código \(statusCode)")
                return
            }

            // Caso 1: Array JSON Xtream
            if let rawArray = try? JSONSerialization.jsonObject(with: rawData) as? [[String: Any]], !rawArray.isEmpty {
                var parsed: [XtreamChannel] = []
                parsed.reserveCapacity(rawArray.count)

                for item in rawArray {
                    let sName = (item["name"] as? String) ?? "Canal"
                    guard let streamIdStr = Self.string(item["stream_id"]) else { continue }

                    var cat = "General"
                    if let catName = item["category_name"] as? String, !catName.trimmingCharacters(in: .whitespaces).isEmpty {
                        cat = catName.trimmingCharacters(in: .whitespaces)
                    } else if let catId = Self.string(item["category_id"]), let catName = categoryNames[catId] {
                        cat = catName
                    } else if let nameMatch = sName.range(of: "^[A-Za-z0-9\\s]{2,10}[|:\\-]", options: .regularExpression) {
                        cat = String(sName[nameMatch].dropLast()).trimmingCharacters(in: .whitespaces)
                    }

                    let iconUrl = (item["stream_icon"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let cleanIcon = (iconUrl?.isEmpty == false) ? iconUrl : nil

                    let hls = Self.streamUrl(base: base, user: cleanUser, pass: cleanPass, kind: "live", id: streamIdStr, ext: "m3u8")
                    let ts = "\(base)/\(Self.pathSafe(cleanUser))/\(Self.pathSafe(cleanPass))/\(streamIdStr)"

                    // Cada fila en la lista debe tener un id único estricto para que SwiftUI LazyVStack no deje 'espacios fantasma' cuando se repite un canal
                    let uniqueRowId = "xc-\(streamIdStr)-\(parsed.count + 1)"

                    parsed.append(XtreamChannel(
                        id: uniqueRowId,
                        streamId: streamIdStr,
                        name: sName,
                        category: cat,
                        hlsUrl: hls,
                        tsUrl: ts,
                        logoUrl: cleanIcon
                    ))
                }

                DispatchQueue.main.async {
                    if !parsed.isEmpty {
                        self.finish(.live, items: parsed, categoryOrder: categoryOrder, generation: generation)
                    } else {
                        self.fetchM3uFallback(base: base, user: cleanUser, pass: cleanPass, previousErr: "La lista de canales en el servidor está vacía", generation: generation)
                    }
                }
                return
            }

            // Caso 2: Objeto JSON informativo o de error
            if let message = Self.accountError(in: rawData) {
                DispatchQueue.main.async { self.fail(message, for: .live, generation: generation) }
                return
            }

            // Caso 3: Fallback a M3U
            fallback("El API Xtream no respondió en formato JSON")
        }.resume()
    }

    /// Devuelve un mensaje si el servidor respondió con un objeto de error o cuenta vencida
    private static func accountError(in data: Data) -> String? {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let userInfo = dict["user_info"] as? [String: Any] {
            let auth = userInfo["auth"] as? Int ?? 1
            let status = (userInfo["status"] as? String) ?? ""
            if auth == 0 || status.lowercased() == "disabled" || status.lowercased() == "expired" {
                let estado = status.isEmpty ? "No autorizado" : status
                return "Credenciales incorrectas o cuenta vencida (Estado: \(estado)). Abre Ajustes."
            }
        }
        if let message = dict["message"] as? String {
            return "Servidor: \(message). Verifica tus datos en Ajustes."
        }
        return nil
    }

    func fetchM3uFallback(base: String, user: String, pass: String, previousErr: String, generation: Int) {
        guard generation == loadGeneration else { return }
        if section == .live { statusMessage = "Intentando lista M3U alternativa..." }

        let queryItems = [
            URLQueryItem(name: "username", value: user),
            URLQueryItem(name: "password", value: pass),
            URLQueryItem(name: "type", value: "m3u_plus"),
            URLQueryItem(name: "output", value: "ts")
        ]

        guard let m3uUrl = buildUrl(base: base, endpoint: "get.php", queryItems: queryItems) else {
            fail(previousErr, for: .live, generation: generation)
            return
        }

        var m3uReq = URLRequest(url: m3uUrl)
        m3uReq.timeoutInterval = 45.0
        m3uReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        customSession.dataTask(with: m3uReq) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }

                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                let fail = { (msg: String) in self.fail(msg, for: .live, generation: generation) }

                if let err = error {
                    fail("Error de conexión: \(err.localizedDescription)")
                    return
                }

                if statusCode == 404 {
                    fail("Error 404: Servidor o credenciales no encontrados. Verifica en Ajustes.")
                    return
                } else if statusCode == 401 || statusCode == 403 {
                    fail("Error \(statusCode): Usuario o contraseña denegados. Verifica en Ajustes.")
                    return
                } else if statusCode >= 500 {
                    fail("Error \(statusCode): El servidor IPTV tiene problemas internos.")
                    return
                }

                guard let rawData = data, let text = String(data: rawData, encoding: .utf8) ?? String(data: rawData, encoding: .isoLatin1) else {
                    fail("El servidor no envió datos legibles (Código \(statusCode)).")
                    return
                }

                if text.contains("#EXTM3U") || text.contains("#EXTINF:") {
                    let parsed = self.parseM3UContent(text)
                    if parsed.isEmpty {
                        fail("No se encontraron canales válidos en la lista M3U. Verifica tus datos en Ajustes.")
                    } else {
                        self.finish(.live, items: parsed, categoryOrder: [], generation: generation)
                    }
                } else {
                    fail("El servidor devolvió un error (Código \(statusCode)). Verifica servidor, usuario y contraseña en Ajustes.")
                }
            }
        }.resume()
    }

    func parseM3UContent(_ content: String) -> [XtreamChannel] {
        var parsed: [XtreamChannel] = []
        var tempName = ""
        var tempCat = "General"
        var tempLogo: String? = nil

        let lines = content.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            if trimmed.hasPrefix("#EXTINF:") {
                // Categoría
                if let groupRange = trimmed.range(of: "group-title=\"([^\"]+)\"", options: .regularExpression) {
                    let fullMatch = String(trimmed[groupRange])
                    tempCat = fullMatch.replacingOccurrences(of: "group-title=\"", with: "").replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespaces)
                } else if let groupRange2 = trimmed.range(of: "group-title='([^']+)'", options: .regularExpression) {
                    let fullMatch = String(trimmed[groupRange2])
                    tempCat = fullMatch.replacingOccurrences(of: "group-title='", with: "").replacingOccurrences(of: "'", with: "").trimmingCharacters(in: .whitespaces)
                }

                // Logo
                if let logoRange = trimmed.range(of: "tvg-logo=\"([^\"]+)\"", options: .regularExpression) {
                    let fullMatch = String(trimmed[logoRange])
                    tempLogo = fullMatch.replacingOccurrences(of: "tvg-logo=\"", with: "").replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespaces)
                }

                // Nombre
                if let commaIdx = trimmed.lastIndex(of: ",") {
                    tempName = String(trimmed[trimmed.index(after: commaIdx)...]).trimmingCharacters(in: .whitespaces)
                }
            } else if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
                let id = "m3u-\(parsed.count + 1)"
                let streamUrl = trimmed
                let hls: String
                let ts: String
                if streamUrl.contains(".m3u8") {
                    hls = streamUrl
                    ts = streamUrl.replacingOccurrences(of: ".m3u8", with: ".ts")
                } else if streamUrl.hasSuffix(".ts") {
                    ts = streamUrl
                    hls = String(streamUrl.dropLast(3)) + ".m3u8"
                } else {
                    ts = streamUrl
                    hls = streamUrl + ".m3u8"
                }

                let finalName = tempName.isEmpty ? "Canal \(parsed.count + 1)" : tempName
                let finalCat = tempCat.isEmpty ? "General" : tempCat

                parsed.append(XtreamChannel(
                    id: id,
                    streamId: "\(parsed.count + 1)",
                    name: finalName,
                    category: finalCat,
                    hlsUrl: hls,
                    tsUrl: ts,
                    logoUrl: tempLogo
                ))
                tempName = ""
                tempCat = "General"
                tempLogo = nil

                if parsed.count >= 2500 { break }
            }
        }
        return parsed
    }

    // MARK: - Películas y series

    private func fetchLibrary(_ target: ContentSection, categoryNames: [String: String], categoryOrder: [String], generation: Int) {
        let (base, user, pass) = credentials
        guard let request = apiRequest([URLQueryItem(name: "action", value: target.streamsAction)]) else {
            fail("URL de servidor inválida.", for: target, generation: generation)
            return
        }

        customSession.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

            func report(_ message: String) {
                DispatchQueue.main.async { self.fail(message, for: target, generation: generation) }
            }

            if let err = error {
                report("Error de conexión: \(err.localizedDescription)")
                return
            }
            guard let rawData = data, !rawData.isEmpty else {
                report("El servidor no envió \(target.itemNoun) (Código \(statusCode)).")
                return
            }
            guard let array = try? JSONSerialization.jsonObject(with: rawData) as? [[String: Any]] else {
                report(Self.accountError(in: rawData) ?? "Tu servidor no ofrece \(target.itemNoun) o respondió en un formato desconocido.")
                return
            }

            var parsed: [XtreamChannel] = []
            parsed.reserveCapacity(array.count)

            for item in array {
                let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
                guard !name.isEmpty else { continue }

                var category = "General"
                if let catId = Self.string(item["category_id"]), let catName = categoryNames[catId] {
                    category = catName
                }

                if target == .movies {
                    guard let streamId = Self.string(item["stream_id"]) else { continue }
                    let ext = (item["container_extension"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "mp4"
                    let url = Self.streamUrl(base: base, user: user, pass: pass, kind: "movie", id: streamId, ext: ext)
                    let poster = (item["stream_icon"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    parsed.append(XtreamChannel(
                        id: "movie-\(streamId)-\(parsed.count + 1)",
                        streamId: "movie-\(streamId)",
                        name: name,
                        category: category,
                        hlsUrl: url,
                        tsUrl: url,
                        logoUrl: poster,
                        kind: .movie
                    ))
                } else {
                    guard let seriesId = Self.string(item["series_id"]) else { continue }
                    let cover = (item["cover"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    parsed.append(XtreamChannel(
                        id: "series-\(seriesId)-\(parsed.count + 1)",
                        streamId: "series-\(seriesId)",
                        name: name,
                        category: category,
                        hlsUrl: "",
                        tsUrl: "",
                        logoUrl: cover,
                        kind: .series,
                        seriesId: seriesId,
                        plot: (item["plot"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ))
                }
            }

            DispatchQueue.main.async {
                if parsed.isEmpty {
                    self.fail("Tu servidor no tiene \(target.itemNoun) disponibles.", for: target, generation: generation)
                } else {
                    self.finish(target, items: parsed, categoryOrder: categoryOrder, generation: generation)
                }
            }
        }.resume()
    }

    /// Descarga temporadas y episodios de una serie
    func fetchSeriesDetail(seriesId: String, completion: @escaping (Result<SeriesDetail, Error>) -> Void) {
        struct Failure: LocalizedError {
            let errorDescription: String?
        }

        guard let request = apiRequest([
            URLQueryItem(name: "action", value: "get_series_info"),
            URLQueryItem(name: "series_id", value: seriesId)
        ]) else {
            completion(.failure(Failure(errorDescription: "URL de servidor inválida.")))
            return
        }

        customSession.dataTask(with: request) { data, _, error in
            let result: Result<SeriesDetail, Error>
            if let error = error {
                result = .failure(error)
            } else if let data = data, let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                result = .success(Self.parseSeriesDetail(dict))
            } else {
                result = .failure(Failure(errorDescription: "No se pudo leer la información de la serie."))
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    private static func parseSeriesDetail(_ dict: [String: Any]) -> SeriesDetail {
        let info = dict["info"] as? [String: Any] ?? [:]

        // "episodes" puede venir como diccionario {"1": [...]} o como lista de listas
        var rawSeasons: [(String?, [[String: Any]])] = []
        if let byKey = dict["episodes"] as? [String: Any] {
            for (key, value) in byKey {
                if let list = value as? [[String: Any]] { rawSeasons.append((key, list)) }
            }
        } else if let lists = dict["episodes"] as? [[[String: Any]]] {
            rawSeasons = lists.map { (nil, $0) }
        }

        var episodes: [Int: [SeriesEpisode]] = [:]
        for (key, list) in rawSeasons {
            for ep in list {
                guard let id = string(ep["id"]) else { continue }
                let season = Int(string(ep["season"]) ?? key ?? "") ?? Int(key ?? "") ?? 1
                let number = Int(string(ep["episode_num"]) ?? "") ?? (episodes[season]?.count ?? 0) + 1
                let epInfo = ep["info"] as? [String: Any] ?? [:]
                let ext = (ep["container_extension"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "mp4"

                episodes[season, default: []].append(SeriesEpisode(
                    id: id,
                    season: season,
                    number: number,
                    title: cleanEpisodeTitle((ep["title"] as? String) ?? "", number: number),
                    plot: (epInfo["plot"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    duration: (epInfo["duration"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    imageUrl: (epInfo["movie_image"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    containerExtension: ext
                ))
            }
        }
        for key in episodes.keys {
            episodes[key]?.sort { $0.number < $1.number }
        }

        return SeriesDetail(
            plot: (info["plot"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            cover: (info["cover"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            genre: (info["genre"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            releaseDate: (info["releaseDate"] as? String ?? info["releasedate"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            seasons: episodes.keys.sorted(),
            episodes: episodes
        )
    }

    /// "Scrubs (2026) - S01E01 - My Return" → "My Return"
    private static func cleanEpisodeTitle(_ title: String, number: Int) -> String {
        if let range = title.range(of: "S\\d+E\\d+\\s*-\\s*", options: .regularExpression) {
            let rest = title[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { return rest }
        }
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Episodio \(number)" : trimmed
    }

    /// Convierte un episodio en un elemento reproducible
    func playableEpisode(_ episode: SeriesEpisode, of series: XtreamChannel) -> XtreamChannel {
        let url = streamUrl("series", id: episode.id, ext: episode.containerExtension)
        return XtreamChannel(
            id: "ep-\(episode.id)",
            streamId: "ep-\(episode.id)",
            name: "\(series.name) · T\(episode.season) E\(episode.number)",
            category: episode.title,
            hlsUrl: url,
            tsUrl: url,
            logoUrl: series.logoUrl,
            kind: .episode,
            seriesId: series.seriesId,
            plot: episode.plot
        )
    }

    // MARK: - Filtro

    func filterChannels() {
        var result = channels

        // 1. Filtrar por pestaña activa (Todos, Favoritos o Recientes)
        switch activeTab {
        case .all:
            if selectedCategory != "Todas" {
                result = result.filter { $0.category == selectedCategory }
            }
        case .favorites:
            var favList: [XtreamChannel] = []
            var seenKeys = Set<String>()
            for ch in channels where isFavorite(ch) {
                if seenKeys.insert(ch.libraryKey).inserted {
                    favList.append(ch)
                }
            }
            result = favList
        case .recent:
            // Conservar el orden cronológico de recientes
            var firstByKey: [String: XtreamChannel] = [:]
            for ch in channels where firstByKey[ch.libraryKey] == nil {
                firstByKey[ch.libraryKey] = ch
            }
            var recentOrdered: [XtreamChannel] = []
            var seenKeys = Set<String>()
            for rId in recentIds {
                guard let ch = firstByKey[rId] ?? channels.first(where: { $0.id == rId }) else { continue }
                if seenKeys.insert(ch.libraryKey).inserted {
                    recentOrdered.append(ch)
                }
            }
            result = recentOrdered
        }

        // 2. Filtrar por texto de búsqueda
        if !searchText.isEmpty {
            result = result.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }

        self.filteredChannels = result
    }
}
