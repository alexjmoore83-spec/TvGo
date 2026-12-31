import Foundation
import Network

/// Local loopback HTTP proxy that intercepts HLS playlists for AVPlayer,
/// structurally strips SSAI/SCTE-35 ad segments without ever orphaning URIs,
/// and forwards AVPlayer's User-Agent for token-bound CDNs.
final class AdShieldProxy: ObservableObject {
    @Published private(set) var ssaiStripped: Int = 0
    @Published private(set) var podsBlocked: Int = 0
    @Published private(set) var trackersBlocked: Int = 0
    @Published private(set) var port: UInt16 = 0

    var isEnabled: Bool = true
    var totalBlocked: Int { ssaiStripped + podsBlocked + trackersBlocked }

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "tvgo.adshield.proxy", qos: .userInitiated)
    private let session: URLSession

    private static let adDomains = [
        "doubleclick.net", "googlesyndication.com", "googleadservices.com",
        "imasdk.googleapis.com", "springserve.com", "spotxchange.com",
        "spotx.tv", "fwmrm.net", "freewheel.tv", "innovid.com",
        "moatads.com", "scorecardresearch.com", "chartbeat.com",
        "adnxs.com", "pubmatic.com", "rubiconproject.com", "openx.net",
        "criteo.com", "taboola.com", "outbrain.com", "adsrvr.org",
        "demdex.net", "omtrdc.net", "conviva.com", "amazon-adsystem.com"
    ]

    private static let adPathPatterns = [
        "/ads/", "/ad/", "/adserver", "/ad-break", "/adbreak",
        "/preroll", "/midroll", "/postroll", "/bumper",
        "/ssai", "/dai", "/vast", "/vmap", "doubleclick",
        "googlesyndication", "springserve", "freewheel", "spotx",
        "innovid", "creative_ad", "creative-ad"
    ]

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        self.session = URLSession(configuration: cfg)
        start()
    }

    deinit {
        listener?.cancel()
    }

    func start() {
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: .any)
            l.stateUpdateHandler = { [weak self] newState in
                if case .ready = newState, let actualPort = l.port?.rawValue {
                    DispatchQueue.main.async {
                        self?.port = actualPort
                    }
                }
            }
            l.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            l.start(queue: queue)
            self.listener = l
        } catch {
            print("AdShieldProxy start failed: \(error)")
        }
    }

    func proxiedURL(for streamURLString: String) -> URL? {
        guard isEnabled, port > 0,
              var comps = URLComponents(string: "http://127.0.0.1:\(port)/hls.m3u8") else {
            return URL(string: streamURLString)
        }
        comps.queryItems = [URLQueryItem(name: "url", value: streamURLString)]
        return comps.url
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 32768) { [weak self] data, _, _, err in
            guard let self = self, err == nil, let data = data,
                  let reqStr = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }

            let lines = reqStr.components(separatedBy: "\r\n")
            guard let firstLine = lines.first else {
                self.sendError(conn, status: "400 Bad Request", headOnly: false)
                return
            }
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2 else {
                self.sendError(conn, status: "400 Bad Request", headOnly: false)
                return
            }

            let method = String(parts[0]).uppercased()
            let headOnly = (method == "HEAD")
            let target = String(parts[1])

            // Extract incoming User-Agent so token-bound CDNs match AVPlayer
            var userAgent = "AppleCoreMedia/1.0.0 (Macintosh; U; Intel Mac OS X; en_us)"
            for hdrLine in lines.dropFirst() {
                if hdrLine.lowercased().hasPrefix("user-agent:") {
                    userAgent = String(hdrLine.dropFirst("user-agent:".count)).trimmingCharacters(in: .whitespaces)
                    break
                }
            }

            guard let comps = URLComponents(string: "http://127.0.0.1\(target)"),
                  let rawURL = comps.queryItems?.first(where: { $0.name == "url" })?.value,
                  let upstreamURL = URL(string: rawURL) else {
                self.sendError(conn, status: "400 Missing URL", headOnly: headOnly)
                return
            }

            if self.isEnabled && Self.isAdURL(rawURL) {
                DispatchQueue.main.async { self.trackersBlocked += 1 }
                self.sendResponse(conn, status: "204 No Content", contentType: "text/plain", body: Data(), headOnly: headOnly)
                return
            }

            var req = URLRequest(url: upstreamURL)
            req.httpMethod = headOnly ? "HEAD" : "GET"
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("*/*", forHTTPHeaderField: "Accept")

            let task = self.session.dataTask(with: req) { data, response, error in
                guard error == nil,
                      let httpResp = response as? HTTPURLResponse,
                      (200...299).contains(httpResp.statusCode) else {
                    self.sendError(conn, status: "502 Bad Gateway", headOnly: headOnly)
                    return
                }

                if headOnly {
                    let ctype = httpResp.value(forHTTPHeaderField: "Content-Type") ?? "application/vnd.apple.mpegurl"
                    self.sendResponse(conn, status: "200 OK", contentType: ctype, body: Data(), headOnly: true)
                    return
                }

                guard let data = data else {
                    self.sendError(conn, status: "502 Empty Upstream", headOnly: false)
                    return
                }

                let finalURL = httpResp.url ?? upstreamURL
                if let text = String(data: data, encoding: .utf8), text.contains("#EXTM3U") {
                    let cleaned = self.cleanAndRewritePlaylist(text, baseURL: finalURL)
                    let outData = Data(cleaned.utf8)
                    self.sendResponse(conn, status: "200 OK", contentType: "application/vnd.apple.mpegurl", body: outData, headOnly: false)
                } else {
                    let ctype = httpResp.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
                    self.sendResponse(conn, status: "200 OK", contentType: ctype, body: data, headOnly: false)
                }
            }
            task.resume()
        }
    }

    private func sendError(_ conn: NWConnection, status: String, headOnly: Bool) {
        sendResponse(conn, status: status, contentType: "text/plain", body: Data(status.utf8), headOnly: headOnly)
    }

    private func sendResponse(_ conn: NWConnection, status: String, contentType: String, body: Data, headOnly: Bool) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\nAccess-Control-Allow-Origin: *\r\n\r\n"
        var payload = Data(header.utf8)
        if !headOnly {
            payload.append(body)
        }
        conn.send(content: payload, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private static func isAdURL(_ url: String) -> Bool {
        let lower = url.lowercased()
        if adDomains.contains(where: { lower.contains($0) }) { return true }
        if adPathPatterns.contains(where: { lower.contains($0) }) { return true }
        return false
    }

    private func rewriteTagURIs(_ line: String, baseURL: URL, routePlaylistsThroughProxy: Bool) -> String {
        guard let uriRange = line.range(of: #"URI="([^"]+)""#, options: .regularExpression) else {
            return line
        }
        let match = String(line[uriRange])
        let inner = String(match.dropFirst(5).dropLast(1))
        guard let resolved = URL(string: inner, relativeTo: baseURL)?.absoluteURL else {
            return line
        }
        let absStr = resolved.absoluteString
        let replacementURL: String
        if routePlaylistsThroughProxy && isEnabled && port > 0 &&
            (resolved.pathExtension.lowercased() == "m3u8" || absStr.contains(".m3u8")) {
            replacementURL = proxiedURL(for: absStr)?.absoluteString ?? absStr
        } else {
            replacementURL = absStr
        }
        return line.replacingCharacters(in: uriRange, with: "URI=\"\(replacementURL)\"")
    }

    private func resolveSegmentOrPlaylistURL(_ line: String, baseURL: URL, isMaster: Bool) -> String {
        guard let resolved = URL(string: line, relativeTo: baseURL)?.absoluteURL else {
            return line
        }
        let absStr = resolved.absoluteString
        let looksLikePlaylist = isMaster || resolved.pathExtension.lowercased() == "m3u8" || absStr.contains(".m3u8")
        if isEnabled && port > 0 && looksLikePlaylist {
            return proxiedURL(for: absStr)?.absoluteString ?? absStr
        }
        return absStr
    }

    /// Structurally parses an HLS playlist into header + atomic (tags, uri) entries
    /// so stripping ad segments can never orphan a URI without its #EXTINF / #EXT-X-STREAM-INF.
    func cleanAndRewritePlaylist(_ text: String, baseURL: URL) -> String {
        let rawLines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard rawLines.contains(where: { $0.hasPrefix("#EXTM3U") }) else {
            return text
        }

        let isMaster = rawLines.contains(where: { $0.hasPrefix("#EXT-X-STREAM-INF") })
        if isMaster {
            var out: [String] = []
            for line in rawLines {
                if line.hasPrefix("#") {
                    out.append(rewriteTagURIs(line, baseURL: baseURL, routePlaylistsThroughProxy: true))
                } else {
                    out.append(resolveSegmentOrPlaylistURL(line, baseURL: baseURL, isMaster: true))
                }
            }
            return out.joined(separator: "\n") + "\n"
        }

        // Media playlist: group into header + atomic segment entries (tags + uri) + footer
        struct MediaEntry {
            var tags: [String]
            var uri: String
            var isAd: Bool
        }

        var header: [String] = []
        var entries: [MediaEntry] = []
        var footer: [String] = []
        var pendingTags: [String] = []
        var seenFirstSegment = false
        var inCueBreak = false
        var ssaiCount = 0
        var podCount = 0

        for line in rawLines {
            if line == "#EXT-X-ENDLIST" {
                footer.append(line)
                continue
            }

            if line.hasPrefix("#") {
                if isEnabled {
                    if line.hasPrefix("#EXT-X-CUE-OUT") {
                        inCueBreak = true
                        ssaiCount += 1
                        continue
                    }
                    if line.hasPrefix("#EXT-X-CUE-IN") {
                        inCueBreak = false
                        continue
                    }
                    if line.hasPrefix("#EXT-X-DATERANGE") {
                        let upper = line.uppercased()
                        if upper.contains("SCTE35") || upper.contains("X-AD") || upper.contains("INTERSTITIAL") || upper.contains("AD-") {
                            ssaiCount += 1
                            continue
                        }
                    }
                    if line.hasPrefix("#EXT-X-SCTE35") || line.hasPrefix("#EXT-X-ASSET") {
                        ssaiCount += 1
                        continue
                    }
                }

                // Header tags appear before the first #EXTINF or #EXT-X-DISCONTINUITY
                if !seenFirstSegment && !line.hasPrefix("#EXTINF") && !line.hasPrefix("#EXT-X-DISCONTINUITY") && !line.hasPrefix("#EXT-X-BYTERANGE") && !line.hasPrefix("#EXT-X-PROGRAM-DATE-TIME") {
                    header.append(rewriteTagURIs(line, baseURL: baseURL, routePlaylistsThroughProxy: false))
                } else {
                    if line.hasPrefix("#EXTINF") { seenFirstSegment = true }
                    pendingTags.append(rewriteTagURIs(line, baseURL: baseURL, routePlaylistsThroughProxy: false))
                }
            } else {
                seenFirstSegment = true
                // Only treat as valid segment if it has an #EXTINF tag
                let hasExtInf = pendingTags.contains(where: { $0.hasPrefix("#EXTINF") })
                if !hasExtInf {
                    pendingTags.removeAll()
                    continue
                }
                let resolvedURI = resolveSegmentOrPlaylistURL(line, baseURL: baseURL, isMaster: false)
                let adMatch = isEnabled && (inCueBreak || Self.isAdURL(line) || Self.isAdURL(resolvedURI))
                if adMatch {
                    if inCueBreak { ssaiCount += 1 } else { podCount += 1 }
                }
                entries.append(MediaEntry(tags: pendingTags, uri: resolvedURI, isAd: adMatch))
                pendingTags.removeAll(keepingCapacity: true)
            }
        }

        // If all entries were marked ad, keep all so live stream doesn't stall empty
        let hasNonAd = entries.contains { !$0.isAd }

        if ssaiCount > 0 || podCount > 0 {
            DispatchQueue.main.async { [weak self] in
                self?.ssaiStripped += ssaiCount
                self?.podsBlocked += podCount
            }
        }

        var result = header
        var prevWasAdSkipped = false
        for e in entries {
            if e.isAd && hasNonAd {
                prevWasAdSkipped = true
                continue
            }
            if prevWasAdSkipped {
                if !e.tags.contains("#EXT-X-DISCONTINUITY") {
                    result.append("#EXT-X-DISCONTINUITY")
                }
                prevWasAdSkipped = false
            }
            result.append(contentsOf: e.tags)
            result.append(e.uri)
        }
        result.append(contentsOf: footer)
        return result.joined(separator: "\n") + "\n"
    }
}
