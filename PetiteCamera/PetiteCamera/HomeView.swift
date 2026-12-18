import UIKit

final class HomeView: UIScrollView {
    enum Feature: String {
        case tryNow = "立即体验", portrait = "人像美颜", makeup = "热门试妆", beauty = "智能美颜"
        case hair = "一键换发", restore = "图片修复", teeth = "白牙", lip = "口红", body = "美体", blush = "腮红"
        case citrus = "橘柚光", island = "南岛", sweet = "甜苏", air = "氧气感", sunny = "晴天", moon = "白月光", bubble = "泡泡"
        case effects = "热门特效", background = "背景替换"
    }

    var onSelect: ((Feature) -> Void)?
    private let canvas = UIView()
    private var usesRail: Bool?
    private var margin: CGFloat { usesRail == true ? 16 : 20 }
    private let filters = UIScrollView()

    init() {
        super.init(frame: .zero)
        contentInsetAdjustmentBehavior = .never
        showsVerticalScrollIndicator = false
        backgroundColor = .white
        addSubview(canvas)
    }

    private func configureCanvas(rail: Bool) {
        usesRail = rail
        canvas.subviews.forEach { $0.removeFromSuperview() }
        filters.subviews.compactMap { $0 as? UIButton }.forEach { $0.removeFromSuperview() }
        canvas.bounds.size = rail ? CGSize(width: 382, height: 757) : CGSize(width: 390, height: 760)
        canvas.addSubview(icon(rail ? "DuoHero" : "Hero", 0, 0, canvas.bounds.width, rail ? 200 : 230))
        let start = tile(.tryNow, "Try", CGRect(x: 20, y: rail ? 139.33 : 170, width: 132, height: 36))
        start.addSubview(text("立即体验", 14, 34, 8, 56, 20, regular: true, color: .black))
        start.addSubview(icon("Play", 94, 15, 5, 6))
        addTools(y: rail ? 220 : 250, shortcutsY: rail ? 384 : 410)
        addHeading("热门滤镜", y: rail ? 453 : 479)
        addFilters(y: rail ? 495 : 521)
        addHeading("AI创作", y: rail ? 621 : 643)
        let creationY: CGFloat = rail ? 663 : 685
        addCreation(.effects, "Effects", "新鲜玩法", x: margin, y: creationY)
        addCreation(.background, "Background", "便捷更换", x: margin + 179, y: creationY)
    }

    required init?(coder: NSCoder) { fatalError() }

    func resize(in frame: CGRect, safeArea: CGRect, rail: Bool) {
        self.frame = frame
        if usesRail != rail { configureCanvas(rail: rail) }
        let scale = min(safeArea.width / canvas.bounds.width, 1.15)
        let height = canvas.bounds.height * scale
        canvas.transform = CGAffineTransform(scaleX: scale, y: scale)
        canvas.center = CGPoint(x: safeArea.midX - frame.minX, y: height / 2)
        contentSize = CGSize(width: frame.width, height: height)
    }

    func scrollToStart() {
        setContentOffset(.zero, animated: true)
        filters.setContentOffset(.zero, animated: true)
    }

    private func addTools(y: CGFloat, shortcutsY: CGFloat) {
        let portrait = tile(.portrait, "Portrait", CGRect(x: margin, y: y, width: 112, height: 148))
        portrait.addSubview(text(Feature.portrait.rawValue, 13, 14, 10, 52, 18))
        portrait.addSubview(icon("Next", 78, 9, 20, 20))
        let cards: [(Feature, String)] = [(.makeup, "Makeup"), (.beauty, "Beauty"), (.hair, "Hair"), (.restore, "Restore")]
        for (index, item) in cards.enumerated() {
            let right = index % 2 == 1
            let x: CGFloat = right ? 14 : 10
            let card = tile(item.0, item.1, CGRect(x: margin + (right ? 235 : 120), y: index < 2 ? y : y + 78, width: 115, height: 70))
            card.addSubview(text(item.0.rawValue, 13, x, 10, 52, 18))
            card.addSubview(icon("Go", x, 38, 37, 18))
        }
        let shortcuts: [(Feature, String)] = [(.teeth, "Teeth"), (.lip, "Lip"), (.body, "Body"), (.blush, "Blush")]
        for (index, item) in shortcuts.enumerated() {
            let button = tile(item.0, nil, CGRect(x: margin + CGFloat(index) * 87.5, y: shortcutsY, width: 87.5, height: 57))
            button.addSubview(icon(item.1, 29.75, 8, 28, 28))
            button.addSubview(text(item.0.rawValue, 12, 0, 40, 87.5, 17))
            if item.0 == .teeth || item.0 == .body {
                button.addSubview(icon(item.0 == .teeth ? "Hot" : "New", 60, 0, 30, 16))
            }
        }
    }

    private func addHeading(_ title: String, y: CGFloat) {
        canvas.addSubview(icon(title == "AI创作" ? "Sparkle" : "ProfileSparkle", margin, y + 8, 80, 22))
        let heading = text(title, 16, margin, y + 9, 100, 22)
        heading.textAlignment = .left
        heading.accessibilityTraits = .header
        canvas.addSubview(heading)
        canvas.addSubview(icon("Rule", margin + 217, y + 14, 133, 12))
    }

    private func addFilters(y: CGFloat) {
        filters.frame = CGRect(x: 0, y: y, width: canvas.bounds.width, height: 110)
        filters.showsHorizontalScrollIndicator = false
        filters.contentInsetAdjustmentBehavior = .never
        canvas.addSubview(filters)
        let presets: [(Feature, String)] = [(.citrus, "Citrus"), (.island, "Island"), (.sweet, "Sweet"), (.air, "Air"),
                                            (.sunny, "Sunny"), (.moon, "Moon"), (.bubble, "Bubble")]
        for (index, item) in presets.enumerated() {
            let card = tile(item.0, nil, CGRect(x: margin + CGFloat(index) * 90, y: 0, width: 82, height: 110), in: filters)
            card.clipsToBounds = true
            card.layer.cornerRadius = 12
            card.addSubview(icon(item.1, 0, 0, 82, index < 4 ? 110 : 93))
            let gradient = CAGradientLayer()
            gradient.colors = [UIColor(rgb: 0xD7FEE8).cgColor, UIColor(rgb: 0xE1F6FE).cgColor]
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
            gradient.frame = CGRect(x: 0, y: 93, width: 82, height: 17)
            card.layer.addSublayer(gradient)
            card.addSubview(text(item.0.rawValue, 12, 0, 93, 82, 17, regular: true))
        }
        filters.contentSize = CGSize(width: 2 * margin + CGFloat(presets.count * 90 - 8), height: 110)
    }

    private func addCreation(_ feature: Feature, _ asset: String, _ detail: String, x: CGFloat, y: CGFloat) {
        let card = tile(feature, asset, CGRect(x: x, y: y, width: 171, height: 70))
        card.addSubview(text(feature.rawValue, 16, 16, 12, 64, 22, color: .black.withAlphaComponent(0.87)))
        card.addSubview(text(detail, 12, 16, 38, 48, 17, regular: true, color: .black.withAlphaComponent(0.48)))
    }

    private func tile(_ feature: Feature, _ asset: String?, _ frame: CGRect, in container: UIView? = nil) -> UIButton {
        let button = UIButton(frame: frame)
        if let asset { button.setBackgroundImage(UIImage(named: "Home" + asset), for: .normal) }
        button.accessibilityLabel = feature.rawValue
        button.addAction(UIAction { [weak self] _ in self?.onSelect?(feature) }, for: .touchUpInside)
        (container ?? canvas).addSubview(button)
        return button
    }

    private func icon(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> UIImageView {
        let image = UIImageView(frame: CGRect(x: x, y: y, width: w, height: h))
        image.image = UIImage(named: name == "ProfileSparkle" ? name : "Home" + name)
        return image
    }

    private func text(_ title: String, _ size: CGFloat, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                      regular: Bool = false, color: UIColor = UIColor(rgb: 0x333333)) -> UILabel {
        let label = UILabel(frame: CGRect(x: x, y: y, width: w, height: h))
        label.text = title
        label.textAlignment = .center
        label.font = UIFont(name: regular ? "PingFangSC-Regular" : "PingFangSC-Medium", size: size)
        label.textColor = color
        return label
    }
}
