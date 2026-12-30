import Foundation
import MapKit

/// OpenStreetMap-based raster tile layers supported across the app.
enum OSMMapStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case standard
    case topo
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return "OSM"
        case .topo: return "Topo"
        case .dark: return "Oscuro"
        }
    }

    var systemImage: String {
        switch self {
        case .standard: return "map.fill"
        case .topo: return "mountain.2.fill"
        case .dark: return "moon.stars.fill"
        }
    }

    var urlTemplate: String {
        switch self {
        case .standard:
            return "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
        case .topo:
            return "https://tile.opentopomap.org/{z}/{x}/{y}.png"
        case .dark:
            return "https://basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png"
        }
    }

    var maximumZ: Int {
        switch self {
        case .standard, .dark: return 19
        case .topo: return 17
        }
    }

    var attributionText: String {
        switch self {
        case .standard:
            return "© OpenStreetMap contributors"
        case .topo:
            return "© OpenStreetMap · OpenTopoMap"
        case .dark:
            return "© OpenStreetMap · CARTO"
        }
    }

    var attributionURL: URL {
        URL(string: "https://www.openstreetmap.org/copyright")!
    }
}

/// Custom MKTileOverlay compliant with the OpenStreetMap Tile Usage Policy:
/// sends an identifying User-Agent header, respects host concurrency limits,
/// and caches downloaded tiles locally for offline viewing.
final class OSMTileOverlay: MKTileOverlay {
    let style: OSMMapStyle

    private static let tileCache: URLCache = {
        let memoryCapacity = 32 * 1024 * 1024   // 32 MB
        let diskCapacity = 160 * 1024 * 1024    // 160 MB
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("OSMTileCache", isDirectory: true)
        return URLCache(memoryCapacity: memoryCapacity, diskCapacity: diskCapacity, directory: cacheDir)
    }()

    private static let tileSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 2
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.urlCache = tileCache
        config.timeoutIntervalForRequest = 15
        config.httpAdditionalHeaders = [
            "User-Agent": "XpulseRides/\(AppConfig.appVersion) (iOS; +https://github.com/XABOG1/XpulseRides)"
        ]
        return URLSession(configuration: config)
    }()

    init(style: OSMMapStyle = .standard) {
        self.style = style
        super.init(urlTemplate: style.urlTemplate)
        self.tileSize = CGSize(width: 256, height: 256)
        self.isGeometryFlipped = false
        self.canReplaceMapContent = true
        self.minimumZ = 0
        self.maximumZ = style.maximumZ
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        let clampedZ = min(max(path.z, minimumZ), maximumZ)
        let template = style.urlTemplate
            .replacingOccurrences(of: "{z}", with: String(clampedZ))
            .replacingOccurrences(of: "{x}", with: String(path.x))
            .replacingOccurrences(of: "{y}", with: String(path.y))
        return URL(string: template)!
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        guard path.z >= minimumZ && path.z <= maximumZ else {
            result(nil, nil)
            return
        }

        let tileURL = url(forTilePath: path)
        var request = URLRequest(url: tileURL)
        request.cachePolicy = .returnCacheDataElseLoad
        request.timeoutInterval = 15
        request.setValue(
            "XpulseRides/\(AppConfig.appVersion) (iOS; +https://github.com/XABOG1/XpulseRides)",
            forHTTPHeaderField: "User-Agent"
        )

        if let cached = Self.tileCache.cachedResponse(for: request), !cached.data.isEmpty {
            result(cached.data, nil)
            return
        }

        let task = Self.tileSession.dataTask(with: request) { data, response, error in
            if let error {
                result(nil, error)
                return
            }
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let data,
                  !data.isEmpty else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                let tileError = NSError(
                    domain: "OSMTileOverlay",
                    code: status,
                    userInfo: [NSLocalizedDescriptionKey: "No se pudo cargar el mapa (HTTP \(status))."]
                )
                result(nil, tileError)
                return
            }

            let cached = CachedURLResponse(response: http, data: data)
            Self.tileCache.storeCachedResponse(cached, for: request)
            result(data, nil)
        }
        task.resume()
    }
}
