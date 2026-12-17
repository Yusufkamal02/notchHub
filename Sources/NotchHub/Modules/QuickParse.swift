import Foundation

/// Reads a date, time and repeat out of a quick-add line, in Indonesian or English:
/// "Rapat tim besok jam 3 sore", "Bayar listrik tgl 20", "Gym setiap senin 6 pagi",
/// "Call mom tomorrow at 7pm". What it understands is removed from the title.
struct QuickParse {
    var title: String
    var date: Date?
    var hasTime = false
    var repeatRule: RepeatOption = .none
    /// EventKit priority: 0 none, 1 high, 5 medium, 9 low ("!!!", "penting", "prioritas tinggi"…).
    var priority = 0

    var isScheduled: Bool { date != nil }

    static func parse(_ input: String, now: Date = Date(), calendar: Calendar = .current) -> QuickParse {
        var text = " " + input + " "
        var dayOffset: Int?
        var weekday: Int?           // 1 = Sunday … 7 = Saturday
        var explicitDay: DateComponents?
        var hour: Int?, minute = 0
        var rep: RepeatOption = .none

        /// Finds the first match of `pattern`, removes it from `text` and returns its groups.
        func take(_ pattern: String) -> [String?]? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
            var groups: [String?] = []
            for i in 0..<m.numberOfRanges {
                if let r = Range(m.range(at: i), in: text) { groups.append(String(text[r]).lowercased()) } else { groups.append(nil) }
            }
            if let r = Range(m.range, in: text) { text.replaceSubrange(r, with: " ") }
            return groups
        }

        let weekdays: [String: Int] = [
            "minggu": 1, "ahad": 1, "senin": 2, "selasa": 3, "rabu": 4, "kamis": 5, "jumat": 6, "jum'at": 6, "sabtu": 7,
            "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7,
        ]
        let months: [String: Int] = [
            "jan": 1, "januari": 1, "january": 1, "feb": 2, "februari": 2, "february": 2, "mar": 3, "maret": 3, "march": 3,
            "apr": 4, "april": 4, "mei": 5, "may": 5, "jun": 6, "juni": 6, "june": 6, "jul": 7, "juli": 7, "july": 7,
            "agu": 8, "agt": 8, "agustus": 8, "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9,
            "okt": 10, "oktober": 10, "oct": 10, "october": 10, "nov": 11, "november": 11,
            "des": 12, "desember": 12, "dec": 12, "december": 12,
        ]
        let dayNames = weekdays.keys.sorted { $0.count > $1.count }.joined(separator: "|")
        let monthNames = months.keys.sorted { $0.count > $1.count }.joined(separator: "|")

        // Priority: "!!!", "!!", "!", "penting", "urgent", "prioritas tinggi", "high priority"…
        var prio = 0
        if take(#"(?<!\S)!!!(?!\S)|\b(?:prioritas tinggi|high priority|sangat penting|urgent|mendesak)\b"#) != nil { prio = 1 }
        else if take(#"(?<!\S)!!(?!\S)|\b(?:prioritas sedang|medium priority)\b"#) != nil { prio = 5 }
        else if take(#"(?<!\S)!(?!\S)|\b(?:prioritas rendah|low priority)\b"#) != nil { prio = 9 }
        else if take(#"\b(?:penting|prioritas|important|priority)\b"#) != nil { prio = 1 }

        // Repeat (before weekdays: "setiap minggu" is weekly, not Sunday).
        if take(#"\b(setiap|tiap) hari kerja\b|\bevery weekday\b|\bweekdays\b"#) != nil { rep = .weekdays }
        else if let g = take(#"\b(?:setiap|tiap)\s+(hari|minggu|bulan|tahun)\b"#), let u = g[1] {
            rep = ["hari": .daily, "minggu": .weekly, "bulan": .monthly, "tahun": .yearly][u] ?? .none
        } else if let g = take(#"\bevery\s+(day|week|month|year)\b"#), let u = g[1] {
            rep = ["day": .daily, "week": .weekly, "month": .monthly, "year": .yearly][u] ?? .none
        } else if let g = take(#"\b(daily|weekly|monthly|yearly|harian|mingguan|bulanan|tahunan)\b"#), let u = g[1] {
            rep = ["daily": .daily, "harian": .daily, "weekly": .weekly, "mingguan": .weekly,
                   "monthly": .monthly, "bulanan": .monthly, "yearly": .yearly, "tahunan": .yearly][u] ?? .none
        } else if let g = take(#"\b(?:setiap|tiap|every)\s+(?:hari\s+)?("# + dayNames + #")\b"#), let d = g[1] {
            rep = .weekly; weekday = weekdays[d]
        }

        // Day.
        if take(#"\b(hari ini|today|tonight|malam ini)\b"#) != nil { dayOffset = 0 }
        else if take(#"\b(besok lusa|lusa|day after tomorrow)\b"#) != nil { dayOffset = 2 }
        else if take(#"\b(besok|tomorrow)\b"#) != nil { dayOffset = 1 }
        else if take(#"\b(minggu depan|next week)\b"#) != nil { dayOffset = 7 }
        else if take(#"\b(bulan depan|next month)\b"#) != nil {
            dayOffset = calendar.dateComponents([.day], from: now, to: calendar.date(byAdding: .month, value: 1, to: now)!).day
        }
        if weekday == nil, let g = take(#"\b(?:hari\s+|on\s+|next\s+)?("# + dayNames + #")(?:\s+depan)?\b"#), let d = g[1] {
            weekday = weekdays[d]
        }
        // "20 des", "20 desember 2026", "dec 20"
        if let g = take(#"\b(?:tgl\.?\s*|tanggal\s+)?(\d{1,2})\s+("# + monthNames + #")\.?(?:\s+(\d{4}))?\b"#),
           let d = Int(g[1] ?? ""), let mo = months[g[2] ?? ""] {
            explicitDay = DateComponents(year: Int(g[3] ?? ""), month: mo, day: d)
        } else if let g = take(#"\b("# + monthNames + #")\.?\s+(\d{1,2})(?:,?\s+(\d{4}))?\b"#),
                  let mo = months[g[1] ?? ""], let d = Int(g[2] ?? "") {
            explicitDay = DateComponents(year: Int(g[3] ?? ""), month: mo, day: d)
        } else if let g = take(#"\b(?:tgl\.?\s*|tanggal\s+)?(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2,4}))?\b"#),
                  let d = Int(g[1] ?? ""), let mo = Int(g[2] ?? ""), (1...12).contains(mo), (1...31).contains(d) {
            var y = Int(g[3] ?? "")
            if let yy = y, yy < 100 { y = 2000 + yy }
            explicitDay = DateComponents(year: y, month: mo, day: d)
        } else if let g = take(#"\b(?:tgl\.?|tanggal)\s*(\d{1,2})\b"#), let d = Int(g[1] ?? ""), (1...31).contains(d) {
            explicitDay = DateComponents(day: d)
        }

        // Time: "jam 3 sore", "pukul 15.30", "at 7pm", "7:30pm", "15:30".
        let period = #"(?:\s*(am|pm|a\.m\.|p\.m\.|pagi|siang|sore|malam))?"#
        var g = take(#"\b(?:jam|pukul|pkl\.?|at)\s*(\d{1,2})(?:[:.](\d{2}))?"# + period + #"\b"#)
        if g == nil { g = take(#"\b(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm|pagi|siang|sore|malam)\b"#) }
        if g == nil { g = take(#"(?<![\d/.:-])(\d{1,2})[:.](\d{2})(?![\d/.:-])()"#) }
        if let g, var h = Int(g[1] ?? ""), h < 24 {
            let m = Int(g[2] ?? "") ?? 0
            switch g.count > 3 ? (g[3] ?? "") : "" {
            case "pm", "p.m.": if h < 12 { h += 12 }
            case "am", "a.m.", "pagi": if h == 12 { h = 0 }
            case "siang": if h < 11 { h += 12 }
            case "sore": if h < 12 { h += 12 }
            case "malam": if h >= 5 && h < 12 { h += 12 }
            default: break
            }
            if m < 60 { hour = h; minute = m }
        }

        // Resolve.
        let today = calendar.startOfDay(for: now)
        var day: Date?
        if let c = explicitDay {
            var comps = c
            let cur = calendar.dateComponents([.year, .month], from: now)
            if comps.month == nil { comps.month = cur.month }
            if comps.year == nil { comps.year = cur.year }
            if var d = calendar.date(from: comps) {
                if d < today {   // already past this month / year
                    d = calendar.date(byAdding: c.month == nil ? .month : .year, value: 1, to: d) ?? d
                }
                day = d
            }
        } else if let w = weekday {
            let base = dayOffset.flatMap { calendar.date(byAdding: .day, value: $0, to: today) } ?? today
            day = calendar.nextDate(after: calendar.date(byAdding: .day, value: -1, to: base)!,
                                    matching: DateComponents(weekday: w), matchingPolicy: .nextTime)
        } else if let off = dayOffset {
            day = calendar.date(byAdding: .day, value: off, to: today)
        }

        var result = QuickParse(title: input.trimmingCharacters(in: .whitespacesAndNewlines))
        result.repeatRule = rep
        result.priority = prio
        if let hour {
            var d = day ?? today
            d = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: d) ?? d
            if day == nil && d <= now { d = calendar.date(byAdding: .day, value: 1, to: d) ?? d }
            result.date = d
            result.hasTime = true
        } else if let day {
            result.date = day
        } else if rep != .none {
            result.date = today
        }

        if result.date != nil || rep != .none || prio != 0 {
            var t = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            // Connectors left dangling at the end: "Rapat pada", "Call mom on".
            t = t.replacingOccurrences(of: #"(\s+(pada|di|on|at|by|untuk|,|-))+\s*$"#, with: "",
                                       options: [.regularExpression, .caseInsensitive])
            t = t.trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
            if !t.isEmpty { result.title = t }
        }
        return result
    }
}
