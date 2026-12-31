import Foundation
import TesseraCore

/// A run that just ended, as far as memory needs it. The ask's words go only to the router's wall (`PyramidTerms`)
/// and are never kept.
public struct TessRunEnd: Sendable {
    public var runID: UUID
    public var ask: String
    public var reading: RunDigest.Reading
    public var answered: Bool
    /// The last node `zoom` opened in the run; nil when it opened none.
    public var zoomed: String?
}

/// What Tess keeps between asks so the next one starts smarter, all of it on the phone: the router that names where a
/// zoom starts, the gists of her pyramid, and her run memory (a digest of each run, from which her tool paths are
/// learned). `TessLive` owns one and hangs it on its `TessRun`; nothing here needs a night task, since the daily
/// upkeep runs after the first ask of a new day.
///
/// - The router learns from a run that answered, read no page, and opened a node with `zoom`: the last node opened
///   stands for the one the answer rests on.
/// - A digest holds tool names, outcomes and counts only (`RunDigest`).
/// - Writing gists calls Claude through the Door (its cap and sent log), at most `gistsPerDay` a day. `TessLive` turns
///   it on for a store kept on disk.
@MainActor
public final class TessUpkeep {
    public static let logFileName = "tess-run-log.json"
    public static let gistFileName = "tess-gists.json"
    public static let keepRuns = 200
    public static let keepDays = 90
    /// What the app writes (his yes, Dec 30): about half a cent on a usual day.
    public static let gistsADay = 8

    struct Log: Codable {
        var digests: [RunDigest] = []
        /// The last day the router and the gists had their upkeep.
        var upkeptDay: String?
    }

    public private(set) var router: PyramidRouter
    public private(set) var gists: PyramidGists
    private var log: Log
    /// The most gists written on one day.
    public var gistsPerDay = 0

    private let engine: ActionEngine
    private let trace: RunTrace
    /// Where the three files are kept; nil keeps everything in memory.
    private let folder: URL?

    public init(engine: ActionEngine, trace: RunTrace, folder: URL?) {
        self.engine = engine
        self.trace = trace
        self.folder = folder
        router = PyramidRouter.load(from: folder?.appendingPathComponent(PyramidRouter.fileName))
        gists = Self.read(PyramidGists.self, folder?.appendingPathComponent(Self.gistFileName)) ?? PyramidGists()
        log = Self.read(Log.self, folder?.appendingPathComponent(Self.logFileName)) ?? Log()
    }

    public var digests: [RunDigest] {
        log.digests
    }

    /// The tool paths that answered, learned from the digests kept, so a run is never counted twice and one that
    /// drops out of the log drops out of the book.
    public var procedures: ProcedureBook {
        var book = ProcedureBook()
        for digest in log.digests {
            book.learn(digest)
        }
        return book
    }

    /// Hangs this memory on a run: the router, the gists, her past runs as leaves and as a hint, and the learning.
    public func attach(to run: TessRun) {
        run.pyramidRouter = { self.router }
        run.pyramidGists = { self.gists }
        // Only a run that used a tool or got no answer says anything a later ask could use.
        run.pyramidRuns = { [weak run] in
            let kept = self.log.digests.filter { !$0.path.isEmpty || !$0.answered }
            return MemoryPyramid.leaves(runs: kept, now: run?.now() ?? .now)
        }
        run.procedureHint = { self.procedures.hint(for: $0) }
        run.onRunEnd = { [weak run] end in
            guard let run else { return }
            await self.ran(end, in: run)
        }
    }

    /// One run's learning, after its reply is out.
    func ran(_ end: TessRunEnd, in run: TessRun) async {
        let now = run.now(), calendar = run.calendar
        if let digest = await RunDigest.make(runID: end.runID, spans: trace.all(), reading: end.reading) {
            log.digests.removeAll { $0.runID == digest.runID }
            log.digests.append(digest)
            let oldest = calendar.date(byAdding: .day, value: -Self.keepDays, to: now) ?? .distantPast
            log.digests = Array(log.digests.filter { $0.at >= oldest }.suffix(Self.keepRuns))
            run.forgetPyramid()
        }
        if end.answered, !end.reading.untrusted, let cited = end.zoomed,
           let terms = PyramidTerms.walled(end.ask, now: now, calendar: calendar, store: engine.store),
           router.learn(terms, cited: cited, in: run.pyramid(), policy: run.door.policy()) > 0
        {
            saveRouter()
        }
        let day = Self.day(now, calendar: calendar)
        let due = log.upkeptDay != day
        if due {
            log.upkeptDay = day
        }
        // Written before the upkeep, so an app closed while gists are being written doesn't pay for the day again.
        Self.write(log, folder?.appendingPathComponent(Self.logFileName))
        if due {
            await upkeep(run)
        }
    }

    /// Once a day: the router forgets words that are walled now and fades year weights, gists of nodes that changed
    /// or went are dropped (so a deleted thing's words don't stay on disk), then new ones are written if asked for.
    private func upkeep(_ run: TessRun) async {
        let pyramid = run.pyramid()
        let lastKg = BodyWeight.lastKg(in: engine.store)
        let store = engine.store
        router.night(in: pyramid) { PyramidTerms.isWalled($0, lastWeightKg: lastKg, store: store) }
        saveRouter()
        gists.keepFresh(in: pyramid)
        saveGists()
        let distiller = PyramidDistiller(door: run.door)
        let policy = run.door.policy()
        // Lowest level first, so a node reads its children's gists. Each is kept as soon as it is paid for.
        for path in gists.stale(in: pyramid, policy: policy).prefix(max(0, gistsPerDay)) {
            if let gist = await distiller.distill(path, in: pyramid, gists: gists, policy: policy) {
                gists[path, gist.policy] = gist
                saveGists()
            }
        }
    }

    private func saveGists() {
        Self.write(gists, folder?.appendingPathComponent(Self.gistFileName))
    }

    private func saveRouter() {
        guard let folder else { return }
        router.save(to: folder.appendingPathComponent(PyramidRouter.fileName))
    }

    static func day(_ date: Date, calendar: Calendar) -> String {
        // His day turns at 4 am.
        let shifted = calendar.date(byAdding: .hour, value: -4, to: date) ?? date
        let parts = calendar.dateComponents([.year, .month, .day], from: shifted)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    private static func read<Value: Decodable>(_: Value.Type, _ url: URL?) -> Value? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    /// Written excluded from backups and, on the phone, locked with the device.
    private static func write(_ value: some Encodable, _ url: URL?) {
        guard let url, let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
            try? data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
            try? data.write(to: url, options: [.atomic])
        #endif
        var excluded = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? excluded.setResourceValues(values)
    }
}
