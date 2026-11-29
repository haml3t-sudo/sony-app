import UIKit
import MultipeerConnectivity

/// Send sheet: renders the edited photo, then sends it to a nearby iPhone/iPad running the app
/// (encrypted Multipeer), saves it to Photos, or opens the system share sheet (AirDrop etc.).
final class SendViewController: UIViewController {
    private let item: PhotoItem
    private let edits: EditSettings
    private var exported: URL?
    private var progress: Progress?
    private var timer: Timer?
    private var target: MCPeerID?

    private let card = UIView()
    private let titleLabel = UILabel()
    private let modeSeg = UISegmentedControl(items: ["Düzenlenmiş", "Orijinal"])
    private let stepsLabel = UILabel()
    private let bar = UIProgressView(progressViewStyle: .default)
    private let statusLabel = UILabel()
    private let peerStack = UIStackView()
    private let saveButton = UIButton(type: .system)
    private let shareButton = UIButton(type: .system)

    private var steps: [(String, Int)] = []   // text, state 0 waiting 1 active 2 done

    init(item: PhotoItem, edits: EditSettings) {
        self.item = item; self.edits = edits
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(white: 0, alpha: 0.55)
        card.backgroundColor = Theme.panel
        card.layer.cornerRadius = 18
        view.addSubview(card)
        card.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.92),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: 460),
            card.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, multiplier: 0.9),
        ])

        titleLabel.text = "Gönder"
        titleLabel.textColor = Theme.text
        titleLabel.font = UIFont.systemFont(ofSize: 18, weight: .bold)
        let close = UIButton(type: .system)
        close.setTitle("Kapat", for: .normal)
        close.tintColor = Theme.cyan
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        let header = UIStackView(arrangedSubviews: [titleLabel, close])

        modeSeg.selectedSegmentIndex = 0
        modeSeg.tintColor = Theme.accent
        modeSeg.addTarget(self, action: #selector(modeChanged), for: .valueChanged)

        stepsLabel.numberOfLines = 0
        stepsLabel.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        let stepsBox = UIView()
        stepsBox.backgroundColor = Theme.chip
        stepsBox.layer.cornerRadius = 12
        stepsBox.addSubview(stepsLabel)
        stepsLabel.pin(to: stepsBox, insets: UIEdgeInsets(top: 12, left: 14, bottom: 12, right: 14))

        bar.progressTintColor = Theme.cyan
        bar.trackTintColor = Theme.chip
        statusLabel.textColor = Theme.text
        statusLabel.font = UIFont.systemFont(ofSize: 13)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 2

        let peersTitle = UILabel()
        peersTitle.text = "Yakındaki cihazlar (uygulama açık olmalı)"
        peersTitle.textColor = Theme.dim
        peersTitle.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        peerStack.axis = .vertical
        peerStack.spacing = 8

        saveButton.setTitle("Fotoğraflar'a Kaydet", for: .normal)
        shareButton.setTitle("Diğer… (AirDrop, Mesajlar)", for: .normal)
        for b in [saveButton, shareButton] {
            b.backgroundColor = Theme.chip
            b.tintColor = Theme.text
            b.layer.cornerRadius = 12
            b.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
            b.heightAnchor.constraint(equalToConstant: 44).isActive = true
        }
        saveButton.addTarget(self, action: #selector(saveToPhotos), for: .touchUpInside)
        shareButton.addTarget(self, action: #selector(shareSheet), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [header, modeSeg, stepsBox, bar, statusLabel, peersTitle, peerStack,
                                                   saveButton, shareButton])
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(18, after: statusLabel)
        card.addSubview(stack)
        stack.pin(to: card, insets: UIEdgeInsets(top: 16, left: 18, bottom: 18, right: 18))

        PeerShare.shared.onPeersChanged = { [weak self] in self?.rebuildPeers() }
        PeerShare.shared.onStateChanged = { [weak self] p, st in self?.peerState(p, st) }
        rebuildPeers()
        prepare()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        timer?.invalidate()
        PeerShare.shared.onPeersChanged = nil
        PeerShare.shared.onStateChanged = nil
    }

    // MARK: steps UI

    private func setSteps(_ s: [(String, Int)]) { steps = s; renderSteps() }
    private func mark(_ i: Int, _ state: Int, _ text: String? = nil) {
        guard i < steps.count else { return }
        steps[i].1 = state
        if let t = text { steps[i].0 = t }
        renderSteps()
    }
    private func renderSteps() {
        let out = NSMutableAttributedString()
        for (i, s) in steps.enumerated() {
            let sym = s.1 == 2 ? "✓" : (s.1 == 1 ? "●" : "○")
            let color = s.1 == 2 ? Theme.cyan : (s.1 == 1 ? Theme.accent : Theme.dim)
            out.append(NSAttributedString(string: "\(sym)  \(i + 1). \(s.0)\n", attributes: [.foregroundColor: color]))
        }
        stepsLabel.attributedText = out
    }

    private func setReady(_ ready: Bool) {
        [saveButton, shareButton].forEach { $0.isEnabled = ready; $0.alpha = ready ? 1 : 0.4 }
        peerStack.arrangedSubviews.forEach { ($0 as? UIButton)?.isEnabled = ready }
    }

    // MARK: export

    @objc private func modeChanged() { prepare() }

    private func prepare() {
        exported = nil
        setReady(false)
        setSteps([("Fotoğraf rötuşu", 1), ("Cihaz seçin", 0), ("Şifreli aktarım", 0), ("Tamamlandı", 0)])
        bar.setProgress(0.1, animated: false)
        if modeSeg.selectedSegmentIndex == 1 {
            exported = item.url
            mark(0, 2, "Orijinal dosya hazır")
            bar.setProgress(0.25, animated: true)
            statusLabel.text = "Hazır. Bir cihaz seçin veya kaydedin."
            setReady(true)
            return
        }
        statusLabel.text = "Fotoğraf rötuşu tamamlanıyor…"
        let it = item, e = edits
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let url = FrameRenderer.export(item: it, settings: e)
            DispatchQueue.main.async {
                guard let self = self, self.modeSeg.selectedSegmentIndex == 0 else { return }
                if let u = url {
                    self.exported = u
                    self.mark(0, 2, "Rötuş tamam (\(e.preset.name))")
                    self.bar.setProgress(0.25, animated: true)
                    self.statusLabel.text = "Hazır. Bir cihaz seçin veya kaydedin."
                    self.setReady(true)
                } else {
                    self.statusLabel.text = "Dışa aktarma başarısız (bellek?). Ayarlardan boyutu düşürün."
                }
            }
        }
    }

    // MARK: peers

    private func rebuildPeers() {
        peerStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let peers = PeerShare.shared.peers
        if peers.isEmpty {
            let l = UILabel()
            l.text = "Aranıyor… Diğer cihazda FilmLab'ı açın."
            l.textColor = Theme.dim; l.font = UIFont.systemFont(ofSize: 13)
            peerStack.addArrangedSubview(l)
            return
        }
        for (i, p) in peers.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle("📲  \(p.displayName)", for: .normal)
            b.contentHorizontalAlignment = .left
            b.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
            b.backgroundColor = Theme.accent
            b.tintColor = .black
            b.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .bold)
            b.layer.cornerRadius = 12
            b.heightAnchor.constraint(equalToConstant: 46).isActive = true
            b.tag = i
            b.isEnabled = exported != nil
            b.addTarget(self, action: #selector(peerTapped(_:)), for: .touchUpInside)
            peerStack.addArrangedSubview(b)
        }
    }

    @objc private func peerTapped(_ b: UIButton) {
        let peers = PeerShare.shared.peers
        guard b.tag < peers.count, exported != nil else { return }
        let p = peers[b.tag]
        target = p
        titleLabel.text = p.displayName
        mark(1, 1, "\(p.displayName) bağlanıyor…")
        mark(2, 0, "Şifreli aktarım"); mark(3, 0, "Tamamlandı")
        statusLabel.text = "256-bit şifreli bağlantı kuruluyor…"
        bar.setProgress(0.35, animated: true)
        PeerShare.shared.connect(p)
    }

    private func peerState(_ p: MCPeerID, _ st: MCSessionState) {
        guard p == target else { return }
        switch st {
        case .connected:
            if progress == nil { startTransfer(to: p) }
        case .notConnected:
            if progress == nil || (progress?.fractionCompleted ?? 0) < 1 {
                mark(1, 0, "Bağlantı kurulamadı – tekrar deneyin")
                statusLabel.text = "Diğer cihazda uygulama açık ve ekran açık olmalı."
                progress = nil; timer?.invalidate()
            }
        default: break
        }
    }

    private func startTransfer(to p: MCPeerID) {
        guard let url = exported else { return }
        mark(1, 2, "'\(p.displayName)' bağlandı")
        mark(2, 1, "Şifreli gönderiliyor…")
        let name = modeSeg.selectedSegmentIndex == 1 ? item.name : url.lastPathComponent
        progress = PeerShare.shared.send(url, name: name, to: p) { [weak self] err in
            guard let self = self else { return }
            self.timer?.invalidate()
            if let e = err {
                self.mark(2, 0, "Aktarım hatası"); self.statusLabel.text = e.localizedDescription
            } else {
                self.mark(2, 2, "Şifreli aktarım tamam")
                self.mark(3, 2, "\(p.displayName) cihazına ulaştı")
                self.bar.setProgress(1, animated: true)
                self.statusLabel.text = "Gönderildi ✓"
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            self.progress = nil
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self = self, let pr = self.progress else { return }
            let f = pr.fractionCompleted
            self.bar.setProgress(Float(0.4 + f * 0.6), animated: true)
            self.statusLabel.text = "Şifreli gönderiliyor (\(Int(f * 100))%)"
        }
    }

    // MARK: local save / share

    @objc private func saveToPhotos() {
        guard let u = exported, let img = UIImage(contentsOfFile: u.path) else { return }
        UIImageWriteToSavedPhotosAlbum(img, self, #selector(saved(_:didFinishSavingWithError:contextInfo:)), nil)
        statusLabel.text = "Kaydediliyor…"
    }

    @objc private func saved(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer) {
        statusLabel.text = error == nil ? "Fotoğraflar'a kaydedildi ✓" : "Kaydedilemedi: izin verin (Ayarlar → Gizlilik → Fotoğraflar)"
        if error == nil { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }

    @objc private func shareSheet(_ sender: UIButton) {
        guard let u = exported else { return }
        let a = UIActivityViewController(activityItems: [u], applicationActivities: nil)
        a.popoverPresentationController?.sourceView = sender
        a.popoverPresentationController?.sourceRect = sender.bounds
        present(a, animated: true)
    }

    @objc private func closeTapped() { dismiss(animated: true) }
}
