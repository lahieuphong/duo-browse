import SwiftUI

@main
struct DuoBrowseApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Gốc SwiftUI. Bố cục, safe area và bàn phím được giao hẳn cho UIKit
/// (`.ignoresSafeArea()` gồm cả vùng bàn phím) để chỉ có một lớp xử lý khoảng trống bàn phím.
struct RootView: View {
    var body: some View {
        if AppEnvironment.current.isHostedUnitTest {
            Color(uiColor: .systemBackground).ignoresSafeArea()
        } else {
            SplitBrowserView(environment: .current)
                .ignoresSafeArea()
        }
    }
}

/// Bọc `SplitBrowserViewController`, nơi sở hữu hai phiên A/B trong suốt vòng đời màn hình.
struct SplitBrowserView: UIViewControllerRepresentable {
    let environment: AppEnvironment

    func makeUIViewController(context: Context) -> SplitBrowserViewController {
        SplitBrowserViewController(environment: environment)
    }

    func updateUIViewController(_ controller: SplitBrowserViewController, context: Context) {
        // Cố ý để trống: SwiftUI cập nhật không được tải, tải lại hay tạo lại web view.
    }
}
