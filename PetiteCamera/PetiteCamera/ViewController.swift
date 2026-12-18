import UIKit

final class ViewController: UIViewController {
    enum Action: String {
        case subscribe = "立即订阅", logout = "退出登陆", creations = "我的创作"
        case clean = "清理缓存", share = "分享应用", privacy = "隐私政策"
        case about = "关于我们", feedback = "意见反馈"
        case home = "首页", camera = "拍摄", mine = "我的"
    }

    var onAction: ((Action) -> Void)?
    private let scroll = UIScrollView()
    private let content = UIView()
    private let bar = UIView()
    private let backdrop = CAGradientLayer()
    private let barBackground = UIView()
    private var tabs: [UIButton] = []

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        view.addSubview(scroll)
        scroll.addSubview(content)
        content.bounds.size = CGSize(width: 390, height: 679)
        backdrop.colors = [UIColor(rgb: 0xF2EBFF).cgColor, UIColor.white.cgColor]
        content.layer.addSublayer(backdrop)
        content.addSubview(label("个人中心", 18, CGRect(x: 0, y: 7, width: 390, height: 25)))
        addMembership()
        addAccount()
        addMenu()
        addTabBar()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaLayoutGuide.layoutFrame
        let scale = min(safe.width / 390, 1.15)
        let height = content.bounds.height * scale
        bar.frame = CGRect(x: 0, y: safe.maxY - 63, width: view.bounds.width, height: view.bounds.height - safe.maxY + 63)
        barBackground.frame = bar.bounds.inset(by: UIEdgeInsets(top: 13, left: 0, bottom: 0, right: 0))
        for (index, tab) in tabs.enumerated() {
            tab.frame = CGRect(x: safe.minX + CGFloat(index) * safe.width / 3, y: 0, width: safe.width / 3, height: 63)
            tab.subviews.first(where: { $0.tag == 1 })?.center.x = tab.bounds.midX
        }
        scroll.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: bar.frame.minY + 13)
        content.transform = CGAffineTransform(scaleX: scale, y: scale)
        content.center = CGPoint(x: safe.midX, y: safe.minY + height / 2)
        scroll.contentSize = CGSize(width: scroll.bounds.width, height: safe.minY + height)
        let top = safe.minY / scale
        backdrop.frame = CGRect(x: 195 - view.bounds.width / scale / 2, y: -top,
                                width: view.bounds.width / scale, height: top + 173)
    }

    private func addMembership() {
        content.addSubview(image("Banner", CGRect(x: 0, y: 23, width: 390, height: 196)))
        content.addSubview(label("订阅享受更多特权", 16, CGRect(x: 52, y: 74, width: 128, height: 22)))
        content.addSubview(label("开通VIP立即解锁多项会员特权", 13, CGRect(x: 52, y: 102, width: 176, height: 18), regular: true, color: 0x666666))
        content.addSubview(pill(.subscribe, CGRect(x: 36, y: 132, width: 138, height: 42), bottom: 0xF1CDFF))
    }

    private func addAccount() {
        let account = UIView(frame: CGRect(x: 20, y: 208, width: 352, height: 52))
        let gradient = CAGradientLayer()
        gradient.frame = account.bounds
        gradient.colors = [UIColor(rgb: 0xF3E1FE).cgColor, UIColor(rgb: 0xE3E4FD).cgColor]
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        gradient.cornerRadius = 8
        account.layer.addSublayer(gradient)
        account.addSubview(image("Avatar", CGRect(x: 12, y: 14, width: 24, height: 24)))
        account.addSubview(label("137 **** 2226", 13, CGRect(x: 42, y: 16, width: 87, height: 20), regular: true))
        account.addSubview(pill(.logout, CGRect(x: 236, y: 12, width: 104, height: 28), bottom: 0xFDF5FF))
        content.addSubview(account)
    }

    private func addMenu() {
        let creations = button(.creations, CGRect(x: 21, y: 268, width: 350, height: 40))
        creations.addSubview(image("Sparkle", CGRect(x: 0, y: 8, width: 80, height: 22)))
        creations.addSubview(label(Action.creations.rawValue, 16, CGRect(x: 0, y: 9, width: 64, height: 22)))
        let line = UIView(frame: CGRect(x: 207, y: 19.5, width: 115, height: 1))
        line.backgroundColor = UIColor(rgb: 0xEEEEEE)
        creations.addSubview(line)
        creations.addSubview(image("Arrow", CGRect(x: 326, y: 8, width: 24, height: 24)))
        content.addSubview(creations)

        let menu = UIView(frame: CGRect(x: 20, y: 324, width: 352, height: 288))
        menu.backgroundColor = UIColor(rgb: 0xF9F9F9)
        menu.layer.cornerRadius = 8
        let items: [(Action, String)] = [(.clean, "Clean"), (.share, "Share"), (.privacy, "Privacy"),
                                         (.about, "About"), (.feedback, "Feedback")]
        for (index, item) in items.enumerated() {
            let row = button(item.0, CGRect(x: 0, y: 4 + index * 56, width: 352, height: 56))
            row.addSubview(image(item.1, CGRect(x: 20, y: 16, width: 24, height: 24)))
            row.addSubview(label(item.0.rawValue, 14, CGRect(x: 60, y: 18, width: 56, height: 20)))
            row.addSubview(image("Arrow", CGRect(x: 308, y: 16, width: 24, height: 24)))
            menu.addSubview(row)
        }
        content.addSubview(menu)
    }

    private func addTabBar() {
        view.addSubview(bar)
        barBackground.backgroundColor = .white
        barBackground.layer.shadowOpacity = 0.04
        barBackground.layer.shadowOffset = .zero
        barBackground.layer.shadowRadius = 8
        bar.addSubview(barBackground)
        let items: [(Action, String)] = [(.home, "Home"), (.camera, "Camera"), (.mine, "Mine")]
        for (action, icon) in items {
            let tab = button(action, .zero)
            let artwork = UIView(frame: CGRect(x: 0, y: 0, width: 74, height: 63))
            artwork.isUserInteractionEnabled = false
            artwork.tag = 1
            if action == .camera {
                artwork.addSubview(image(icon, CGRect(x: 0, y: -7, width: 74, height: 74)))
            } else {
                artwork.addSubview(image(icon, CGRect(x: 21, y: 14, width: 32, height: 32)))
                artwork.addSubview(label(action.rawValue, 12, CGRect(x: 0, y: 46, width: 74, height: 17), regular: true,
                                         color: action == .mine ? 0xC15AED : 0x999999))
            }
            if action == .mine { tab.accessibilityTraits.insert(.selected) }
            tab.addSubview(artwork)
            bar.addSubview(tab)
            tabs.append(tab)
        }
    }

    private func button(_ action: Action, _ frame: CGRect) -> UIButton {
        let button = UIButton(frame: frame)
        button.accessibilityLabel = action.rawValue
        button.addAction(UIAction { [weak self] _ in self?.handle(action) }, for: .touchUpInside)
        return button
    }

    private func pill(_ action: Action, _ frame: CGRect, bottom: Int) -> UIButton {
        let button = button(action, frame.insetBy(dx: 0, dy: (frame.height - 44) / 2))
        let fill = CAGradientLayer()
        fill.frame = CGRect(x: 0, y: (44 - frame.height) / 2, width: frame.width, height: frame.height)
        fill.colors = [UIColor(rgb: 0xFDF4FF).cgColor, UIColor(rgb: bottom).cgColor]
        fill.cornerRadius = frame.height / 2
        fill.shadowColor = UIColor(rgb: 0xDA64FA).cgColor
        fill.shadowOffset = CGSize(width: 0, height: 1)
        fill.shadowOpacity = 0.8
        fill.shadowRadius = 0.5
        button.layer.addSublayer(fill)
        button.addSubview(label(action.rawValue, 14, button.bounds))
        return button
    }

    private func image(_ name: String, _ frame: CGRect) -> UIImageView {
        let icon = UIImageView(frame: frame)
        icon.image = UIImage(named: "Profile" + name)
        return icon
    }

    private func label(_ text: String, _ size: CGFloat, _ frame: CGRect, regular: Bool = false, color: Int = 0x333333) -> UILabel {
        let label = UILabel(frame: frame)
        label.text = text
        label.font = UIFont(name: regular ? "PingFangSC-Regular" : "PingFangSC-Medium", size: size)
        label.textColor = UIColor(rgb: color)
        label.textAlignment = .center
        return label
    }

    private func handle(_ action: Action) {
        if let onAction { return onAction(action) }
        switch action {
        case .mine:
            scroll.setContentOffset(.zero, animated: true)
        case .clean:
            let alert = UIAlertController(title: "确认清空缓存？", message: nil, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            alert.addAction(UIAlertAction(title: "清空", style: .destructive) { _ in
                URLCache.shared.removeAllCachedResponses()
            })
            present(alert, animated: true)
        case .share:
            present(UIActivityViewController(activityItems: ["PetiteCamera"], applicationActivities: nil), animated: true)
        case .about:
            showMessage("PetiteCamera", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        default:
            showMessage(action.rawValue, "该功能暂未开放")
        }
    }

    private func showMessage(_ title: String, _ message: String?) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "确定", style: .default))
        present(alert, animated: true)
    }
}

private extension UIColor {
    convenience init(rgb: Int) {
        self.init(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}
