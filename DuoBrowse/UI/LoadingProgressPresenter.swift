import Foundation

/// Quyết định khi nào đường tiến độ được hiện.
///
/// Đường tiến độ chỉ hiện nếu trang vẫn đang tải sau `delay` (tránh nháy khi tải rất nhanh),
/// dùng tiến độ thực của WebKit và ẩn ngay khi tải xong, dừng hoặc lỗi. Mỗi lượt tải có một
/// số thứ tự riêng nên tác vụ hẹn giờ của lượt cũ không thể hiện lại hay ghi đè lượt mới.
@MainActor
final class LoadingProgressPresenter {
    /// Hẹn chạy `work` sau `delay` giây; trả về hàm hủy.
    typealias Scheduler = @MainActor (_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) -> () -> Void

    struct Display: Equatable {
        var isVisible: Bool
        var progress: Double
        /// `true` khi thanh nên chạy mượt tới giá trị mới (chỉ khi tiến độ tăng).
        var animated: Bool
    }

    var onDisplay: (@MainActor (Display) -> Void)?
    private(set) var isVisible = false

    private let delay: TimeInterval
    private let schedule: Scheduler
    private var isLoading = false
    private var progress = 0.0
    private var generation = 0
    private var cancelPending: (() -> Void)?

    init(delay: TimeInterval = Design.Duration.progressDelay, schedule: @escaping Scheduler = LoadingProgressPresenter.mainQueue) {
        self.delay = delay
        self.schedule = schedule
    }

    func update(isLoading loading: Bool, progress newProgress: Double) {
        let value = newProgress.isFinite ? min(max(newProgress, 0), 1) : 0
        defer { progress = value }

        if loading, !isLoading {
            isLoading = true
            beginLoad()
        } else if !loading, isLoading {
            isLoading = false
            endLoad()
        } else if loading, isVisible {
            onDisplay?(Display(isVisible: true, progress: max(0.05, value), animated: value > progress))
        }
    }

    /// Bỏ lượt tải đang theo dõi (khi khung chuyển sang tab khác): hủy hẹn giờ cũ và ẩn thanh ngay.
    /// Lần cập nhật kế tiếp được coi như bắt đầu theo dõi từ đầu.
    func reset() {
        cancelPending?()
        cancelPending = nil
        generation += 1
        isLoading = false
        progress = 0
        setHidden()
    }

    private func beginLoad() {
        cancelPending?()
        generation += 1
        let current = generation
        setHidden()
        cancelPending = schedule(delay) { [weak self] in
            guard let self, self.generation == current, self.isLoading else { return }
            self.cancelPending = nil
            self.isVisible = true
            self.onDisplay?(Display(isVisible: true, progress: max(0.05, self.progress), animated: false))
        }
    }

    private func endLoad() {
        cancelPending?()
        cancelPending = nil
        generation += 1
        setHidden()
    }

    private func setHidden() {
        let wasVisible = isVisible
        isVisible = false
        if wasVisible { onDisplay?(Display(isVisible: false, progress: 0, animated: false)) }
    }

    static func mainQueue(_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) -> () -> Void {
        let item = DispatchWorkItem { MainActor.assumeIsolated { work() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return { item.cancel() }
    }
}
