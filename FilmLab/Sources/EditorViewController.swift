import UIKit

/// Main screen: photo preview, film chips, frame / EXIF / watermark toggles.
final class EditorViewController: UIViewController {
    private var item: PhotoItem?
    private var edits = EditSettings()
    private var info = PhotoInfo()
    private var sourceCG: CGImage?
    private var source: CIImage?

    private let renderQueue = DispatchQueue(label: "render", qos: .userInitiated)
    private var rendering = false
    private var pending = false

    // UI
    private let statusDot = UIView()
    private let statusLabel = UILabel()
    private let imageView = UIImageView()
    private let emptyLabel = UILabel()
    private let starButton = Icon.star.button()
    private let filmStack = UIStackView()
    private var filmChips: [String: Chip] = [:]
    private let filmScroll = UIScrollView()
    private let categorySeg = UISegmentedControl(items: FilmCategory.allCases.map { $0.title })
    private let adjustChip = Chip("Ayarlar")
    private let effectsChip = Chip("Efektler")
    private let frameChip = Chip("Çerçeve")
    private let dateChip = Chip("Tarih")
    private let infoChip = Chip("EXIF")
    private let wmChip = Chip("Filigran")
    private let adjustPanel = UIView()
    private let effectsPanel = UIView()
    private let printSeg = UISegmentedControl(items: ["Baskı yok", "Sinema baskı", "Sıcak kâğıt"])
    private static let printIds = ["none", "p_cinema", "p_paper"]
    private var sliders: [String: SliderRow] = [:]
    private var actionButtons: [UIButton] = []

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        buildUI()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(updateStatus), name: .cameraStatusChanged, object: nil)
        nc.addObserver(self, selector: #selector(newCameraPhoto(_:)), name: .newCameraPhoto, object: nil)
        nc.addObserver(self, selector: #selector(becameActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        PeerShare.shared.onReceived = { [weak self] url, from in
            self?.toast("\(from) → fotoğraf geldi")
            if AppSettings.shared.autoOpen { self?.load(PhotoItem(url: url, box: .received, date: Date())) }
        }
        updateStatus()
        if let first = PhotoStore.shared.all().first { load(first) } else { showEmpty() }
    }

    // MARK: layout

    private func buildUI() {
        // top bar
        statusDot.backgroundColor = Theme.dim
        statusDot.layer.cornerRadius = 5
        statusDot.widthAnchor.constraint(equalToConstant: 10).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 10).isActive = true
        statusLabel.textColor = Theme.dim
        statusLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.7
        let grid = Icon.grid.button(), share = Icon.share.button(tint: Theme.cyan)
        let trash = Icon.trash.button(), gear = Icon.gear.button()
        grid.addTarget(self, action: #selector(openGallery), for: .touchUpInside)
        starButton.addTarget(self, action: #selector(toggleStar), for: .touchUpInside)
        share.addTarget(self, action: #selector(openSend), for: .touchUpInside)
        trash.addTarget(self, action: #selector(deletePhoto), for: .touchUpInside)
        gear.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        actionButtons = [starButton, share, trash]
        let left = UIStackView(arrangedSubviews: [statusDot, statusLabel])
        left.spacing = 8; left.alignment = .center
        let right = UIStackView(arrangedSubviews: [grid, starButton, share, trash, gear])
        right.spacing = 4
        right.setContentCompressionResistancePriority(.required, for: .horizontal)
        let topBar = UIStackView(arrangedSubviews: [left, right])
        topBar.alignment = .center; topBar.spacing = 8
        topBar.isLayoutMarginsRelativeArrangement = true
        topBar.layoutMargins = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 8)

        // image
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(compare(_:)))
        hold.minimumPressDuration = 0.2
        imageView.addGestureRecognizer(hold)
        let swL = UISwipeGestureRecognizer(target: self, action: #selector(swipe(_:))); swL.direction = .left
        let swR = UISwipeGestureRecognizer(target: self, action: #selector(swipe(_:))); swR.direction = .right
        imageView.addGestureRecognizer(swL); imageView.addGestureRecognizer(swR)
        let imageBox = UIView()
        imageBox.addSubview(imageView)
        imageView.pin(to: imageBox, insets: UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12))
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.textColor = Theme.dim
        emptyLabel.font = UIFont.systemFont(ofSize: 15)
        imageBox.addSubview(emptyLabel)
        emptyLabel.pin(to: imageBox, insets: UIEdgeInsets(top: 20, left: 30, bottom: 20, right: 30))
        imageBox.setContentHuggingPriority(.defaultLow, for: .vertical)
        imageBox.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        // adjust + effects panels
        buildAdjustPanel()
        buildEffectsPanel()

        // film category + chips
        categorySeg.tintColor = Theme.accent
        categorySeg.selectedSegmentIndex = 0
        categorySeg.addTarget(self, action: #selector(categoryChanged), for: .valueChanged)
        let catBox = UIView()
        catBox.addSubview(categorySeg)
        categorySeg.pin(to: catBox, insets: UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12))
        filmStack.spacing = 8
        filmStack.isLayoutMarginsRelativeArrangement = true
        filmStack.layoutMargins = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        rebuildFilmChips()
        filmScroll.showsHorizontalScrollIndicator = false
        filmScroll.addSubview(filmStack)
        filmStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            filmStack.leadingAnchor.constraint(equalTo: filmScroll.leadingAnchor),
            filmStack.trailingAnchor.constraint(equalTo: filmScroll.trailingAnchor),
            filmStack.topAnchor.constraint(equalTo: filmScroll.topAnchor),
            filmStack.bottomAnchor.constraint(equalTo: filmScroll.bottomAnchor),
            filmStack.heightAnchor.constraint(equalTo: filmScroll.heightAnchor),
        ])
        filmScroll.heightAnchor.constraint(equalToConstant: 40).isActive = true

        // bottom toggles
        adjustChip.onColor = Theme.cyan
        effectsChip.onColor = Theme.cyan
        adjustChip.addTarget(self, action: #selector(toggleAdjust), for: .touchUpInside)
        effectsChip.addTarget(self, action: #selector(toggleEffects), for: .touchUpInside)
        frameChip.addTarget(self, action: #selector(cycleFrame), for: .touchUpInside)
        dateChip.addTarget(self, action: #selector(toggleDate), for: .touchUpInside)
        infoChip.addTarget(self, action: #selector(toggleInfo), for: .touchUpInside)
        wmChip.addTarget(self, action: #selector(toggleWatermark), for: .touchUpInside)
        let toggles = UIStackView(arrangedSubviews: [adjustChip, effectsChip, frameChip, dateChip, infoChip, wmChip])
        toggles.spacing = 8
        toggles.isLayoutMarginsRelativeArrangement = true
        toggles.layoutMargins = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        // horizontally scrollable so narrow iPhone screens never squeeze the chips
        let toggleScroll = UIScrollView()
        toggleScroll.showsHorizontalScrollIndicator = false
        toggleScroll.addSubview(toggles)
        toggles.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            toggles.leadingAnchor.constraint(equalTo: toggleScroll.leadingAnchor),
            toggles.trailingAnchor.constraint(equalTo: toggleScroll.trailingAnchor),
            toggles.topAnchor.constraint(equalTo: toggleScroll.topAnchor),
            toggles.bottomAnchor.constraint(equalTo: toggleScroll.bottomAnchor),
            toggles.heightAnchor.constraint(equalTo: toggleScroll.heightAnchor),
            toggles.widthAnchor.constraint(greaterThanOrEqualTo: toggleScroll.widthAnchor),
            toggleScroll.heightAnchor.constraint(equalToConstant: 36),
        ])

        let main = UIStackView(arrangedSubviews: [topBar, imageBox, adjustPanel, effectsPanel, catBox, filmScroll, toggleScroll])
        main.axis = .vertical
        main.spacing = 10
        view.addSubview(main)
        main.translatesAutoresizingMaskIntoConstraints = false
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: g.leadingAnchor),
            main.trailingAnchor.constraint(equalTo: g.trailingAnchor),
            main.topAnchor.constraint(equalTo: g.topAnchor, constant: 6),
            main.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -10),
            topBar.heightAnchor.constraint(equalToConstant: 44),
        ])
        adjustPanel.isHidden = true
        effectsPanel.isHidden = true
    }

    private func addSlider(_ stack: UIStackView, _ key: String, _ name: String, _ mn: Float, _ mx: Float,
                           fmt: ((Float) -> String)? = nil, apply: @escaping (inout EditSettings, Double) -> Void) {
        let r = SliderRow(name, min: mn, max: mx)
        if let f = fmt { r.format = f }
        r.onChange = { [weak self] v in
            guard let self = self else { return }
            apply(&self.edits, Double(v)); self.editsChanged()
        }
        sliders[key] = r
        stack.addArrangedSubview(r)
    }

    private func installPanel(_ panel: UIView, _ stack: UIStackView) {
        panel.backgroundColor = Theme.panel
        panel.layer.cornerRadius = 14
        panel.clipsToBounds = true      // while sliding, contents must not draw over the buttons below
        let scroll = UIScrollView()
        panel.addSubview(scroll)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        // below "required": the stack view collapses a hidden panel to zero height
        let height = panel.heightAnchor.constraint(equalToConstant: 230)
        let bottom = scroll.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -10)
        height.priority = UILayoutPriority(999)
        bottom.priority = UILayoutPriority(998)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 14),
            scroll.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -14),
            scroll.topAnchor.constraint(equalTo: panel.topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor),
            height, bottom,
        ])
    }

    /// Dehancer-style film effects + Dazz-style artefacts.
    private func buildEffectsPanel() {
        let stack = UIStackView()
        stack.axis = .vertical; stack.spacing = 10
        let pct: (Float) -> String = { "\(Int($0))%" }
        let signed: (Float) -> String = { String(format: "%+.0f", $0) }
        addSlider(stack, "halation", "Halation (kırmızı hale)", 0, 100, fmt: pct) { $0.halation = $1 / 100 }
        addSlider(stack, "bloom", "Bloom (parlama)", 0, 100, fmt: pct) { $0.bloom = $1 / 100 }
        addSlider(stack, "leak", "Işık sızıntısı", 0, 100, fmt: pct) { $0.leak = $1 / 100 }
        addSlider(stack, "dust", "Toz & çizik", 0, 100, fmt: pct) { $0.dust = $1 / 100 }
        let cmyTitle = UILabel()
        cmyTitle.text = "CMY renk kafası (baskı filtresi)"
        cmyTitle.textColor = Theme.accent
        cmyTitle.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        stack.addArrangedSubview(cmyTitle)
        addSlider(stack, "cyan", "Camgöbeği (C)", -50, 50, fmt: signed) { $0.cyan = $1 }
        addSlider(stack, "magenta", "Macenta (M)", -50, 50, fmt: signed) { $0.magenta = $1 }
        addSlider(stack, "yellow", "Sarı (Y)", -50, 50, fmt: signed) { $0.yellow = $1 }
        printSeg.tintColor = Theme.accent
        printSeg.addTarget(self, action: #selector(printChanged), for: .valueChanged)
        stack.addArrangedSubview(printSeg)
        installPanel(effectsPanel, stack)
    }

    private func buildAdjustPanel() {
        let stack = UIStackView()
        stack.axis = .vertical; stack.spacing = 10
        func add(_ key: String, _ name: String, _ mn: Float, _ mx: Float, fmt: ((Float) -> String)? = nil,
                 apply: @escaping (inout EditSettings, Double) -> Void) {
            addSlider(stack, key, name, mn, mx, fmt: fmt, apply: apply)
        }
        let pct: (Float) -> String = { "\(Int($0))%" }
        add("strength", "Film yoğunluğu", 0, 100, fmt: pct) { $0.strength = $1 / 100 }
        add("grain", "Gren", 0, 100, fmt: pct) { $0.grain = $1 / 100 }
        add("grainSize", "Gren boyutu", 50, 250, fmt: pct) { $0.grainSize = $1 / 100 }
        add("exposure", "Pozlama", -2, 2, fmt: { String(format: "%+.1f EV", $0) }) { $0.exposure = $1 }
        add("temperature", "Sıcaklık (WB)", -100, 100) { $0.temperature = $1 }
        add("tint", "Renk tonu", -100, 100) { $0.tint = $1 }
        add("contrast", "Kontrast", -50, 50) { $0.contrast = $1 }
        add("saturation", "Doygunluk", -100, 100) { $0.saturation = $1 }
        add("shadows", "Gölgeler", -100, 100) { $0.shadows = $1 }
        add("highlights", "Vurgular", -100, 0) { $0.highlights = $1 }
        add("vignette", "Vinyet", 0, 100, fmt: pct) { $0.vignette = $1 / 100 }
        let reset = UIButton(type: .system)
        reset.setTitle("Ayarları sıfırla", for: .normal)
        reset.tintColor = Theme.red
        reset.addTarget(self, action: #selector(resetAdjust), for: .touchUpInside)
        stack.addArrangedSubview(reset)

        installPanel(adjustPanel, stack)
    }

    // MARK: state → UI

    /// Chip id of the current look: "retro:<id>" for retro bundles, else the film id.
    private var selectedChipId: String { return edits.retro.isEmpty ? edits.film : "retro:" + edits.retro }

    private func rebuildFilmChips() {
        filmStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        filmChips.removeAll()
        let cat = FilmCategory(rawValue: categorySeg.selectedSegmentIndex) ?? .color
        let entries: [(String, String)] = cat == .retro
            ? RetroPreset.all.map { ("retro:" + $0.id, $0.name) }
            : FilmPreset.inCategory(cat).map { ($0.id, $0.name) }
        for (id, name) in entries {
            let c = Chip(name)
            c.accessibilityIdentifier = id
            c.addTarget(self, action: #selector(pickFilm(_:)), for: .touchUpInside)
            c.isOn = id == selectedChipId
            filmChips[id] = c
            filmStack.addArrangedSubview(c)
        }
        filmScroll.setContentOffset(.zero, animated: false)
    }

    /// Shows the category that contains the current look.
    private func selectCategoryForCurrentLook() {
        let cat: FilmCategory = edits.retro.isEmpty ? edits.preset.category : .retro
        if categorySeg.selectedSegmentIndex != cat.rawValue {
            categorySeg.selectedSegmentIndex = cat.rawValue
            rebuildFilmChips()
        }
    }

    private func syncControls() {
        for (id, c) in filmChips { c.isOn = id == selectedChipId }
        frameChip.setTitle("Çerçeve: \(edits.frame.title)", for: .normal)
        frameChip.isOn = edits.frame != .none
        dateChip.isOn = edits.dateStamp
        printSeg.selectedSegmentIndex = EditorViewController.printIds.firstIndex(of: edits.print) ?? 0
        sliders["halation"]?.set(edits.halation * 100)
        sliders["bloom"]?.set(edits.bloom * 100)
        sliders["leak"]?.set(edits.leak * 100)
        sliders["dust"]?.set(edits.dust * 100)
        sliders["cyan"]?.set(edits.cyan)
        sliders["magenta"]?.set(edits.magenta)
        sliders["yellow"]?.set(edits.yellow)
        infoChip.isOn = edits.showInfo
        wmChip.isOn = edits.watermarkOn
        let fav = item.map { PhotoStore.shared.isFavorite($0) } ?? false
        starButton.setImage((fav ? Icon.starFill : Icon.star).image(), for: .normal)
        starButton.tintColor = fav ? Theme.accent : Theme.text
        sliders["strength"]?.set(edits.strength * 100)
        sliders["grain"]?.set(edits.effectiveGrain * 100)
        sliders["grainSize"]?.set(edits.grainSize * 100)
        sliders["exposure"]?.set(edits.exposure)
        sliders["temperature"]?.set(edits.temperature)
        sliders["tint"]?.set(edits.tint)
        sliders["contrast"]?.set(edits.contrast)
        sliders["saturation"]?.set(edits.saturation)
        sliders["shadows"]?.set(edits.shadows)
        sliders["highlights"]?.set(edits.highlights)
        sliders["vignette"]?.set(edits.vignette * 100)
        actionButtons.forEach { $0.isEnabled = item != nil }
        if let c = filmChips[selectedChipId] {
            filmScroll.scrollRectToVisible(c.frame.insetBy(dx: -40, dy: 0), animated: true)
        }
    }

    private func showEmpty() {
        item = nil; source = nil; sourceCG = nil
        imageView.image = nil
        emptyLabel.isHidden = false
        emptyLabel.text = setupText()
        syncControls()
    }

    private func setupText() -> String {
        return """
        Henüz fotoğraf yok.

        A6700: MENU → Ağ → Bğl./PC Uzaktan → PC Uzaktan Fonk.
        • PC Uzaktan: Açık  • Wi-Fi Direct Bilg. → SSID / şifre
        Ağ Seçeneği → Erişim Kimlik Doğr.: Kapalı
        Uzaktan Çekim Ayarı → Kayıt Hedefi: Hedef+Kamera

        FilmLab Ayarlar → kamera Wi-Fi adını ve şifresini girin.
        “Kamera Wi-Fi’sine şimdi bağlan” düğmesine basın. iOS sorarsa
        katılmayı onaylayın. FilmLab açıkken bağlantı yeniden denenir.

        Uygulama kapalıyken çekilenler: Galeri → İçe aktar.
        """
    }

    @objc private func becameActive() { scheduleRender() }

    @objc private func updateStatus() {
        let cam = CameraLink.shared
        switch cam.state {
        case .connected(let model, _):
            statusDot.backgroundColor = Theme.green
            statusLabel.text = "\(model) bağlı · \(cam.receivedCount) foto"
        case .searching, .connecting:
            statusDot.backgroundColor = Theme.accent
            statusLabel.text = "Kamera bağlantısı aranıyor…"
        case .failed(let e):
            statusDot.backgroundColor = Theme.red
            statusLabel.text = e
        case .browsingCard:
            statusDot.backgroundColor = Theme.cyan
            statusLabel.text = "SD kart açık · canlı aktarım duraklatıldı"
        case .stopped:
            statusDot.backgroundColor = Theme.dim
            statusLabel.text = "Kamera bağlantısı kapalı"
        }
        if item == nil { emptyLabel.text = setupText() }
    }

    // MARK: loading & rendering

    func load(_ it: PhotoItem) {
        item = it
        edits = PhotoStore.shared.edits(for: it)
        emptyLabel.isHidden = true
        selectCategoryForCurrentLook()
        syncControls()
        let maxPx = Int(min(1600, max(view.bounds.width, view.bounds.height) * UIScreen.main.scale))
        renderQueue.async { [weak self] in
            let cg = FilmEngine.loadImage(it.url, maxPixel: maxPx)
            let inf = PhotoInfo.read(it.url)
            DispatchQueue.main.async {
                guard let self = self, self.item == it else { return }
                guard let cg = cg else { self.toast("Fotoğraf açılamadı (\(it.name))"); return }
                self.sourceCG = cg
                self.source = CIImage(cgImage: cg)
                self.info = inf
                self.scheduleRender()
            }
        }
    }

    private func editsChanged() {
        if let it = item { PhotoStore.shared.saveEdits(edits, for: it) }
        syncControls()
        scheduleRender()
    }

    private func scheduleRender() {
        // no GPU work in the background (the app can run there for Bluetooth events)
        guard UIApplication.shared.applicationState != .background else { return }
        guard let src = source else { return }
        if rendering { pending = true; return }
        rendering = true
        let e = edits, inf = info
        let wm = e.watermarkOn ? AppSettings.shared.watermark : nil
        let name = item?.name ?? ""
        renderQueue.async { [weak self] in
            let engine = FilmEngine.shared
            let out = engine.render(engine.process(src, e, seed: FilmEngine.seed(for: name))).map {
                FrameRenderer.compose($0, info: inf, settings: e, watermark: wm, seedName: name)
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                // drop results of a photo that is no longer on screen
                if let o = out, self.item?.name == name { self.imageView.image = o }
                self.rendering = false
                if self.pending { self.pending = false; self.scheduleRender() }
            }
        }
    }

    // MARK: actions

    @objc private func pickFilm(_ sender: Chip) {
        guard let id = sender.accessibilityIdentifier else { return }
        if id.hasPrefix("retro:") {
            let rid = String(id.dropFirst(6))
            guard let r = RetroPreset.all.first(where: { $0.id == rid }) else { return }
            edits.resetLook()
            r.apply(&edits)
            edits.retro = rid
        } else {
            edits.film = id
            edits.retro = ""
            edits.grain = nil  // take film default grain
        }
        UISelectionFeedbackGenerator().selectionChanged()
        editsChanged()
    }

    @objc private func categoryChanged() { rebuildFilmChips() }

    @objc private func printChanged() {
        edits.print = EditorViewController.printIds[max(0, printSeg.selectedSegmentIndex)]
        editsChanged()
    }

    private func showPanel(adjust: Bool, effects: Bool) {
        adjustChip.isOn = adjust
        effectsChip.isOn = effects
        UIView.animate(withDuration: 0.2) {
            // UIStackView counts repeated `isHidden = true` inside animations and then ignores the
            // matching `false`, leaving a panel stuck. Assign only when the value really changes.
            for (panel, show) in [(self.adjustPanel, adjust), (self.effectsPanel, effects)] where panel.isHidden == show {
                panel.isHidden = !show
            }
            self.view.layoutIfNeeded()
        }
    }

    @objc private func toggleAdjust() { showPanel(adjust: !adjustChip.isOn, effects: false) }
    @objc private func toggleEffects() { showPanel(adjust: false, effects: !effectsChip.isOn) }
    @objc private func toggleDate() { edits.dateStamp.toggle(); editsChanged() }

    @objc private func cycleFrame() {
        let all = FrameStyle.allCases
        let i = all.firstIndex(of: edits.frame) ?? 0
        edits.frame = all[(i + 1) % all.count]
        editsChanged()
    }

    @objc private func toggleInfo() { edits.showInfo.toggle(); editsChanged() }

    @objc private func toggleWatermark() {
        edits.watermarkOn.toggle()
        if edits.watermarkOn && AppSettings.shared.watermark.isEmpty { toast("Filigran yazısını ayarlardan girin") }
        editsChanged()
    }

    @objc private func resetAdjust() {
        let keep = edits
        edits = EditSettings()
        edits.film = keep.film; edits.retro = keep.retro; edits.frame = keep.frame; edits.showInfo = keep.showInfo
        edits.watermarkOn = keep.watermarkOn; edits.dateStamp = keep.dateStamp; edits.print = keep.print
        editsChanged()
    }

    @objc private func compare(_ g: UILongPressGestureRecognizer) {
        guard let cg = sourceCG else { return }
        switch g.state {
        case .began: imageView.image = UIImage(cgImage: cg)
        case .ended, .cancelled, .failed: scheduleRender()
        default: break
        }
    }

    @objc private func swipe(_ g: UISwipeGestureRecognizer) {
        guard let it = item else { return }
        let list = PhotoStore.shared.all()
        guard let i = list.firstIndex(where: { $0.id == it.id }) else { return }
        let j = g.direction == .left ? i + 1 : i - 1
        if j >= 0 && j < list.count { load(list[j]) }
    }

    @objc private func newCameraPhoto(_ n: Notification) {
        guard let url = n.object as? URL else { return }
        toast("📷 Yeni fotoğraf: \(url.lastPathComponent)")
        if AppSettings.shared.autoOpen || item == nil { load(PhotoItem(url: url, box: .camera, date: Date())) }
    }

    @objc private func toggleStar() {
        guard let it = item else { return }
        PhotoStore.shared.setFavorite(it, !PhotoStore.shared.isFavorite(it))
        syncControls()
    }

    @objc private func deletePhoto(_ sender: UIButton) {
        guard let it = item else { return }
        let a = UIAlertController(title: "Fotoğraf silinsin mi?", message: it.name, preferredStyle: .actionSheet)
        a.addAction(UIAlertAction(title: "Sil", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            let list = PhotoStore.shared.all()
            let idx = list.firstIndex(where: { $0.id == it.id }) ?? 0
            PhotoStore.shared.delete(it)
            let rest = PhotoStore.shared.all()
            if rest.isEmpty { self.showEmpty() } else { self.load(rest[min(idx, rest.count - 1)]) }
        })
        a.addAction(UIAlertAction(title: "Vazgeç", style: .cancel))
        a.popoverPresentationController?.sourceView = sender
        a.popoverPresentationController?.sourceRect = sender.bounds
        present(a, animated: true)
    }

    @objc private func openGallery() {
        let g = GalleryViewController()
        g.onPick = { [weak self] it in self?.load(it) }
        let nav = UINavigationController(rootViewController: g)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    @objc private func openSend() {
        guard let it = item else { return }
        let s = SendViewController(item: it, edits: edits)
        s.modalPresentationStyle = .overFullScreen
        s.modalTransitionStyle = .crossDissolve
        present(s, animated: true)
    }

    @objc private func openSettings() {
        let s = SettingsViewController()
        s.onClose = { [weak self] in
            CameraLink.shared.stop()
            if AppSettings.shared.cameraEnabled { CameraLink.shared.start() }
            self?.updateStatus()
            self?.scheduleRender()
        }
        let nav = UINavigationController(rootViewController: s)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }
}
