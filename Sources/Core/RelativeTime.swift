import Foundation

/// クリップボード履歴の行に出す経過時間（純粋関数）。行の右端に収まるよう短く書く
enum RelativeTime {
    /// 1 分未満は "now"、以降は "5m" / "2h" / "3d"（履歴は 3 か月で消えるので週・月の単位は使わない）
    static func short(since date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "now" }
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        return "\(hours / 24)d"
    }
}
