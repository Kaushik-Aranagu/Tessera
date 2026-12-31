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
///   it on for a store kept on disk. Only finished periods are written, newest first; one that failed waits a week.
/// - A file that is there but can't be read (the phone is locked) is never written over. It is read again after the
///   next run, and the daily upkeep waits until every file has been read.
@MainActor
public final class TessUpkeep {
    public static let logFileName = "tess-run-log.json"
    public static let gistFileName = "tess-gists.json"
    public static let keepRuns = 200
    public static let keepDays = 90
    /// What the app writes (his yes, Dec 30): about half a cent on a usual day.
    public static let gistsADay = 8
    /// How long a gist that failed waits before it is asked for again.
    public static let gistRetryAfter: TimeInterval = 7 * 86400

    struct Log: Codable {
        var digests: [RunDigest] = []
        /// The last day the router and the gists had their upkeep.
        var upkeptDay: String?
        /// Node path to when its gist last failed. Optional so a log from before it still reads.
        var gistFailures: [String: Date]?
    }

    public private(set) var router: PyramidRouter
    public private(set) var gists: PyramidGists
    private var log: Log
    /// The files that are there but couldn't be read.
    private var locked: Set<String> = []
    /// The most gists written on one day.
    public var gistsPerDay = 0
    /// Whether a Claude key is saved (presence only). With none, no gist is asked for and none is marked failed.
    var hasKey: () -> Bool = { true }

    private let engine: ActionEngine
    private let trace: RunTrace
    /// Where the three files are kept; nil keeps everything in memory.
    private let folder: URL?

    public init(engine: ActionEngine, trace: RunTrace, folder: URL?) {
        self.engine = engine
        self.trace = trace
        self.folder = folder
        let keptRouter = Self.read(PyramidRouter.self, folder?.appendingPathComponent(PyramidRouter.fileName))
        let keptGists = Self.read(PyramidGists.self, folder?.appendingPathComponent(Self.gistFileName))
        let keptLog = Self.read(Log.self, folder?.appendingPathComponent(Self.logFileName))
        router = keptRouter.value ?? PyramidRouter()
        gists = keptGists.value ?? PyramidGists()
        log = keptLog.value ?? Log()
        if keptRouter.locked {
            locked.insert(PyramidRouter.fileName)
        }
        if keptGists.locked {
            locked.insert(Self.gistFileName)
        }
        if keptLog.locked {
            locked.insert(Self.logFileName)
        }
    }

    /// Reads again what couldn't be read before. Runs learned meanwhile are added to the kept log.
    private func readLocked() {
        guard let folder, !locked.isEmpty else { return }
        if locked.contains(PyramidRouter.fileName) {
            let kept = Self.read(PyramidRouter.self, folder.appendingPathComponent(PyramidRouter.fileName))
            if !kept.locked {
                router = kept.value ?? router
                locked.remove(PyramidRouter.fileName)
            }
        }
        if locked.contains(Self.gistFileName) {
            let kept = Self.read(PyramidGists.self, folder.appendingPathComponent(Self.gistFileName))
            if !kept.locked {
                gists = kept.value ?? gists
                locked.remove(Self.gistFileName)
            }
        }
        if locked.contains(Self.logFileName) {
            let kept = Self.read(Log.self, folder.appendingPathComponent(Self.logFileName))
            if !kept.locked {
                if var disk = kept.value {
                    disk.digests += log.digests
                    log = disk
                }
                locked.remove(Self.logFileName)
            }
        }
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
        readLocked()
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
        // A deleted or changed thing's words leave the summaries after this run, not tomorrow.
        if gists != PyramidGists() {
            var fresh = gists
            fresh.keepFresh(in: run.pyramid())
            if fresh != gists {
                gists = fresh
                saveGists()
            }
        }
        let day = Self.day(now, calendar: calendar)
        let due = locked.isEmpty && log.upkeptDay != day
        if due {
            log.upkeptDay = day
        }
        // Written before the upkeep, so an app closed while gists are being written doesn't pay for the day again.
        saveLog()
        if due {
            await upkeep(run)
        }
    }

    /// Once a day: the router forgets words that are walled now and fades year weights, then gists are written if
    /// asked for.
    private func upkeep(_ run: TessRun) async {
        let pyramid = run.pyramid()
        let lastKg = BodyWeight.lastKg(in: engine.store)
        let store = engine.store
        router.night(in: pyramid) { PyramidTerms.isWalled($0, lastWeightKg: lastKg, store: store) }
        saveRouter()
        await writeGists(pyramid, run: run)
    }

    private func writeGists(_ pyramid: MemoryPyramid, run: TessRun) async {
        guard gistsPerDay > 0, hasKey() else { return }
        let now = run.now()
        let distiller = PyramidDistiller(door: run.door)
        let policy = run.door.policy()
        var failures = (log.gistFailures ?? [:]).filter { now.timeIntervalSince($0.value) < Self.gistRetryAfter }
        var sent = 0
        for path in Self.toWrite(pyramid, gists: gists, policy: policy, now: now, calendar: run.calendar)
            where failures[path] == nil
        {
            guard sent < gistsPerDay else { break }
            switch await distiller.write(path, in: pyramid, gists: gists, policy: policy).result {
            case let .success(gist):
                sent += 1
                gists[path, gist.policy] = gist
                saveGists()
            case .failure(.nothingToRead):
                continue
            case .failure(.nothingBacked), .failure(.noReply(.other)), .failure(.noReply(.refused)):
                // The node itself didn't work out: it waits, so it can't cost every day or hold the rest back.
                sent += 1
                failures[path] = now
                log.gistFailures = failures
                saveLog()
            case .failure(.noReply(.timeout)):
                // It may have been paid for: it waits, so it isn't first again tomorrow. Nothing more today.
                failures[path] = now
                log.gistFailures = failures
                saveLog()
                return
            case .failure(.noReply):
                // No network, a bad key, the cap: nothing about this node, and the next would fare no better.
                return
            }
        }
    }

    /// The stale nodes worth paying for: only finished periods (one that holds today changes with the next thing he
    /// does, and its gist would never be shown), children before parents, newest first.
    static func toWrite(_ pyramid: MemoryPyramid, gists: PyramidGists, policy: DoorPolicy, now: Date,
                        calendar: Calendar) -> [String]
    {
        let today = PyramidLeaf(id: "today", at: now, kind: "today", text: "")
        let unfinished = Set(MemoryPyramid(leaves: [today], calendar: calendar).nodes.keys)
        func rank(_ path: String) -> Int {
            switch pyramid.nodes[path]?.level {
            case .day?: 0
            case .week?, .month?: 1
            case .year?: 2
            default: 3
            }
        }
        return gists.stale(in: pyramid, policy: policy)
            .filter { !unfinished.contains($0) }
            .sorted { rank($0) == rank($1) ? $0 > $1 : rank($0) < rank($1) }
    }

    private func saveGists() {
        guard !locked.contains(Self.gistFileName) else { return }
        Self.write(gists, folder?.appendingPathComponent(Self.gistFileName))
    }

    private func saveLog() {
        guard !locked.contains(Self.logFileName) else { return }
        Self.write(log, folder?.appendingPathComponent(Self.logFileName))
    }

    private func saveRouter() {
        guard let folder, !locked.contains(PyramidRouter.fileName) else { return }
        router.save(to: folder.appendingPathComponent(PyramidRouter.fileName))
    }

    static func day(_ date: Date, calendar: Calendar) -> String {
        // His day turns at 4 am.
        let shifted = calendar.date(byAdding: .hour, value: -4, to: date) ?? date
        let parts = calendar.dateComponents([.year, .month, .day], from: shifted)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    /// `locked`: the file is there but couldn't be read. One that reads but doesn't decode is damaged, and may be
    /// written over.
    private static func read<Value: Decodable>(_: Value.Type, _ url: URL?) -> (value: Value?, locked: Bool) {
        guard let url else { return (nil, false) }
        guard let data = try? Data(contentsOf: url) else {
            return (nil, FileManager.default.fileExists(atPath: url.path))
        }
        return (try? JSONDecoder().decode(Value.self, from: data), false)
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
