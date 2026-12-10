import Foundation

struct Meeting {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let joinURL: URL?
    let eventURL: URL?
}

/// Lee los próximos eventos del calendario principal con la API de Google Calendar.
final class CalendarService {
    private let auth: GoogleAuth

    init(auth: GoogleAuth) {
        self.auth = auth
    }

    func upcoming(hours: Double = 24) async throws -> [Meeting] {
        do {
            return try await fetch(hours: hours)
        } catch CalendarError.unauthorized {
            auth.invalidateAccessToken()
            return try await fetch(hours: hours)
        }
    }

    private enum CalendarError: Error { case unauthorized }

    private func fetch(hours: Double) async throws -> [Meeting] {
        let token = try await auth.validAccessToken()
        let now = Date()
        let iso = ISO8601DateFormatter()

        var comps = URLComponents(string: "https://www.googleapis.com/calendar/v3/calendars/primary/events")!
        comps.queryItems = [
            .init(name: "timeMin", value: iso.string(from: now)), // incluye las que están en curso
            .init(name: "timeMax", value: iso.string(from: now.addingTimeInterval(hours * 3600))),
            .init(name: "singleEvents", value: "true"),
            .init(name: "orderBy", value: "startTime"),
            .init(name: "maxResults", value: "50"),
        ]

        var request = URLRequest(url: comps.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)

        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 { throw CalendarError.unauthorized }
            if http.statusCode != 200 {
                let body = String(data: data, encoding: .utf8) ?? ""
                throw AuthError.failed("Calendar API \(http.statusCode): \(body.prefix(200))")
            }
        }

        let list = try JSONDecoder().decode(EventList.self, from: data)
        return list.items.compactMap(Self.meeting(from:))
    }

    private static func meeting(from e: Event) -> Meeting? {
        if e.status == "cancelled" { return nil }
        // Solo reuniones normales: fuera ubicación de trabajo, fuera de oficina, etc.
        if let type = e.eventType, type != "default", type != "fromGmail" { return nil }
        // Ignorar las que has rechazado
        if e.attendees?.first(where: { $0.`self` == true })?.responseStatus == "declined" { return nil }
        // Ignorar eventos de día completo
        guard let s = e.start?.dateTime, let en = e.end?.dateTime,
              let start = parseDate(s), let end = parseDate(en) else { return nil }

        return Meeting(
            id: e.id,
            title: e.summary?.isEmpty == false ? e.summary! : "(Sin título)",
            start: start,
            end: end,
            joinURL: joinURL(for: e),
            eventURL: e.htmlLink.flatMap(URL.init(string:))
        )
    }

    private static func joinURL(for e: Event) -> URL? {
        if let link = e.hangoutLink, let url = URL(string: link) { return url }
        if let video = e.conferenceData?.entryPoints?.first(where: { $0.entryPointType == "video" }),
           let uri = video.uri, let url = URL(string: uri) { return url }

        // Zoom/Teams/Meet pegados en la ubicación o la descripción
        let text = [e.location, e.description].compactMap { $0 }.joined(separator: " ")
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "whereby.com", "webex.com"]
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        return matches.compactMap(\.url).first { url in
            hosts.contains { url.host?.hasSuffix($0) == true }
        }
    }

    private static func parseDate(_ string: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: string) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: string)
    }

    // MARK: - Modelos de la API

    private struct EventList: Decodable {
        let items: [Event]
    }

    private struct Event: Decodable {
        let id: String
        let status: String?
        let summary: String?
        let description: String?
        let location: String?
        let htmlLink: String?
        let hangoutLink: String?
        let eventType: String?
        let start: EventTime?
        let end: EventTime?
        let attendees: [Attendee]?
        let conferenceData: ConferenceData?
    }

    private struct EventTime: Decodable {
        let dateTime: String?
        let date: String?
    }

    private struct Attendee: Decodable {
        let `self`: Bool?
        let responseStatus: String?
    }

    private struct ConferenceData: Decodable {
        let entryPoints: [EntryPoint]?
    }

    private struct EntryPoint: Decodable {
        let entryPointType: String?
        let uri: String?
    }
}
