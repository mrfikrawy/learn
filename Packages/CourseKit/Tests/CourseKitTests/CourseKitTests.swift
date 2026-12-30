import Foundation
import Testing
@testable import CourseKit

let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // CourseKitTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // CourseKit
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

func pythonTower() throws -> Tower {
    try ContentLoader.pythonTower(in: repository.appending(path: "content/python"))
}

@Suite("Content")
struct ContentTests {
    @Test func pythonTowerHasEverything() throws {
        let tower = try pythonTower()
        #expect(tower.floors.count == 26)
        #expect(tower.floors.map(\.lessons.count).reduce(0, +) == 137)
        #expect(tower.floors.map(\.test.count).reduce(0, +) == 52)
        #expect(tower.floors.compactMap(\.mission).count == 26)
        let all = tower.floors.flatMap { $0.lessons + $0.test }
        #expect(all.filter { $0.kind == .code }.count == 143)
        #expect(all.filter { $0.runsWithoutServices }.count == 94)
        #expect(Set(all.map(\.id)).count == all.count, "lesson ids are unique")
    }

    @Test func everyCodeTaskHasStarterSolutionAndChecks() throws {
        let tower = try pythonTower()
        for item in tower.floors.flatMap({ $0.lessons + $0.test }) where item.kind == .code {
            let work = try #require(item.work, "\(item.id) has no exercise")
            #expect(work.starter?.isEmpty == false, "\(item.id) starter")
            #expect(work.solution?.isEmpty == false, "\(item.id) solution")
            #expect(work.checks?.isEmpty == false, "\(item.id) checks")
        }
    }

    @Test func swiftUIPlanAndSampleLesson() throws {
        let folder = repository.appending(path: "content/swiftui")
        let plan = try ContentLoader.swiftUIPlan(in: folder)
        #expect(plan.floors.count == 20)
        #expect(plan.floors.map(\.lessons.count).reduce(0, +) == 100)
        let sample = try ContentLoader.swiftUILesson(at: folder.appending(path: "floor-03-lesson-2.json"))
        #expect(sample.id == "sw-03-2")
        #expect(sample.exercise.entry == "FilterView()")
        #expect(sample.exercise.hints?.count == 3)
        #expect(sample.exercise.checkLabels?.count == 3)
    }

    @Test func plainStringsDecodeInBothLanguages() throws {
        let text = try JSONDecoder().decode(LocalizedText.self, from: Data(#""Fix the card""#.utf8))
        #expect(text.text(.arabic) == "Fix the card")
        #expect(text.text(.english) == "Fix the card")
    }

    @Test func missingFileSaysWhatToDo() {
        #expect(throws: ContentError.missingFile("index.json")) {
            try ContentLoader.pythonTower(in: URL(fileURLWithPath: "/nonexistent-towers-folder"))
        }
    }

    @Test func levelsFollowPoints() throws {
        let tower = try pythonTower()
        #expect(tower.level(for: 0)?.title.en == "Site visitor")
        #expect(tower.level(for: 149)?.title.en == "Site visitor")
        #expect(tower.level(for: 150)?.title.en == "Trainee")
        #expect(tower.level(for: 100_000)?.title.en == "Architect 2040")
    }
}

@Suite("Points")
struct PointsTests {
    @Test(arguments: [
        (0, false, 50), (1, false, 42), (2, false, 34), (3, false, 26),
        (3, true, 20), (0, true, 30), (10, false, 20),
    ])
    func lessonPoints(hints: Int, solution: Bool, expected: Int) {
        #expect(Points.forLesson(hintsUsed: hints, sawSolution: solution) == expected)
    }

    @Test func recordingAPassGivesPointsOnce() {
        var progress = TowerProgress()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        progress.recordHint(lessonID: "py-01-1")
        progress.recordRun(lessonID: "py-01-1", passed: false, now: now)
        progress.recordRun(lessonID: "py-01-1", passed: true, now: now)
        progress.recordRun(lessonID: "py-01-1", passed: true, now: now)
        progress.recordQuiz(lessonID: "py-01-1", correct: true)
        #expect(progress.lessons["py-01-1"]?.tries == 3)
        #expect(progress.points == 42 + 5)
        progress.recordTest(floor: 1, testID: "py-01-test-1")
        progress.recordTest(floor: 1, testID: "py-01-test-1")
        progress.recordMission(floor: 1)
        #expect(progress.points == 47 + 150 + 200)
    }
}

@Suite("Reviews")
struct ReviewTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func days(_ n: Int) -> Date { start.addingTimeInterval(Double(n) * 86_400) }

    @Test func intervalsAreOneThreeSevenTwentyOne() throws {
        var state = Reviews.first(after: start)
        #expect(state.due == days(1))
        state = try #require(Reviews.next(state, passed: true, on: days(1)))
        #expect(state.due == days(4))
        state = try #require(Reviews.next(state, passed: true, on: days(4)))
        #expect(state.due == days(11))
        state = try #require(Reviews.next(state, passed: true, on: days(11)))
        #expect(state.due == days(32))
        #expect(Reviews.next(state, passed: true, on: days(32)) == nil)
    }

    @Test func aMissStartsAgainAtDayOne() {
        let state = ReviewState(box: 2, due: days(11))
        #expect(Reviews.next(state, passed: false, on: days(11)) == ReviewState(box: 0, due: days(12)))
    }
}

@Suite("Next step")
struct NextStepTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func startsWithTheFirstLesson() throws {
        let course = Course(tower: try pythonTower())
        #expect(course.nextStep(in: TowerProgress(), now: now) == .lesson(lessonID: "py-01-1"))
    }

    @Test func thenTheFloorTestThenTheMissionThenTheNextFloor() throws {
        let tower = try pythonTower()
        let course = Course(tower: tower)
        var progress = TowerProgress()
        let first = try #require(tower.floor(1))
        for lesson in first.lessons {
            progress.recordRun(lessonID: lesson.id, passed: true, now: now)
        }
        #expect(course.nextStep(in: progress, now: now) == .floorTest(floor: 1, testID: first.test[0].id))
        #expect(!course.isOpen(floor: 2, in: progress))
        for test in first.test {
            progress.recordTest(floor: 1, testID: test.id)
        }
        #expect(course.nextStep(in: progress, now: now) == .mission(floor: 1))
        progress.recordMission(floor: 1)
        #expect(course.isOpen(floor: 2, in: progress))
        #expect(course.nextStep(in: progress, now: now) == .lesson(lessonID: "py-02-1"))
    }

    @Test func dueReviewsComeFirstThreeAtMost() throws {
        let course = Course(tower: try pythonTower())
        var progress = TowerProgress()
        for (offset, id) in ["py-01-1", "py-01-2", "py-01-3", "py-01-4"].enumerated() {
            progress.reviews[id] = ReviewState(box: 0, due: now.addingTimeInterval(Double(-offset)))
        }
        progress.reviews["py-01-5"] = ReviewState(box: 0, due: now.addingTimeInterval(60))
        let steps = course.nextSteps(in: progress, now: now)
        #expect(steps.count == 4)
        #expect(steps.prefix(3) == [
            .review(lessonID: "py-01-4"), .review(lessonID: "py-01-3"), .review(lessonID: "py-01-2"),
        ])
    }

    @Test func lookAheadOpensAFloorEarly() throws {
        let course = Course(tower: try pythonTower())
        var progress = TowerProgress()
        progress.lookAhead.insert(3)
        #expect(course.isOpen(floor: 3, in: progress))
        #expect(!course.isOpen(floor: 2, in: progress))
    }
}

@Suite("Progress file")
struct ProgressStoreTests {
    func temporaryStore() throws -> ProgressStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "towers-test-\(UUID().uuidString)")
        return ProgressStore(folder: folder)
    }

    @Test func savesAndLoadsWithNoFileMeaningAFreshStart() throws {
        let store = try temporaryStore()
        #expect(try store.load() == ProgressFile())
        var progress = ProgressFile()
        progress[.python].recordRun(lessonID: "py-01-1", passed: true, now: Date(timeIntervalSince1970: 1_800_000_000))
        try store.save(progress, now: Date(timeIntervalSince1970: 1_800_000_000))
        let loaded = try store.load()
        #expect(loaded[.python].lessons["py-01-1"]?.passed == true)
        let text = try String(contentsOf: store.file, encoding: .utf8)
        #expect(text.contains("\"python\""), "towers are keys of a JSON object")
    }

    @Test func keepsOneBackupPerDayForThirtyDays() throws {
        let store = try temporaryStore()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for day in 0 ..< 40 {
            try store.save(ProgressFile(), now: start.addingTimeInterval(Double(day) * 86_400))
            try store.save(ProgressFile(), now: start.addingTimeInterval(Double(day) * 86_400 + 60))
        }
        let days = try store.backupDays()
        #expect(days.count == 31)
        #expect(days.last == "progress-\(ProgressStore.day(start.addingTimeInterval(39 * 86_400))).json")
    }

    @Test func aBrokenFileSaysWhereTheBackupIs() throws {
        let store = try temporaryStore()
        try FileManager.default.createDirectory(at: store.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: store.file)
        #expect(throws: ProgressError.self) { try store.load() }
    }
}

@Suite("Web import")
struct WebImportTests {
    @Test func webKeysBecomeLessonIDs() {
        #expect(WebProgressImport.lessonID(webKey: "w3l2") == "py-03-2")
        #expect(WebProgressImport.lessonID(webKey: "w12l5") == "py-12-5")
        #expect(WebProgressImport.lessonID(webKey: "x3l2") == nil)
    }

    @Test func importsLessonsReviewsTestsAndMissions() throws {
        let tower = try pythonTower()
        let json = #"""
        {"done": {"w1l1": {"t": 1800000000000, "tr": 2, "h": 1, "sol": 0, "xp": 42}, "w99l1": {"t": 1}},
         "rev": {"w1l1": {"b": 1, "d": 1800259200000}},
         "tests": {"1": {"ok": true}}, "mis": {"1": {"ok": true}}}
        """#
        var progress = ProgressFile()
        let result = try WebProgressImport.merge(Data(json.utf8), into: &progress, tower: tower)
        #expect(result.imported == 1)
        #expect(result.skipped == ["w99l1"])
        let python = progress[.python]
        #expect(python.lessons["py-01-1"]?.points == 42)
        #expect(python.reviews["py-01-1"]?.box == 1)
        #expect(python.tests[1]?.count == 2)
        #expect(python.missions == [1])
    }
}
