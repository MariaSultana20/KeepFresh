import UIKit

/// The welcome screen's picture, and the app's idea in one short animation:
/// a product appears, the ring around it runs down from green to orange as
/// its expiry date gets closer, and a bell rings while there's still time.
///
/// Plays once and never loops. The views are laid out in their final state,
/// so without an animation (Reduce Motion, UI tests) the picture is complete.
final class WelcomeHeroView: UIView {

    private enum Layout {
        static let ringWidth: CGFloat = 10
        /// The bell's badge and symbol, as a share of the picture.
        static let badgeShare: CGFloat = 0.32
        static let bellShare: CGFloat = 0.136
        /// How much of the ring is left when the bell rings.
        static let remaining: CGFloat = 0.28
    }

    /// Largest first; the screen picks the one that leaves room for its text.
    static let sizes: [CGFloat] = [176, 120]

    var size: CGFloat = sizes[0] {
        didSet { if oldValue != size { applySize() } }
    }

    /// Shared with the screen, so its rows keep pace with the picture.
    enum Timing {
        static let ringDelay = 0.7
        static let ringDuration = 1.9
        /// The bell pops in as the ring comes to rest.
        static let bellDelay = ringDelay + ringDuration - 0.1
        static let ringingDelay = bellDelay + 0.2
    }

    private let track = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let productView = UIImageView(image: CategoryIcon.image(for: "Dairy"))
    private let badge = UIView()
    private let bell = UIImageView(image: UIImage(systemName: "bell.fill"))
    private lazy var widthConstraint = widthAnchor.constraint(equalToConstant: size)

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Decoration: the text below says the same thing.
        isAccessibilityElement = false
        accessibilityElementsHidden = true

        for shape in [track, ring] {
            shape.fillColor = nil
            shape.lineWidth = Layout.ringWidth
            shape.lineCap = .round
            layer.addSublayer(shape)
        }
        ring.strokeEnd = Layout.remaining

        productView.contentMode = .scaleAspectFit
        bell.contentMode = .center
        bell.tintColor = .white
        // Swings from the top, like a hanging bell.
        bell.layer.anchorPoint = CGPoint(x: 0.5, y: 0.1)

        badge.addSubview(bell)
        [productView, badge].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }
        NSLayoutConstraint.activate([
            widthConstraint,
            heightAnchor.constraint(equalTo: widthAnchor),
            productView.centerXAnchor.constraint(equalTo: centerXAnchor),
            productView.centerYAnchor.constraint(equalTo: centerYAnchor),
            productView.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.54),
            productView.heightAnchor.constraint(equalTo: productView.widthAnchor),
            badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: AppTheme.Spacing.xs),
            badge.bottomAnchor.constraint(equalTo: bottomAnchor, constant: AppTheme.Spacing.xs),
            badge.widthAnchor.constraint(equalTo: widthAnchor, multiplier: Layout.badgeShare),
            badge.heightAnchor.constraint(equalTo: badge.widthAnchor),
        ])
        applySize()

        applyColors()
        // Layers don't follow Dark Mode by themselves.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: WelcomeHeroView, _) in
            view.applyColors()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func applySize() {
        widthConstraint.constant = size
        bell.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
            pointSize: size * Layout.bellShare, weight: .semibold
        )
        setNeedsLayout()
    }

    private func applyColors() {
        track.strokeColor = AppTheme.Color.goodSoft.resolvedColor(with: traitCollection).cgColor
        ring.strokeColor = AppTheme.Color.expiringSoon.resolvedColor(with: traitCollection).cgColor
        badge.backgroundColor = AppTheme.Color.primary
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath(
            arcCenter: CGPoint(x: bounds.midX, y: bounds.midY),
            radius: (bounds.width - Layout.ringWidth) / 2,
            startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true
        ).cgPath
        track.path = path
        ring.path = path
        // Not `badge.frame`: the badge may be scaled down, waiting to pop in.
        let badgeSize = bounds.width * Layout.badgeShare
        badge.layer.cornerRadius = badgeSize / 2
        bell.bounds = CGRect(x: 0, y: 0, width: badgeSize, height: badgeSize)
        bell.center = CGPoint(x: badgeSize / 2, y: badgeSize * bell.layer.anchorPoint.y)
    }

    /// Hides what the animation brings in, so nothing flashes before `play()`.
    func prepareToPlay() {
        productView.alpha = 0
        productView.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        badge.alpha = 0
        badge.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
        ring.strokeEnd = 1
        ring.strokeColor = AppTheme.Color.good.resolvedColor(with: traitCollection).cgColor
    }

    func play() {
        UIView.animate(withDuration: 0.8, delay: 0, usingSpringWithDamping: 0.65, initialSpringVelocity: 0) {
            self.productView.alpha = 1
            self.productView.transform = .identity
        }
        runRingDown()
        UIView.animate(
            withDuration: 0.5, delay: Timing.bellDelay, usingSpringWithDamping: 0.55, initialSpringVelocity: 0
        ) {
            self.badge.alpha = 1
            self.badge.transform = .identity
        }
        ringBell()
    }

    private func runRingDown() {
        let length = CABasicAnimation(keyPath: "strokeEnd")
        length.fromValue = 1
        length.toValue = Layout.remaining

        let color = CAKeyframeAnimation(keyPath: "strokeColor")
        let good = AppTheme.Color.good.resolvedColor(with: traitCollection).cgColor
        let soon = AppTheme.Color.expiringSoon.resolvedColor(with: traitCollection).cgColor
        color.values = [good, good, soon]
        color.keyTimes = [0, 0.5, 1]

        let group = CAAnimationGroup()
        group.animations = [length, color]
        group.duration = Timing.ringDuration
        group.beginTime = ring.convertTime(CACurrentMediaTime(), from: nil) + Timing.ringDelay
        group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        // Shows the full green ring until the delay is over.
        group.fillMode = .backwards

        // The layer itself goes to the final state; the animation only covers
        // the way there, so nothing is left behind when it ends.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.strokeEnd = Layout.remaining
        ring.strokeColor = soon
        CATransaction.commit()
        ring.add(group, forKey: "runDown")
    }

    private func ringBell() {
        let swing = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        swing.values = [0, 0.35, -0.3, 0.22, -0.15, 0.07, 0]
        swing.duration = 0.8
        swing.beginTime = bell.layer.convertTime(CACurrentMediaTime(), from: nil) + Timing.ringingDelay
        bell.layer.add(swing, forKey: "ringing")
    }
}
