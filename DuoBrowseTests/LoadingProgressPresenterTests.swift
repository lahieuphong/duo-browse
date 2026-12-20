import XCTest
@testable import DuoBrowse

/// Hẹn giờ thủ công: kiểm thử tự quyết định lúc nào "hết 140 ms", không phụ thuộc đồng hồ thật.
@MainActor
private final class ManualScheduler {
    private struct Job {
        var id: Int
        var delay: TimeInterval
        var work: @MainActor () -> Void
    }

    private var jobs: [Job] = []
    private var nextID = 0
    private(set) var cancelledCount = 0

    var pendingCount: Int { jobs.count }
    var lastDelay: TimeInterval? { jobs.last?.delay }

    func schedule(_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) -> () -> Void {
        nextID += 1
        let id = nextID
        jobs.append(Job(id: id, delay: delay, work: work))
        return { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let index = self.jobs.firstIndex(where: { $0.id == id }) else { return }
                self.jobs.remove(at: index)
                self.cancelledCount += 1
            }
        }
    }

    /// Chạy mọi việc đang hẹn, như thể đã hết thời gian chờ.
    func fire() {
        let due = jobs
        jobs.removeAll()
        due.forEach { $0.work() }
    }
}

@MainActor
final class LoadingProgressPresenterTests: XCTestCase {
    private var scheduler: ManualScheduler!
    private var presenter: LoadingProgressPresenter!
    private var displays: [LoadingProgressPresenter.Display] = []

    override func setUp() async throws {
        scheduler = ManualScheduler()
        let scheduler = scheduler!
        presenter = LoadingProgressPresenter(delay: 0.14) { delay, work in scheduler.schedule(delay, work) }
        displays = []
        presenter.onDisplay = { [weak self] display in self?.displays.append(display) }
    }

    func testDelayIsWithin120And160Milliseconds() {
        XCTAssertGreaterThanOrEqual(Design.Duration.progressDelay, 0.12)
        XCTAssertLessThanOrEqual(Design.Duration.progressDelay, 0.16)
        presenter.update(isLoading: true, progress: 0.1)
        XCTAssertEqual(scheduler.lastDelay, 0.14)
    }

    func testFastLoadNeverShowsProgress() {
        presenter.update(isLoading: true, progress: 0.1)
        presenter.update(isLoading: true, progress: 0.8)
        presenter.update(isLoading: false, progress: 1)
        XCTAssertEqual(scheduler.pendingCount, 0, "Tác vụ hẹn giờ phải bị hủy khi tải xong")
        XCTAssertEqual(scheduler.cancelledCount, 1)
        scheduler.fire()
        XCTAssertFalse(presenter.isVisible)
        XCTAssertTrue(displays.isEmpty, "Tải nhanh không được làm nháy đường tiến độ")
    }

    func testSlowLoadShowsRealProgressThenHidesWhenFinished() {
        presenter.update(isLoading: true, progress: 0.3)
        XCTAssertFalse(presenter.isVisible)
        scheduler.fire()
        XCTAssertTrue(presenter.isVisible)
        XCTAssertEqual(displays.last, .init(isVisible: true, progress: 0.3, animated: false))

        presenter.update(isLoading: true, progress: 0.6)
        XCTAssertEqual(displays.last, .init(isVisible: true, progress: 0.6, animated: true))

        presenter.update(isLoading: false, progress: 1)
        XCTAssertFalse(presenter.isVisible)
        XCTAssertEqual(displays.last?.isVisible, false)
    }

    func testStopHidesImmediatelyAndImmediateReloadStartsFresh() {
        presenter.update(isLoading: true, progress: 0.2)
        scheduler.fire()
        XCTAssertTrue(presenter.isVisible)

        // Dừng rồi tải lại ngay: ẩn ngay, chờ lại đủ thời gian cho lượt tải mới.
        presenter.update(isLoading: false, progress: 0.2)
        XCTAssertFalse(presenter.isVisible)
        presenter.update(isLoading: true, progress: 0.05)
        XCTAssertFalse(presenter.isVisible)
        XCTAssertEqual(scheduler.pendingCount, 1)
        scheduler.fire()
        XCTAssertTrue(presenter.isVisible)
    }

    func testStaleTimerFromPreviousLoadCannotShowProgress() {
        // Bộ hẹn giờ không hủy được (ví dụ đã vào hàng đợi): số thứ tự lượt tải chặn nó.
        let leaky = LoadingProgressPresenter(delay: 0.14) { [scheduler] delay, work in
            _ = scheduler!.schedule(delay, work)
            return {}
        }
        var shown = 0
        leaky.onDisplay = { if $0.isVisible { shown += 1 } }

        leaky.update(isLoading: true, progress: 0.1)
        leaky.update(isLoading: false, progress: 1)
        scheduler.fire()
        XCTAssertFalse(leaky.isVisible)
        XCTAssertEqual(shown, 0, "Hẹn giờ của lượt đã xong không được hiện đường tiến độ")

        leaky.update(isLoading: true, progress: 0.1)
        leaky.update(isLoading: false, progress: 1)
        leaky.update(isLoading: true, progress: 0.1)
        scheduler.fire()
        XCTAssertTrue(leaky.isVisible)
        XCTAssertEqual(shown, 1, "Chỉ hẹn giờ của lượt tải hiện tại được hiện")
    }

    func testInvalidProgressIsClamped() {
        presenter.update(isLoading: true, progress: .nan)
        scheduler.fire()
        XCTAssertEqual(displays.last?.progress, 0.05)
        presenter.update(isLoading: true, progress: 7)
        XCTAssertEqual(displays.last?.progress, 1)
    }
}
