import UIKit

/// Screen for the Bluetooth diagnostic: start/stop, the Wi-Fi experiment, and the shareable log.
final class BLEDiagViewController: UIViewController {
    private let text = UITextView()
    private let diagnosticButton = UIButton(type: .system)
    private let shareButton = UIButton(type: .system)
    private var refreshPending = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Bluetooth teşhisi"
        view.backgroundColor = Theme.bg

        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "İşlemler", style: .plain,
                                                                  target: self, action: #selector(showActions))
        style(diagnosticButton, action: #selector(toggleDiagnostic))
        style(shareButton, action: #selector(shareTapped(_:)))
        shareButton.setTitle("Günlüğü paylaş", for: .normal)
        let top = UIStackView(arrangedSubviews: [diagnosticButton, shareButton])
        top.distribution = .fillEqually
        top.spacing = 8

        let locked = UIButton(type: .system)
        style(locked, action: #selector(lockedJPEGTapped))
        locked.backgroundColor = Theme.accent
        locked.setTitleColor(Theme.bg, for: .normal)
        locked.setTitle("Kilitli JPEG deneyi", for: .normal)

        text.isEditable = false
        text.backgroundColor = Theme.panel
        text.textColor = Theme.text
        text.font = UIFontMetrics(forTextStyle: .caption2)
            .scaledFont(for: UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular))
        text.adjustsFontForContentSizeCategory = true
        text.accessibilityLabel = "Bluetooth günlüğü"
        text.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        text.layer.cornerRadius = 10

        let autoLabel = UILabel()
        autoLabel.text = "Bluetooth ile yeniden bağlan (deneysel)"
        autoLabel.textColor = Theme.text
        autoLabel.font = .preferredFont(forTextStyle: .footnote)
        autoLabel.adjustsFontForContentSizeCategory = true
        autoLabel.numberOfLines = 0
        let autoSwitch = UISwitch()
        autoSwitch.isOn = BLEDiag.shared.autoHandoffEnabled
        autoSwitch.accessibilityLabel = autoLabel.text
        autoSwitch.setContentCompressionResistancePriority(.required, for: .horizontal)
        autoSwitch.addTarget(self, action: #selector(autoHandoffChanged(_:)), for: .valueChanged)
        let autoRow = UIStackView(arrangedSubviews: [autoLabel, autoSwitch])
        autoRow.alignment = .center
        autoRow.spacing = 8

        let stack = UIStackView(arrangedSubviews: [top, locked, autoRow, text])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: g.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -12),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(scheduleRefresh), name: BLELog.changed, object: nil)
        reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }

    private func style(_ button: UIButton, action: Selector) {
        button.tintColor = Theme.cyan
        button.backgroundColor = Theme.panel
        button.layer.cornerRadius = 8
        button.titleLabel?.font = .preferredFont(forTextStyle: .footnote)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.titleLabel?.numberOfLines = 0
        button.titleLabel?.textAlignment = .center
        button.contentEdgeInsets = UIEdgeInsets(top: 8, left: 6, bottom: 8, right: 6)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    @objc private func scheduleRefresh() {
        guard !refreshPending, UIApplication.shared.applicationState == .active, viewIfLoaded?.window != nil else { return }
        refreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self else { return }
            self.refreshPending = false
            guard UIApplication.shared.applicationState == .active, self.viewIfLoaded?.window != nil else { return }
            self.reload()
        }
    }

    private func reload() {
        diagnosticButton.setTitle(BLEDiag.shared.isEnabled ? "Teşhisi durdur" : "Teşhisi başlat", for: .normal)
        let log = BLELog.shared.tail(250)
        shareButton.isEnabled = !log.isEmpty
        let value = log.isEmpty ? "Henüz günlük kaydı yok." : log
        guard text.text != value else { return }
        let wasAtEnd = text.contentOffset.y + text.bounds.height >= text.contentSize.height - 24
        let previousOffset = text.contentOffset
        text.text = value
        if wasAtEnd {
            let length = (value as NSString).length
            text.scrollRangeToVisible(NSRange(location: length - 1, length: 1))
        } else {
            text.setContentOffset(previousOffset, animated: false)
        }
    }

    @objc private func toggleDiagnostic() {
        if BLEDiag.shared.isEnabled { BLEDiag.shared.stop() }
        else { BLEDiag.shared.start() }
        reload()
    }

    @objc private func showActions() {
        let alert = UIAlertController(title: "Bluetooth işlemleri", message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "Wi-Fi’ye katıl (deney)", style: .default) { _ in BLEDiag.shared.joinCameraWiFi() })
        alert.addAction(UIAlertAction(title: "Kamera özelliklerini tekrar oku", style: .default) { _ in BLEDiag.shared.rereadAll() })
        alert.addAction(UIAlertAction(title: "Günlüğü temizle", style: .destructive) { _ in BLELog.shared.clear() })
        alert.addAction(UIAlertAction(title: "Vazgeç", style: .cancel))
        alert.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(alert, animated: true)
    }

    @objc private func autoHandoffChanged(_ sender: UISwitch) {
        BLEDiag.shared.autoHandoffEnabled = sender.isOn
    }

    @objc private func lockedJPEGTapped() {
        let alert = UIAlertController(
            title: "Kilitli JPEG deneyi",
            message: "Kamera bağlıyken deneyi başlatın. Telefonu kilitleyin, 6 saniye bekleyip bir JPEG çekin. 12 saniye sonra ekranı açın ve günlüğü paylaşın.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Vazgeç", style: .cancel))
        alert.addAction(UIAlertAction(title: "Deneyi hazırla", style: .default) { _ in
            LockedTransferDiagnostic.shared.arm()
        })
        present(alert, animated: true)
    }

    @objc private func shareTapped(_ sender: UIButton) {
        guard FileManager.default.fileExists(atPath: BLELog.shared.url.path) else { return }
        let a = UIActivityViewController(activityItems: [BLELog.shared.url], applicationActivities: nil)
        a.popoverPresentationController?.sourceView = sender
        a.popoverPresentationController?.sourceRect = sender.bounds
        present(a, animated: true)
    }
}
