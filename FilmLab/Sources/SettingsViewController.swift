import UIKit

final class SettingsViewController: UIViewController, UITextFieldDelegate {
    var onClose: (() -> Void)?
    private let s = AppSettings.shared
    private let stack = UIStackView()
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
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))

        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)
        scroll.pin(to: view)
        stack.axis = .vertical
        stack.spacing = 10
        scroll.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -30),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -36),
        ])

        section("Filigran")
        field(wmField, "Filigran yazısı (ör. @kullaniciadi)", s.watermark)
        section("Lens adı (EXIF boşsa, adaptörlü lensler için)")
        field(lensField, "ör. Minolta AF 50mm f1.7", s.lensFallback)

        section("Dışa aktarma boyutu")
        sizeSeg.tintColor = Theme.accent
        sizeSeg.selectedSegmentIndex = s.exportLong == 2048 ? 0 : (s.exportLong == 0 ? 2 : 1)
        stack.addArrangedSubview(sizeSeg)
        note("Eski iPad'lerde (iOS 12) 'Tam' bellek yetmezliği yapabilir; 3600 önerilir.")

        section("Kamera bağlantısı (Wi-Fi Direct · PC Uzaktan)")
        row("Kamera bağlantısı açık", camSwitch, s.cameraEnabled)
        row("Yeni fotoğrafı otomatik aç", autoSwitch, s.autoOpen)
        field(ssidField, "Kamera Wi-Fi adı (DIRECT-…)", s.cameraSSID)
        field(wifiPassField, "Kamera Wi-Fi şifresi", s.cameraPass)
        let joinButton = UIButton(type: .system)
        joinButton.setTitle("Kamera Wi-Fi'sine şimdi bağlan", for: .normal)
        joinButton.tintColor = Theme.cyan
        joinButton.addTarget(self, action: #selector(joinNow), for: .touchUpInside)
        stack.addArrangedSubview(joinButton)
        joinResult.numberOfLines = 0
        joinResult.textColor = Theme.dim
        joinResult.font = UIFont.systemFont(ofSize: 12)
        joinResult.text = WifiJoiner.lastResult.isEmpty
            ? "Kamera ağını bir kez kaydedin. FilmLab bağlantı kopunca yeniden katılmayı dener."
            : WifiJoiner.lastResult
        stack.addArrangedSubview(joinResult)
        field(hostField, "Kamera IP (boş = otomatik)", s.cameraHost, keyboard: .numbersAndPunctuation)

        let bleButton = UIButton(type: .system)
        bleButton.setTitle("Bluetooth teşhisi (deneysel)", for: .normal)
        bleButton.tintColor = Theme.cyan
        bleButton.addTarget(self, action: #selector(openBLE), for: .touchUpInside)
        stack.addArrangedSubview(bleButton)

        section("A6700 kurulum (bir kez)")
        note("""
        1) MENU → Ağ → Ağ Seçeneği → Erişim Kimlik Doğr. Ayarları → Erişim Kimlik Doğr.: Kapalı
           (Açıkken kamera SSH ile şifreli kimlik doğrulama ister; bu uygulama desteklemiyor.)
        2) MENU → Ağ → Bğl./PC Uzaktan → Uzaktan Çekim Ayarı:
           • Fotoğraf Kayıt Hedefi: Hedef+Kamera (kartta da kalsın)
           • Kayıt Görüntü Boyutu: Orijinal veya 2M
           • RAW+J Kayıt Görüntüsü: Sadece JPEG
        3) MENU → Ağ → Bğl./PC Uzaktan → PC Uzaktan Fonk. → PC Uzaktan: Açık
           → Wi-Fi Direct Bilg.: SSID ve şifreyi görün.
        4) iPad: Ayarlar → Wi-Fi → DIRECT-… ağına bağlanın (şifre bir kez girilir, iPad hatırlar).
        5) Uygulamayı açın: üstteki nokta yeşile döner ("ILCE-6700 bağlı").
           Artık kameranın deklanşörüne basın; fotoğraf iPad'e kendiliğinden gelir.

        • Kamera bir telefona (Creators' App) bağlıyken PC Uzaktan çalışmaz.
        • Ekran kilitlenirse bağlantı kopar; uygulama açılınca kendiliğinden yeniden bağlanır.
        • Menü adları kameranın dil ayarına göre biraz farklı olabilir.
        """)

        section("Bağlantı günlüğü")
        logLabel.numberOfLines = 0
        logLabel.textColor = Theme.dim
        logLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        logLabel.text = CameraLink.shared.logLines.suffix(30).joined(separator: "\n")
        if logLabel.text?.isEmpty ?? true { logLabel.text = "(henüz kayıt yok)" }
        stack.addArrangedSubview(logLabel)

        section("Dosyalar")
        note("Orijinaller Dosyalar uygulamasında: Bu iPad'de → FilmLab → Kamera / Gelen.")
    }

    private func section(_ t: String) {
        let l = UILabel()
        l.text = t.uppercased()
        l.textColor = Theme.accent
        l.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        stack.setCustomSpacing(22, after: stack.arrangedSubviews.last ?? l)
        stack.addArrangedSubview(l)
    }

    private func note(_ t: String) {
        let l = UILabel()
        l.text = t
        l.numberOfLines = 0
        l.textColor = Theme.dim
        l.font = UIFont.systemFont(ofSize: 13)
        stack.addArrangedSubview(l)
    }

    private func field(_ f: UITextField, _ placeholder: String, _ value: String, keyboard: UIKeyboardType = .default) {
        f.text = value
        f.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: Theme.dim])
        f.textColor = Theme.text
        f.backgroundColor = Theme.panel
        f.layer.cornerRadius = 10
        f.keyboardType = keyboard
        f.keyboardAppearance = .dark
        f.autocapitalizationType = .none
        f.autocorrectionType = .no
        f.clearButtonMode = .whileEditing
        f.delegate = self
        f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 10)); f.leftViewMode = .always
        f.heightAnchor.constraint(equalToConstant: 44).isActive = true
        stack.addArrangedSubview(f)
    }

    private func row(_ title: String, _ sw: UISwitch, _ on: Bool) {
        let l = UILabel()
        l.text = title; l.textColor = Theme.text
        sw.isOn = on; sw.onTintColor = Theme.accent
        let r = UIStackView(arrangedSubviews: [l, sw])
        r.alignment = .center
        stack.addArrangedSubview(r)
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
        joinResult.text = "Bağlanılıyor…"
        WifiJoiner.joinSavedCamera(interactive: true) { [weak self] msg in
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
