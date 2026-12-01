import UIKit

/// Screen for the Bluetooth diagnostic: start/stop, the Wi-Fi experiment, and the shareable log.
final class BLEDiagViewController: UIViewController {
    private let text = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Bluetooth teşhisi"
        view.backgroundColor = Theme.bg

        let top = row([("Başlat", #selector(startTapped)), ("Durdur", #selector(stopTapped)),
                       ("Tekrar oku", #selector(readTapped))])
        let mid = row([("Wi-Fi'ye katıl (deney)", #selector(wifiTapped)), ("Kilitli deney", #selector(lockedWifiTapped))])
        let bottom = row([("Günlüğü paylaş", #selector(shareTapped(_:))), ("Temizle", #selector(clearTapped))])

        text.isEditable = false
        text.backgroundColor = Theme.panel
        text.textColor = Theme.text
        text.font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        text.layer.cornerRadius = 10

        let autoLabel = UILabel()
        autoLabel.text = "Bluetooth ile yeniden bağlan (deneysel)"
        autoLabel.textColor = Theme.text
        autoLabel.font = .systemFont(ofSize: 13)
        autoLabel.numberOfLines = 0
        let autoSwitch = UISwitch()
        autoSwitch.isOn = BLEDiag.shared.autoHandoffEnabled
        autoSwitch.addTarget(self, action: #selector(autoHandoffChanged(_:)), for: .valueChanged)
        let autoRow = UIStackView(arrangedSubviews: [autoLabel, autoSwitch])
        autoRow.alignment = .center
        autoRow.spacing = 8

        let stack = UIStackView(arrangedSubviews: [top, mid, autoRow, bottom, text])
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
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: BLELog.changed, object: nil)
        reload()
    }

    private func row(_ items: [(String, Selector)]) -> UIStackView {
        let buttons = items.map { item -> UIButton in
            let b = UIButton(type: .system)
            b.setTitle(item.0, for: .normal)
            b.tintColor = Theme.cyan
            b.backgroundColor = Theme.chip
            b.layer.cornerRadius = 10
            b.heightAnchor.constraint(equalToConstant: 40).isActive = true
            b.addTarget(self, action: item.1, for: .touchUpInside)
            return b
        }
        let s = UIStackView(arrangedSubviews: buttons)
        s.distribution = .fillEqually
        s.spacing = 8
        return s
    }

    @objc private func reload() {
        let t = BLELog.shared.tail(250)
        text.text = t.isEmpty ? "(henüz kayıt yok)" : t
        text.scrollRangeToVisible(NSRange(location: max(0, (text.text as NSString).length - 1), length: 1))
    }

    @objc private func autoHandoffChanged(_ sender: UISwitch) {
        BLEDiag.shared.autoHandoffEnabled = sender.isOn
    }

    @objc private func startTapped() { BLEDiag.shared.start() }
    @objc private func stopTapped() { BLEDiag.shared.stop() }
    @objc private func readTapped() { BLEDiag.shared.rereadAll() }
    @objc private func wifiTapped() { BLEDiag.shared.joinCameraWiFi() }
    @objc private func lockedWifiTapped() { confirmExperiment(delay: 15) }
    @objc private func clearTapped() { BLELog.shared.clear() }

    private func confirmExperiment(delay: TimeInterval) {
        let message = "Kameraya CC08 = 01 yazılacak. Bu komut yalnızca α7C II'de başkası tarafından denendi; a6700'de doğrulanmadı."
            + (delay > 0 ? " Onayladıktan sonra 15 saniye içinde ekranı kilitleyin." : "")
        let a = UIAlertController(title: "Deneysel komut", message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Vazgeç", style: .cancel))
        a.addAction(UIAlertAction(title: "Yaz", style: .default) { _ in
            BLEDiag.shared.runWifiExperiment(delay: delay)
        })
        present(a, animated: true)
    }

    @objc private func shareTapped(_ sender: UIButton) {
        guard FileManager.default.fileExists(atPath: BLELog.shared.url.path) else { return }
        let a = UIActivityViewController(activityItems: [BLELog.shared.url], applicationActivities: nil)
        a.popoverPresentationController?.sourceView = sender
        a.popoverPresentationController?.sourceRect = sender.bounds
        present(a, animated: true)
    }
}
