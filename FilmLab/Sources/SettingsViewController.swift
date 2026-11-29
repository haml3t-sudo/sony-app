import UIKit

final class SettingsViewController: UIViewController, UITextFieldDelegate {
    var onClose: (() -> Void)?
    private let s = AppSettings.shared
    private let stack = UIStackView()
    private let ftpSwitch = UISwitch()
    private let autoSwitch = UISwitch()
    private let portField = UITextField()
    private let userField = UITextField()
    private let passField = UITextField()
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

        section("Kameradan alma (FTP sunucusu)")
        row("FTP sunucusu açık", ftpSwitch, s.ftpEnabled)
        row("Yeni fotoğrafı otomatik aç", autoSwitch, s.autoOpen)
        field(portField, "Port", "\(s.ftpPort)", keyboard: .numberPad)
        field(userField, "Kullanıcı", s.ftpUser)
        field(passField, "Şifre", s.ftpPass)

        section("A6700 kurulum rehberi")
        let ip = NetUtil.wifiAddress() ?? "(Wi-Fi bağlı değil)"
        note("""
        1) Kamera ile bu cihaz aynı Wi-Fi ağında olsun.
           Dışarıda: iPhone'da Kişisel Erişim Noktası'nı açın, kamerayı ve iPad'i ona bağlayın.
        2) MENU → Ağ → FTP Aktarım Fonk. → Sunucu Ayarı → Sunucu 1:
           • Ana bilgisayar adı: \(ip)
           • Güvenli Protokol: Kapalı
           • Port: \(s.ftpPort)
           • Kullanıcı / Şifre: yukarıdaki değerler
           • Pasif Mod: Açık
           • Dizin: boş bırakın
        3) FTP Aktarım Fonk.: Açık · Aktarma Hedefi: Sadece JPEG
           (RAW dosyaları burada işlenmez; HEIF yerine JPEG önerilir.)
        4) "Otomatik FTP Aktarımı: Açık" yaparsanız her çekim anında gelir.
           Ya da Oynatma → FTP Aktarımı ile seçerek gönderin.
        5) Bu uygulama açık ve ekran açık kalmalı (arka planda iOS bağlantıyı keser).

        Telefona ve tablete gönderme: Kamera 'Sunucu 1'i iPad'e, 'Sunucu 2'yi iPhone'a ayarlayıp
        seçebilirsiniz. Ya da fotoğrafı iPad'e alıp Gönder → yakındaki iPhone'u seçin.
        """)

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

    func textFieldShouldReturn(_ textField: UITextField) -> Bool { textField.resignFirstResponder(); return true }

    @objc private func done() {
        view.endEditing(true)
        s.watermark = wmField.text ?? ""
        s.lensFallback = lensField.text ?? ""
        s.exportLong = [2048, 3600, 0][sizeSeg.selectedSegmentIndex]
        s.ftpEnabled = ftpSwitch.isOn
        s.autoOpen = autoSwitch.isOn
        if let p = Int(portField.text ?? ""), p > 0 && p < 65536 { s.ftpPort = p }
        if let u = userField.text, !u.isEmpty { s.ftpUser = u }
        if let p = passField.text, !p.isEmpty { s.ftpPass = p }
        dismiss(animated: true) { self.onClose?() }
    }
}
