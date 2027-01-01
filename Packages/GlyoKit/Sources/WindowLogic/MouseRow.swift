/// The mice at the top of the window, from the widest way to show them to the narrowest. The window takes the first that
/// fits beside what must always be there. Every mouse in the row has its name: without one, they all look the same.
public struct MouseRow: Hashable, Sendable {
    public enum Names: Sendable { case whole, short, shorter }
    /// Which mice stand in the row. The others are in a list behind "2 more".
    public let shown: [Int]
    public let hidden: Int
    public let names: Names

    public static let most = 4

    public static func narrowing(count: Int, picked: Int?) -> [MouseRow] {
        guard count > 0 else { return [] }
        let most = min(count, most)
        func row(_ n: Int, _ names: Names) -> MouseRow {
            var shown = Array(0..<n)
            if let picked, picked < count, !shown.contains(picked) { shown[n - 1] = picked }
            return MouseRow(shown: shown, hidden: count - n, names: names)
        }
        return [Names.whole, .short, .shorter].map { row(most, $0) } + (1..<most).reversed().map { row($0, .shorter) }
    }
}
