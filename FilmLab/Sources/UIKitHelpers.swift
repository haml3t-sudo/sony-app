import UIKit

enum Theme {
    static let bg = UIColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1)
    static let panel = UIColor(red: 0.13, green: 0.15, blue: 0.2, alpha: 1)
    static let chip = UIColor(red: 0.2, green: 0.23, blue: 0.3, alpha: 1)
    static let accent = UIColor(red: 0.98, green: 0.86, blue: 0.2, alpha: 1)   // film yellow
    static let cyan = UIColor(red: 0.35, green: 0.85, blue: 0.9, alpha: 1)
    static let text = UIColor(white: 0.93, alpha: 1)
    static let dim = UIColor(white: 0.6, alpha: 1)
    static let green = UIColor(red: 0.3, green: 0.85, blue: 0.45, alpha: 1)
    static let red = UIColor(red: 0.95, green: 0.35, blue: 0.35, alpha: 1)
}

/// Rounded "pill" button used for film chips and toggles.
final class Chip: UIButton {
    var isOn = false { didSet { refresh() } }
    var onColor = Theme.accent

    convenience init(_ title: String) {
        self.init(type: .custom)
        setTitle(title, for: .normal)
        titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        contentEdgeInsets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        layer.cornerRadius = 17
        refresh()
    }

    private func refresh() {
        backgroundColor = isOn ? onColor : Theme.chip
        setTitleColor(isOn ? .black : Theme.text, for: .normal)
    }
}

/// Simple vector icons (SF Symbols need iOS 13; this app targets iOS 12).
enum Icon {
    case grid, star, starFill, share, trash, gear, back, close

    func image(_ size: CGFloat = 22) -> UIImage {
        let s = size
        let r = UIGraphicsImageRenderer(size: CGSize(width: s, height: s))
        let img = r.image { _ in
            UIColor.black.setStroke(); UIColor.black.setFill()
            let p = UIBezierPath()
            p.lineWidth = s * 0.08; p.lineCapStyle = .round; p.lineJoinStyle = .round
            switch self {
            case .grid:
                let g = s * 0.36, o = s * 0.1
                for (x, y) in [(o, o), (s - o - g, o), (o, s - o - g), (s - o - g, s - o - g)] {
                    p.append(UIBezierPath(roundedRect: CGRect(x: x, y: y, width: g, height: g), cornerRadius: s * 0.06))
                }
                p.stroke()
            case .star, .starFill:
                let c = CGPoint(x: s / 2, y: s * 0.53), R = s * 0.44, rr = R * 0.45
                for i in 0..<10 {
                    let a = CGFloat(i) * .pi / 5 - .pi / 2
                    let rad = i % 2 == 0 ? R : rr
                    let pt = CGPoint(x: c.x + cos(a) * rad, y: c.y + sin(a) * rad)
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
                p.close()
                if self == .starFill { p.fill() } else { p.stroke() }
            case .share:
                p.move(to: CGPoint(x: s * 0.32, y: s * 0.42)); p.addLine(to: CGPoint(x: s * 0.2, y: s * 0.42))
                p.addLine(to: CGPoint(x: s * 0.2, y: s * 0.9)); p.addLine(to: CGPoint(x: s * 0.8, y: s * 0.9))
                p.addLine(to: CGPoint(x: s * 0.8, y: s * 0.42)); p.addLine(to: CGPoint(x: s * 0.68, y: s * 0.42))
                p.move(to: CGPoint(x: s / 2, y: s * 0.62)); p.addLine(to: CGPoint(x: s / 2, y: s * 0.08))
                p.move(to: CGPoint(x: s * 0.33, y: s * 0.24)); p.addLine(to: CGPoint(x: s / 2, y: s * 0.08))
                p.addLine(to: CGPoint(x: s * 0.67, y: s * 0.24))
                p.stroke()
            case .trash:
                p.move(to: CGPoint(x: s * 0.12, y: s * 0.24)); p.addLine(to: CGPoint(x: s * 0.88, y: s * 0.24))
                p.move(to: CGPoint(x: s * 0.38, y: s * 0.24)); p.addLine(to: CGPoint(x: s * 0.4, y: s * 0.1))
                p.addLine(to: CGPoint(x: s * 0.6, y: s * 0.1)); p.addLine(to: CGPoint(x: s * 0.62, y: s * 0.24))
                p.move(to: CGPoint(x: s * 0.22, y: s * 0.24)); p.addLine(to: CGPoint(x: s * 0.27, y: s * 0.9))
                p.addLine(to: CGPoint(x: s * 0.73, y: s * 0.9)); p.addLine(to: CGPoint(x: s * 0.78, y: s * 0.24))
                p.stroke()
            case .gear:
                let c = CGPoint(x: s / 2, y: s / 2)
                p.append(UIBezierPath(arcCenter: c, radius: s * 0.28, startAngle: 0, endAngle: .pi * 2, clockwise: true))
                for i in 0..<8 {
                    let a = CGFloat(i) * .pi / 4
                    p.move(to: CGPoint(x: c.x + cos(a) * s * 0.3, y: c.y + sin(a) * s * 0.3))
                    p.addLine(to: CGPoint(x: c.x + cos(a) * s * 0.44, y: c.y + sin(a) * s * 0.44))
                }
                p.stroke()
                UIBezierPath(arcCenter: c, radius: s * 0.1, startAngle: 0, endAngle: .pi * 2, clockwise: true).stroke()
            case .back:
                p.move(to: CGPoint(x: s * 0.62, y: s * 0.15)); p.addLine(to: CGPoint(x: s * 0.3, y: s / 2))
                p.addLine(to: CGPoint(x: s * 0.62, y: s * 0.85)); p.stroke()
            case .close:
                p.move(to: CGPoint(x: s * 0.2, y: s * 0.2)); p.addLine(to: CGPoint(x: s * 0.8, y: s * 0.8))
                p.move(to: CGPoint(x: s * 0.8, y: s * 0.2)); p.addLine(to: CGPoint(x: s * 0.2, y: s * 0.8)); p.stroke()
            }
        }
        return img.withRenderingMode(.alwaysTemplate)
    }

    func button(tint: UIColor = Theme.text) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(image(), for: .normal)
        b.tintColor = tint
        b.widthAnchor.constraint(equalToConstant: 40).isActive = true
        b.heightAnchor.constraint(equalToConstant: 40).isActive = true
        return b
    }
}

/// Label + slider row for the adjustment panel.
final class SliderRow: UIView {
    let slider = UISlider()
    private let title = UILabel()
    private let value = UILabel()
    var format: (Float) -> String = { String(format: "%.0f", $0) }
    var onChange: ((Float) -> Void)?

    init(_ name: String, min: Float, max: Float) {
        super.init(frame: .zero)
        title.text = name; title.textColor = Theme.text; title.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        value.textColor = Theme.dim; value.font = UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        value.textAlignment = .right
        slider.minimumValue = min; slider.maximumValue = max
        slider.minimumTrackTintColor = Theme.accent
        slider.addTarget(self, action: #selector(changed), for: .valueChanged)
        let top = UIStackView(arrangedSubviews: [title, value])
        let st = UIStackView(arrangedSubviews: [top, slider])
        st.axis = .vertical; st.spacing = 2
        addSubview(st); st.pin(to: self)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ v: Double) { slider.value = Float(v); value.text = format(Float(v)) }
    @objc private func changed() { value.text = format(slider.value); onChange?(slider.value) }
}

extension UIView {
    func pin(to v: UIView, insets: UIEdgeInsets = .zero) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -insets.right),
            topAnchor.constraint(equalTo: v.topAnchor, constant: insets.top),
            bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -insets.bottom),
        ])
    }
}

extension UIViewController {
    func toast(_ text: String) {
        let l = UILabel()
        l.text = "  \(text)  "; l.textColor = .black; l.backgroundColor = Theme.accent
        l.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        l.layer.cornerRadius = 14; l.clipsToBounds = true; l.textAlignment = .center; l.numberOfLines = 2
        view.addSubview(l)
        l.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            l.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            l.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 56),
            l.heightAnchor.constraint(greaterThanOrEqualToConstant: 32),
            l.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -32),
        ])
        l.alpha = 0
        UIView.animate(withDuration: 0.2, animations: { l.alpha = 1 }) { _ in
            UIView.animate(withDuration: 0.3, delay: 2.2, options: [], animations: { l.alpha = 0 }) { _ in l.removeFromSuperview() }
        }
    }
}
