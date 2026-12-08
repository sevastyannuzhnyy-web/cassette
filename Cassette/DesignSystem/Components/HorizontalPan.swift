import SwiftUI

#if os(iOS)
/// Пан, который начинается только по горизонтали. Вертикальный жест он не забирает, и его получает
/// закрытие полного плеера свайпом вниз (zoom-переход): SwiftUI DragGesture держит палец в любом направлении.
struct HorizontalPan: UIGestureRecognizerRepresentable {
    var onChanged: (_ translation: CGSize, _ location: CGPoint) -> Void
    var onEnded: (_ translation: CGSize, _ velocity: CGSize) -> Void
    var onCancelled: () -> Void = {}

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.maximumNumberOfTouches = 1
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let t = context.converter.localTranslation ?? .zero
        let translation = CGSize(width: t.x, height: t.y)
        switch recognizer.state {
        case .began, .changed:
            onChanged(translation, context.converter.localLocation ?? .zero)
        case .ended:
            let v = context.converter.localVelocity ?? .zero
            onEnded(translation, CGSize(width: v.x, height: v.y))
        case .cancelled, .failed:
            onCancelled()
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let t = pan.translation(in: pan.view)
            let v = pan.velocity(in: pan.view)
            let d = t == .zero ? v : t
            // Отклонение от горизонтали меньше ~40°, как у листания обложки (WaveSwipe.horizontalSlope).
            return d.x != 0 && abs(d.y) <= abs(d.x) * 0.84
        }
    }
}
#endif
