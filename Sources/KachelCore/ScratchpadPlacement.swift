import CoreGraphics

extension Scratchpad {
    /// Where it shows in `area`, the part of the display tiled windows use
    /// (without their outer padding), so its edges line up with theirs. Top
    /// is `area.minY` (screen coordinates, y down).
    public func frame(in area: CGRect) -> CGRect {
        let size = CGSize(width: (area.width * width).rounded(), height: (area.height * height).rounded())
        let left = area.minX, right = area.maxX - size.width, midX = (area.midX - size.width / 2).rounded()
        let top = area.minY, bottom = area.maxY - size.height, midY = (area.midY - size.height / 2).rounded()
        let origin: CGPoint
        switch position {
        case .center: origin = CGPoint(x: midX, y: midY)
        case .top: origin = CGPoint(x: midX, y: top)
        case .bottom: origin = CGPoint(x: midX, y: bottom)
        case .left: origin = CGPoint(x: left, y: midY)
        case .right: origin = CGPoint(x: right, y: midY)
        case .topLeft: origin = CGPoint(x: left, y: top)
        case .topRight: origin = CGPoint(x: right, y: top)
        case .bottomLeft: origin = CGPoint(x: left, y: bottom)
        case .bottomRight: origin = CGPoint(x: right, y: bottom)
        }
        return CGRect(origin: origin, size: size)
    }
}
