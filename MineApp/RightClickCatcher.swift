import SwiftUI
import AppKit

/// 우클릭(보조 클릭)만 가로채고 좌클릭은 아래 SwiftUI 뷰로 통과시키는 오버레이.
/// hitTest 에서 현재 이벤트가 우클릭일 때만 자신을 반환해 좌클릭 탭 제스처를 방해하지 않는다.
struct RightClickCatcher: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = CatcherView()
        view.action = action
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? CatcherView)?.action = action
    }

    final class CatcherView: NSView {
        var action: (() -> Void)?

        override func rightMouseDown(with event: NSEvent) {
            action?()
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            switch event.type {
            case .rightMouseDown, .rightMouseUp, .rightMouseDragged:
                return super.hitTest(point)
            default:
                return nil   // 좌클릭 등은 통과
            }
        }
    }
}
