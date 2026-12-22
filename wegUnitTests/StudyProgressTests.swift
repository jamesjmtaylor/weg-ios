import XCTest
@testable import weg_ios

final class StudyProgressTests: XCTestCase {
    func testWrongAnswerIsFinalUntilAdvancing() {
        var progress = StudyProgress()

        XCTAssertFalse(progress.advance(questionCount: 2))
        progress.answer(isCorrect: false)
        progress.answer(isCorrect: true)
        progress.timeOut()

        XCTAssertEqual(progress.feedback, .incorrect)
        XCTAssertEqual(progress.questionIndex, 0)
        XCTAssertEqual(progress.answeredCount, 1)
        XCTAssertEqual(progress.score, 0)

        XCTAssertFalse(progress.advance(questionCount: 2))
        XCTAssertEqual(progress.questionIndex, 1)
        XCTAssertNil(progress.feedback)
    }

    func testCorrectAnswerAndTimeoutCountOncePerQuestion() {
        var progress = StudyProgress()

        progress.answer(isCorrect: true)
        progress.timeOut()
        XCTAssertEqual(progress.feedback, .correct)
        XCTAssertEqual(progress.score, 100)
        XCTAssertFalse(progress.advance(questionCount: 2))

        progress.timeOut()
        progress.answer(isCorrect: true)
        XCTAssertEqual(progress.feedback, .timedOut)
        XCTAssertEqual(progress.answeredCount, 2)
        XCTAssertEqual(progress.score, 50)

        XCTAssertTrue(progress.advance(questionCount: 2))
        XCTAssertTrue(progress.isComplete)
        XCTAssertFalse(progress.advance(questionCount: 2))
        XCTAssertEqual(progress.answeredCount, 2)
    }

    func testLastIncorrectAnswerRequiresAdvancingToComplete() {
        var progress = StudyProgress()

        progress.answer(isCorrect: false)
        XCTAssertFalse(progress.isComplete)
        XCTAssertEqual(progress.feedback, .incorrect)
        XCTAssertTrue(progress.advance(questionCount: 1))
        progress.answer(isCorrect: true)
        XCTAssertTrue(progress.isComplete)
        XCTAssertEqual(progress.answeredCount, 1)
        XCTAssertEqual(progress.score, 0)
    }
}
