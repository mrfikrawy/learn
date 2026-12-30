import Foundation

/// The point rules of section 8.
public enum Points {
    public static let lesson = 50
    public static let perHint = 8
    public static let solutionCost = 20
    public static let lessonFloor = 20
    public static let quiz = 5
    public static let floorTest = 150
    public static let mission = 200

    public static func forLesson(hintsUsed: Int, sawSolution: Bool) -> Int {
        let raw = lesson - perHint * max(0, hintsUsed) - (sawSolution ? solutionCost : 0)
        return max(lessonFloor, raw)
    }
}

/// Reviews come back after 1, 3, 7 and 21 days. A miss starts again at day 1.
public enum Reviews {
    public static let intervals = [1, 3, 7, 21]

    public static func first(after date: Date) -> ReviewState {
        ReviewState(box: 0, due: add(days: intervals[0], to: date))
    }

    /// The state after a review on `date`. After the last interval the lesson leaves the cycle.
    public static func next(_ state: ReviewState, passed: Bool, on date: Date) -> ReviewState? {
        guard passed else { return first(after: date) }
        let box = state.box + 1
        guard box < intervals.count else { return nil }
        return ReviewState(box: box, due: add(days: intervals[box], to: date))
    }

    static func add(days: Int, to date: Date) -> Date {
        Calendar.gregorianUTC.date(byAdding: .day, value: days, to: date) ?? date
    }
}

/// The one thing the activity area offers.
public enum NextStep: Hashable, Sendable {
    case review(lessonID: String)
    case lesson(lessonID: String)
    case floorTest(floor: Int, testID: String)
    case mission(floor: Int)
    case towerFinished
}

public struct Course: Sendable {
    public var tower: Tower

    public init(tower: Tower) {
        self.tower = tower
    }

    /// A lesson passes when all its checks pass. The next floor opens after both test tasks and
    /// the mission; a look-ahead pass opens a floor's lessons early.
    public func isOpen(floor number: Int, in progress: TowerProgress) -> Bool {
        guard let index = tower.floors.firstIndex(where: { $0.n == number }) else { return false }
        if index == 0 || progress.lookAhead.contains(number) { return true }
        return isComplete(tower.floors[index - 1], in: progress)
    }

    public func isComplete(_ floor: Floor, in progress: TowerProgress) -> Bool {
        let tests = Set(floor.test.map(\.id))
        let passed = progress.tests[floor.n] ?? []
        let missionDone = floor.mission == nil || progress.missions.contains(floor.n)
        let lessonsDone = floor.lessons.allSatisfy { progress.lessons[$0.id]?.passed == true }
        return lessonsDone && tests.isSubset(of: passed) && missionDone
    }

    /// Reviews that are due (three at most), then the current lesson, the floor test, the mission.
    public func nextSteps(in progress: TowerProgress, now: Date) -> [NextStep] {
        let due = progress.reviews
            .filter { $0.value.due <= now }
            .sorted { ($0.value.due, $0.key) < ($1.value.due, $1.key) }
            .prefix(3)
            .map { NextStep.review(lessonID: $0.key) }
        return Array(due) + [currentStep(in: progress)]
    }

    public func nextStep(in progress: TowerProgress, now: Date) -> NextStep {
        nextSteps(in: progress, now: now).first ?? .towerFinished
    }

    func currentStep(in progress: TowerProgress) -> NextStep {
        for floor in tower.floors where isOpen(floor: floor.n, in: progress) {
            if let lesson = floor.lessons.first(where: { progress.lessons[$0.id]?.passed != true }) {
                return .lesson(lessonID: lesson.id)
            }
            let passed = progress.tests[floor.n] ?? []
            if let test = floor.test.first(where: { !passed.contains($0.id) }) {
                return .floorTest(floor: floor.n, testID: test.id)
            }
            if floor.mission != nil, !progress.missions.contains(floor.n) {
                return .mission(floor: floor.n)
            }
        }
        return .towerFinished
    }
}

/// Recording what happened, so that points, reviews and the next step stay consistent.
public extension TowerProgress {
    mutating func recordHint(lessonID: String) {
        lessons[lessonID, default: LessonRecord()].hintsUsed += 1
    }

    mutating func recordSolutionSeen(lessonID: String) {
        lessons[lessonID, default: LessonRecord()].sawSolution = true
    }

    mutating func recordRun(lessonID: String, passed: Bool, now: Date) {
        var record = lessons[lessonID, default: LessonRecord()]
        record.tries += 1
        if passed, !record.passed {
            record.passed = true
            record.finishedAt = now
            record.points = Points.forLesson(hintsUsed: record.hintsUsed, sawSolution: record.sawSolution)
            reviews[lessonID] = Reviews.first(after: now)
        }
        lessons[lessonID] = record
    }

    mutating func recordQuiz(lessonID: String, correct: Bool) {
        guard correct else { return }
        lessons[lessonID, default: LessonRecord()].quizPoints = Points.quiz
    }

    mutating func recordReview(lessonID: String, passed: Bool, now: Date) {
        guard let state = reviews[lessonID] else { return }
        reviews[lessonID] = Reviews.next(state, passed: passed, on: now)
    }

    mutating func recordTest(floor: Int, testID: String) {
        if tests[floor, default: []].insert(testID).inserted {
            bonusPoints += Points.floorTest
        }
    }

    mutating func recordMission(floor: Int) {
        if missions.insert(floor).inserted {
            bonusPoints += Points.mission
        }
    }
}
