import AppKit

enum ScrollChrome {
    static func stabilize(_ scrollView: NSScrollView) {
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.scrollerInsets = NSEdgeInsetsZero
    }

    static func clipSizeChanged(_ scrollView: NSScrollView, previous: NSSize) -> Bool {
        let size = scrollView.contentView.bounds.size
        return previous != .zero && (abs(previous.width - size.width) > 0.5 || abs(previous.height - size.height) > 0.5)
    }

    static func restoreOrigin(_ scrollView: NSScrollView, origin: NSPoint) {
        let clip = scrollView.contentView
        var proposed = clip.bounds
        proposed.origin = origin
        let constrained = clip.constrainBoundsRect(proposed)
        guard abs(clip.bounds.origin.x - constrained.origin.x) > 0.5
            || abs(clip.bounds.origin.y - constrained.origin.y) > 0.5 else { return }
        clip.scroll(to: constrained.origin)
        scrollView.reflectScrolledClipView(clip)
    }
}

final class StableScrollView: NSScrollView {
    override func tile() {
        preserveOrigin { super.tile() }
    }

    override func layout() {
        preserveOrigin { super.layout() }
    }

    private func preserveOrigin(_ update: () -> Void) {
        let origin = contentView.bounds.origin
        update()
        guard contentView.bounds.origin != origin else { return }
        contentView.setBoundsOrigin(origin)
        reflectScrolledClipView(contentView)
    }
}
