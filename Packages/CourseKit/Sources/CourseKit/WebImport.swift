import Foundation

/// Progress exported from the web course:
/// `{done:{"w3l2":{t,tr,h,sol,xp}}, rev:{"w3l2":{b,d}}, tests:{"3":{ok}}, mis:{"3":{ok}}}`.
/// `w3l2` is `py-03-2`; `t` and `d` are times in milliseconds; `b` is the review box.
public enum WebProgressImport {
    struct Export: Decodable {
        struct Done: Decodable {
            var t: Double?
            var tr: Int?
            var h: Int?
            var sol: Int?
            var xp: Int?
        }

        struct Review: Decodable {
            var b: Int?
            var d: Double?
        }

        struct Passed: Decodable {
            var ok: Bool?
        }

        var done: [String: Done]?
        var rev: [String: Review]?
        var tests: [String: Passed]?
        var mis: [String: Passed]?
    }

    public enum ImportError: Error, Equatable, CustomStringConvertible {
        case notWebProgress(String)

        public var description: String {
            switch self {
            case .notWebProgress(let reason):
                "This file does not look like progress exported from the web course (\(reason))."
            }
        }
    }

    /// `w3l2` to `py-03-2`; anything else is returned as nil.
    public static func lessonID(webKey: String) -> String? {
        let parts = webKey.dropFirst().split(separator: "l", maxSplits: 1)
        guard webKey.first == "w", parts.count == 2, let week = Int(parts[0]), let lesson = Int(parts[1]) else {
            return nil
        }
        return String(format: "py-%02d-%d", week, lesson)
    }

    /// Merges the web progress into `progress.python`. Lessons the tower does not have are
    /// listed in `skipped` and change nothing.
    public static func merge(
        _ data: Data, into progress: inout ProgressFile, tower: Tower
    ) throws -> (imported: Int, skipped: [String]) {
        let export: Export
        do {
            export = try JSONDecoder().decode(Export.self, from: data)
        } catch {
            throw ImportError.notWebProgress(String(describing: error))
        }
        guard export.done != nil || export.rev != nil else {
            throw ImportError.notWebProgress("it has neither done nor rev")
        }
        var python = progress[.python]
        var imported = 0
        var skipped: [String] = []
        for (key, done) in export.done ?? [:] {
            guard let id = lessonID(webKey: key), tower.lesson(id) != nil else {
                skipped.append(key)
                continue
            }
            let hints = done.h ?? 0
            let solution = (done.sol ?? 0) == 1
            python.lessons[id] = LessonRecord(
                passed: true,
                hintsUsed: hints,
                sawSolution: solution,
                tries: done.tr ?? 1,
                points: done.xp ?? Points.forLesson(hintsUsed: hints, sawSolution: solution),
                finishedAt: done.t.map { Date(timeIntervalSince1970: $0 / 1000) }
            )
            imported += 1
        }
        for (key, review) in export.rev ?? [:] {
            guard let id = lessonID(webKey: key), let due = review.d else { continue }
            python.reviews[id] = ReviewState(
                box: min(max(review.b ?? 0, 0), Reviews.intervals.count - 1),
                due: Date(timeIntervalSince1970: due / 1000)
            )
        }
        for (floorKey, test) in export.tests ?? [:] where test.ok == true {
            guard let number = Int(floorKey), let floor = tower.floor(number) else { continue }
            for item in floor.test {
                python.recordTest(floor: number, testID: item.id)
            }
        }
        for (floorKey, mission) in export.mis ?? [:] where mission.ok == true {
            if let number = Int(floorKey), tower.floor(number) != nil {
                python.recordMission(floor: number)
            }
        }
        progress[.python] = python
        return (imported, skipped.sorted())
    }
}
