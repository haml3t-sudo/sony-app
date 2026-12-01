import UIKit

final class SettingsViewController: UIViewController, UITextFieldDelegate {
    var onClose: (() -> Void)?
    private let s = AppSettings.shared
    private let stack = UIStackView()
    private let scroll = UIScrollView()
    private var content = UIStackView()
    private let connectionStatus = UILabel()
    private let joinButton = UIButton(type: .system)
    private let passwordToggle = UIButton(type: .system)
    private let camSwitch = UISwitch()
    private let autoSwitch = UISwitch()
    private let hostField = UITextField()
    private let ssidField = UITextField()
    private let wifiPassField = UITextField()
    private let joinResult = UILabel()
    private let logLabel = UILabel()
    private let wmField = UITextField()
    private let lensField = UITextField()
    private let sizeSeg = UISegmentedControl(items: ["2048 px", "3600 px", "Tam (24MP)"])

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Ayarlar"
        view.backgroundColor = Theme.bg
        let nb = navigationController?.navigationBar
        nb?.barStyle = .black; nb?.tintColor = Theme.accent
        nb?.titleTextAttributes = [.foregroundColor: Theme.text]
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Kaydet", style: .done, target: self, action: #selector(done))

        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 16
        scroll.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let safe = view.safeAreaLayoutGuide
        let guide = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -20),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
        ])

        section("Kamera bağlantısı")
        configureLabel(connectionStatus, size: 15)
        connectionStatus.font = .preferredFont(forTextStyle: .headline)
        content.addArrangedSubview(connectionStatus)
        row("Kameradan fotoğraf al", camSwitch, s.cameraEnabled)
        note("Sony’de PC Uzaktan → Wi-Fi Direct Bilgisi ekranını açın. Oradaki ağ adını ve şifreyi girin.")
        field(ssidField, "Wi-Fi ağ adı", "DIRECT-…", s.cameraSSID)
        wifiPassField.isSecureTextEntry = true
        field(wifiPassField, "Wi-Fi şifresi", "Kamera ağının şifresi", s.cameraPass)
        wifiPassField.clearButtonMode = .never
        passwordToggle.setTitle("Göster", for: .normal)
        passwordToggle.accessibilityLabel = "Wi-Fi şifresini göster"
        passwordToggle.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        passwordToggle.tintColor = Theme.cyan
        passwordToggle.frame = CGRect(x: 0, y: 0, width: 68, height: 44)
        passwordToggle.addTarget(self, action: #selector(togglePassword), for: .touchUpInside)
        wifiPassField.rightView = passwordToggle
        wifiPassField.rightViewMode = .always

        joinButton.setTitle("Kamera Wi-Fi’sine bağlan", for: .normal)
        joinButton.setTitleColor(Theme.bg, for: .normal)
        joinButton.setTitleColor(Theme.dim, for: .disabled)
        joinButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        joinButton.titleLabel?.adjustsFontForContentSizeCategory = true
        joinButton.titleLabel?.numberOfLines = 0
        joinButton.titleLabel?.textAlignment = .center
        joinButton.contentEdgeInsets = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        joinButton.backgroundColor = Theme.accent
        joinButton.layer.cornerRadius = 10
        joinButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        joinButton.addTarget(self, action: #selector(joinNow), for: .touchUpInside)
        content.addArrangedSubview(joinButton)
        configureLabel(joinResult, size: 13)
        joinResult.text = WifiJoiner.lastResult.isEmpty
            ? "iOS sorarsa “Katıl”ı seçin. FilmLab açıkken bağlantı koparsa yeniden denenir."
            : WifiJoiner.lastResult
        content.addArrangedSubview(joinResult)
        row("Yeni fotoğrafı otomatik aç", autoSwitch, s.autoOpen)

        section("Fotoğraf ve dışa aktarma")
        field(wmField, "Filigran", "Örn. @kullaniciadi", s.watermark)
        field(lensField, "Lens adı (EXIF boşsa)", "Örn. Minolta AF 50mm f1.7", s.lensFallback)
        note("Dışa aktarma boyutu")
        sizeSeg.tintColor = Theme.accent
        sizeSeg.accessibilityLabel = "Dışa aktarma boyutu"
        sizeSeg.selectedSegmentIndex = s.exportLong == 2048 ? 0 : (s.exportLong == 0 ? 2 : 1)
        content.addArrangedSubview(sizeSeg)
        note("Eski iPad’lerde 3600 px önerilir. Orijinaller Dosyalar → FilmLab → Kamera / Gelen klasörlerinde bulunur.")

        section("Kurulum ve teşhis")
        disclosure("Sony a6700 kurulumu") {
            note("""
            1. Ağ → Bğl./PC Uzaktan → PC Uzaktan İşlevi. PC Uzaktan’ı açın.
            2. Uzaktan Çekim Ayarı’nda kayıt hedefini Hedef+Kamera, RAW+J kayıt görüntüsünü Sadece JPEG seçin.
            3. Ağ Seçeneği → Erişim Kimlik Doğr. Ayarları’nda erişim kimlik doğrulamasını kapatın.
            4. PC Uzaktan İşlevi → Wi-Fi Direct Bilgisi ekranındaki ağ adını ve şifreyi FilmLab’e girin.

            Creators’ App kameraya bağlıysa önce bağlantısını kesin.
            """)
        }
        disclosure("Gelişmiş bağlantı ve günlük") {
            field(hostField, "Kamera IP adresi", "Boş bırakılırsa otomatik", s.cameraHost, keyboard: .numbersAndPunctuation)
            action("Bluetooth teşhisini aç", target: #selector(openBLE))
            configureLabel(logLabel, size: 11)
            logLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            logLabel.accessibilityLabel = "Bağlantı günlüğü"
            content.addArrangedSubview(logLabel)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(refreshConnection),
                                               name: .cameraStatusChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        refreshConnection()
    }

    @objc private func refreshConnection() {
        switch CameraLink.shared.state {
        case .connected(let model, _):
            connectionStatus.text = "\(model) bağlı"
            connectionStatus.textColor = Theme.green
        case .searching, .connecting:
            connectionStatus.text = "Kamera aranıyor"
            connectionStatus.textColor = Theme.accent
        case .failed:
            connectionStatus.text = "Kameraya ulaşılamadı"
            connectionStatus.textColor = Theme.red
        case .browsingCard:
            connectionStatus.text = "SD kart açık · canlı aktarım duraklatıldı"
            connectionStatus.textColor = Theme.cyan
        case .stopped:
            connectionStatus.text = s.cameraEnabled ? "Kamera bekleniyor" : "Kamera bağlantısı kapalı"
            connectionStatus.textColor = Theme.dim
        }
        if logLabel.window != nil || logLabel.text == nil {
            let log = CameraLink.shared.logLines.suffix(30).joined(separator: "\n")
            logLabel.text = log.isEmpty ? "Henüz bağlantı kaydı yok." : log
        }
    }

    @objc private func keyboardChanged(_ notification: Notification) {
        guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let window = view.window else { return }
        let localFrame = scroll.convert(frame, from: window.screen.coordinateSpace)
        let overlap = scroll.bounds.intersection(localFrame)
        let inset = overlap.isNull || overlap.maxY < scroll.bounds.maxY - 1 ? 0 : overlap.height
        scroll.contentInset.bottom = inset
        if #available(iOS 13.0, *) {
            scroll.verticalScrollIndicatorInsets.bottom = inset
        } else {
            scroll.scrollIndicatorInsets.bottom = inset
        }
        if let active = [ssidField, wifiPassField, hostField, wmField, lensField].first(where: { $0.isFirstResponder }) {
            scroll.scrollRectToVisible(active.convert(active.bounds, to: scroll).insetBy(dx: 0, dy: -12), animated: true)
        }
    }

    @objc private func togglePassword() {
        wifiPassField.isSecureTextEntry.toggle()
        passwordToggle.setTitle(wifiPassField.isSecureTextEntry ? "Göster" : "Gizle", for: .normal)
        passwordToggle.accessibilityLabel = wifiPassField.isSecureTextEntry ? "Wi-Fi şifresini göster" : "Wi-Fi şifresini gizle"
    }

    private func section(_ title: String) {
        let card = UIStackView()
        card.axis = .vertical
        card.spacing = 10
        card.isLayoutMarginsRelativeArrangement = true
        card.layoutMargins = UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        let background = UIView()
        background.backgroundColor = Theme.panel
        background.layer.cornerRadius = 14
        card.insertSubview(background, at: 0)
        background.pin(to: card)
        stack.addArrangedSubview(card)
        content = card

        let heading = UILabel()
        configureLabel(heading, size: 17, color: Theme.text)
        heading.font = .preferredFont(forTextStyle: .headline)
        heading.text = title
        heading.accessibilityTraits.insert(.header)
        content.addArrangedSubview(heading)
    }

    private func configureLabel(_ label: UILabel, size: CGFloat, color: UIColor = Theme.dim) {
        label.numberOfLines = 0
        label.textColor = color
        label.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: size))
        label.adjustsFontForContentSizeCategory = true
    }

    private func note(_ text: String) {
        let label = UILabel()
        configureLabel(label, size: 13)
        label.text = text
        content.addArrangedSubview(label)
    }

    private func disclosure(_ title: String, build: () -> Void) {
        let button = SettingsDisclosureButton(type: .system)
        button.sectionTitle = title
        styleAction(button)
        let details = UIStackView()
        details.axis = .vertical
        details.spacing = 8
        let parent = content
        parent.addArrangedSubview(button)
        content = details
        build()
        content = parent
        button.details = details
        button.onToggle = { [weak self] in self?.refreshConnection() }
        button.updateTitle()
        button.addTarget(button, action: #selector(SettingsDisclosureButton.toggle), for: .touchUpInside)
    }

    private func action(_ title: String, target: Selector) {
        let button = UIButton(type: .system)
        styleAction(button)
        button.setTitle(title, for: .normal)
        button.addTarget(self, action: target, for: .touchUpInside)
        content.addArrangedSubview(button)
    }

    private func styleAction(_ button: UIButton) {
        button.tintColor = Theme.cyan
        button.contentHorizontalAlignment = .leading
        button.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.titleLabel?.numberOfLines = 0
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }

    private func field(_ f: UITextField, _ title: String, _ placeholder: String, _ value: String,
                       keyboard: UIKeyboardType = .default) {
        note(title)
        f.accessibilityLabel = title
        f.text = value
        f.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: Theme.dim])
        f.textColor = Theme.text
        f.backgroundColor = Theme.bg
        f.layer.cornerRadius = 10
        f.keyboardType = keyboard
        f.keyboardAppearance = .dark
        f.autocapitalizationType = .none
        f.autocorrectionType = .no
        f.clearButtonMode = .whileEditing
        f.delegate = self
        f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 10)); f.leftViewMode = .always
        f.heightAnchor.constraint(equalToConstant: 44).isActive = true
        content.addArrangedSubview(f)
    }

    private func row(_ title: String, _ sw: UISwitch, _ on: Bool) {
        let l = UILabel()
        configureLabel(l, size: 15, color: Theme.text)
        l.text = title
        sw.accessibilityLabel = title
        sw.setContentCompressionResistancePriority(.required, for: .horizontal)
        sw.isOn = on; sw.onTintColor = Theme.accent
        let r = UIStackView(arrangedSubviews: [l, sw])
        r.alignment = .center
        r.spacing = 10
        r.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        content.addArrangedSubview(r)
    }

    @objc private func openBLE() {
        navigationController?.pushViewController(BLEDiagViewController(), animated: true)
    }

    @objc private func joinNow() {
        view.endEditing(true)
        s.cameraSSID = (ssidField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        s.cameraPass = wifiPassField.text ?? ""
        guard !s.cameraSSID.isEmpty else {
            joinResult.text = "Kamerada Wi-Fi Direct Bilgisi ekranındaki ağ adını girin."
            return
        }
        camSwitch.isOn = true
        s.cameraEnabled = true
        joinButton.isEnabled = false
        joinResult.text = "Wi-Fi’ye katılma isteği gönderiliyor…"
        WifiJoiner.joinSavedCamera(interactive: true) { [weak self] msg in
            self?.joinButton.isEnabled = true
            self?.joinResult.text = msg
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool { textField.resignFirstResponder(); return true }

    @objc private func done() {
        view.endEditing(true)
        s.watermark = wmField.text ?? ""
        s.lensFallback = lensField.text ?? ""
        s.exportLong = [2048, 3600, 0][sizeSeg.selectedSegmentIndex]
        s.cameraEnabled = camSwitch.isOn
        s.autoOpen = autoSwitch.isOn
        s.cameraHost = (hostField.text ?? "").trimmingCharacters(in: .whitespaces)
        s.cameraSSID = (ssidField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        s.cameraPass = wifiPassField.text ?? ""
        dismiss(animated: true) { self.onClose?() }
    }
}


private final class SettingsDisclosureButton: UIButton {
    var sectionTitle = ""
    var details: UIView?
    var onToggle: (() -> Void)?

    func updateTitle() {
        let collapsed = details?.superview == nil
        setTitle((collapsed ? "▸  " : "▾  ") + sectionTitle, for: .normal)
        accessibilityLabel = sectionTitle
        accessibilityValue = collapsed ? "Kapalı" : "Açık"
    }

    @objc func toggle() {
        guard let details = details, let stack = superview as? UIStackView,
              let index = stack.arrangedSubviews.firstIndex(of: self) else { return }
        if details.superview == nil {
            stack.insertArrangedSubview(details, at: index + 1)
        } else {
            details.endEditing(true)
            stack.removeArrangedSubview(details)
            details.removeFromSuperview()
        }
        updateTitle()
        onToggle?()
    }
}
