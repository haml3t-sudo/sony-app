import UIKit

final class CameraCardViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let grid = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
    private var selecting = false
    private var previewOpen = false
    private var lastGridWidth: CGFloat = 0
    private let status = UILabel()
    private let progress = UIProgressView(progressViewStyle: .default)
    private let actions = UIStackView()
    private let more = UIButton(type: .system)
    private let selectedButton = UIButton(type: .system)
    private let allButton = UIButton(type: .system)
    private let thumbnails = NSCache<NSNumber, UIImage>()

    private var session: UUID?
    private var handles: [UInt32] = []
    private var photos: [CameraLink.CardPhoto] = []
    private var selected: Set<UInt32> = []
    private var missingThumbnails: Set<UInt32> = []
    private var nextHandle = 0
    private var loading = false
    private var downloading = false
    private var readingThumbnail = false
    private var batch: [UInt32] = []
    private var batchIndex = 0
    private var saved = 0
    private var alreadySaved = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Kamera kartı"
        view.backgroundColor = Theme.bg
        thumbnails.countLimit = 60
        thumbnails.totalCostLimit = 8 * 1024 * 1024

        status.textColor = Theme.dim
        status.font = .preferredFont(forTextStyle: .footnote)
        status.numberOfLines = 0
        status.adjustsFontForContentSizeCategory = true
        status.accessibilityTraits.insert(.updatesFrequently)

        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Seç", style: .plain,
                                                                  target: self, action: #selector(toggleSelection))
        grid.backgroundColor = Theme.bg
        grid.register(CameraCardCell.self, forCellWithReuseIdentifier: "photo")
        grid.dataSource = self
        grid.delegate = self
        grid.accessibilityLabel = "Kamera kartındaki JPEG’ler"

        configure(more, title: "Daha fazla yükle", action: #selector(loadMore))
        configure(selectedButton, title: "Seçilenleri indir", action: #selector(downloadSelected))
        configure(allButton, title: "Tüm JPEG’leri indir", action: #selector(confirmDownloadAll))
        [selectedButton, allButton].forEach { actions.addArrangedSubview($0) }
        actions.distribution = .fillEqually
        actions.spacing = 8

        progress.progressTintColor = Theme.accent
        progress.trackTintColor = Theme.chip
        progress.isHidden = true
        progress.accessibilityLabel = "Kart aktarım ilerlemesi"
        let stack = UIStackView(arrangedSubviews: [status, progress, grid, more, actions])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -10),
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(cardClosed(_:)), name: .cameraCardClosed, object: nil)
        open()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let axis: NSLayoutConstraint.Axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            && view.bounds.width < 650 ? .vertical : .horizontal
        if actions.axis != axis { actions.axis = axis }
        if grid.bounds.width != lastGridWidth {
            lastGridWidth = grid.bounds.width
            grid.collectionViewLayout.invalidateLayout()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isMovingFromParent || navigationController?.isBeingDismissed == true else { return }
        releaseCard()
    }

    private func configure(_ button: UIButton, title: String, action: Selector) {
        button.setTitle(title, for: .normal)
        button.tintColor = Theme.accent
        button.backgroundColor = Theme.panel
        button.layer.cornerRadius = 8
        button.titleLabel?.font = .preferredFont(forTextStyle: .footnote)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.titleLabel?.numberOfLines = 0
        button.titleLabel?.textAlignment = .center
        button.contentEdgeInsets = UIEdgeInsets(top: 8, left: 4, bottom: 8, right: 4)
        let height = button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func open() {
        handles = []
        photos = []
        selected = []
        missingThumbnails = []
        thumbnails.removeAllObjects()
        nextHandle = 0
        selecting = false
        grid.reloadData()
        loading = true
        status.text = "SD kart açılıyor… Canlı çekim aktarımı bu ekran açıkken duraklatılır."
        session = CameraLink.shared.openCard { [weak self] result in
            guard let self = self, self.session != nil else { return }
            self.loading = false
            switch result {
            case .success(let handles):
                self.handles = handles
                self.loadMore()
            case .failure(let error):
                self.releaseCard()
                self.status.text = "SD kart açılamadı. \(error)"
                self.updateControls()
            }
        }
        if session == nil {
            loading = false
            status.text = "Önce kamerayı bağlayın. Kamera bağlı göründüğünde yeniden deneyin."
        }
        updateControls()
    }

    @objc private func cardClosed(_ note: Notification) {
        guard let id = note.object as? UUID, id == session else { return }
        let summary = downloading ? " \(saved) yeni JPEG kaydedildi." : ""
        releaseCard()
        status.text = "Kamera bağlantısı kesildi.\(summary)"
        updateControls()
    }

    private func releaseCard() {
        guard let id = session else { return }
        session = nil
        loading = false
        downloading = false
        readingThumbnail = false
        CameraLink.shared.closeCard(id)
        if UIApplication.shared.applicationState == .active && AppSettings.shared.cameraEnabled {
            CameraLink.shared.start()
        }
    }

    private func updateControls() {
        let ready = session != nil && !loading && !downloading
        selectedButton.isEnabled = ready && !selected.isEmpty
        allButton.isEnabled = ready && !handles.isEmpty
        more.isEnabled = !loading && !downloading && (session == nil || nextHandle < handles.count)
        more.setTitle(session == nil ? "Yeniden dene" : "Daha fazla yükle", for: .normal)
        more.isHidden = downloading || (session != nil && nextHandle >= handles.count)
        selectedButton.setTitle(selected.isEmpty ? "Seçilenleri indir" : "\(selected.count) JPEG indir", for: .normal)
        selectedButton.backgroundColor = selectedButton.isEnabled ? Theme.accent : Theme.panel
        selectedButton.setTitleColor(Theme.bg, for: .normal)
        selectedButton.setTitleColor(Theme.dim, for: .disabled)
        actions.isHidden = session == nil || (photos.isEmpty && !loading && nextHandle >= handles.count)
        progress.isHidden = !downloading
        grid.allowsSelection = session != nil && !downloading
        navigationItem.rightBarButtonItem?.isEnabled = session != nil && !photos.isEmpty && !downloading
        navigationItem.rightBarButtonItem?.title = selecting ? "Bitti" : "Seç"
        selectedButton.isHidden = !selecting
    }

    @objc private func loadMore() {
        guard let id = session else { open(); return }
        guard !loading && !downloading else { return }
        loading = true
        updateControls()
        readPage(id, end: min(nextHandle + 24, handles.count))
    }

    private func readPage(_ id: UUID, end: Int) {
        guard id == session else { return }
        guard nextHandle < end else {
            if photos.isEmpty && nextHandle < handles.count {
                readPage(id, end: min(nextHandle + 24, handles.count))
                return
            }
            loading = false
            if photos.isEmpty && nextHandle == handles.count {
                status.text = "Kartta JPEG bulunamadı."
            } else {
                status.text = "\(photos.count) JPEG listelendi · \(nextHandle)/\(handles.count) kart öğesi tarandı"
            }
            updateControls()
            loadVisibleThumbnail()
            return
        }
        let handle = handles[nextHandle]
        status.text = "SD kart taranıyor… \(nextHandle)/\(handles.count)"
        CameraLink.shared.cardPhoto(id, handle: handle) { [weak self] result in
            guard let self = self, self.session == id else { return }
            switch result {
            case .success(let photo):
                self.nextHandle += 1
                if let photo = photo {
                    let index = IndexPath(item: self.photos.count, section: 0)
                    self.photos.append(photo)
                    self.grid.insertItems(at: [index])
                    self.updateControls()
                }
                self.readPage(id, end: end)
            case .failure(let error):
                self.loading = false
                self.status.text = "Kart listesi okunamadı. \(error)"
                self.updateControls()
            }
        }
    }

    @objc private func toggleSelection() {
        selecting.toggle()
        if !selecting { selected.removeAll() }
        grid.reloadData()
        updateControls()
    }

    func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { return photos.count }

    func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = view.bounds.width
        let columns: CGFloat = width >= 650 ? 5 : (width >= 450 ? 4 : 3)
        let side = max(1, floor((width - (columns - 1) * 4) / columns))
        return CGSize(width: side, height: side)
    }

    func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout,
                        minimumInteritemSpacingForSectionAt section: Int) -> CGFloat { return 4 }

    func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout,
                        minimumLineSpacingForSectionAt section: Int) -> CGFloat { return 4 }

    func collectionView(_ view: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = view.dequeueReusableCell(withReuseIdentifier: "photo", for: indexPath) as! CameraCardCell
        let photo = photos[indexPath.item]
        let name = photo.info.filename.isEmpty ? "JPEG \(photo.handle)" : photo.info.filename
        cell.name.text = name
        cell.accessibilityLabel = name
        cell.accessibilityHint = selecting ? "Fotoğrafı seçer veya seçimden çıkarır" : "Büyük önizlemeyi açar"
        cell.setImage(thumbnails.object(forKey: NSNumber(value: photo.handle)))
        cell.showSelection(selecting: selecting, selected: selected.contains(photo.handle))
        return cell
    }

    func collectionView(_ view: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        view.deselectItem(at: indexPath, animated: false)
        let photo = photos[indexPath.item]
        guard selecting else { openPreview(photo); return }
        if !selected.insert(photo.handle).inserted { selected.remove(photo.handle) }
        (view.cellForItem(at: indexPath) as? CameraCardCell)?
            .showSelection(selecting: true, selected: selected.contains(photo.handle))
        updateControls()
    }

    func collectionView(_ view: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        DispatchQueue.main.async { [weak self] in self?.loadVisibleThumbnail() }
    }

    private func loadVisibleThumbnail() {
        guard let id = session, !readingThumbnail && !downloading && !previewOpen else { return }
        guard let index = grid.indexPathsForVisibleItems.sorted().first(where: {
            guard photos.indices.contains($0.item) else { return false }
            let handle = photos[$0.item].handle
            return !missingThumbnails.contains(handle) && thumbnails.object(forKey: NSNumber(value: handle)) == nil
        }) else { return }
        let photo = photos[index.item]
        readingThumbnail = true
        CameraLink.shared.cardPreview(id, photo: photo, maxPixelSize: 160) { [weak self] result in
            guard let self = self, self.session == id else { return }
            self.readingThumbnail = false
            if case .success(let image) = result {
                let preview = UIImage(cgImage: image)
                self.thumbnails.setObject(preview, forKey: NSNumber(value: photo.handle), cost: image.bytesPerRow * image.height)
                (self.grid.cellForItem(at: index) as? CameraCardCell)?.setImage(preview)
            } else {
                self.missingThumbnails.insert(photo.handle)
            }
            self.loadVisibleThumbnail()
        }
    }

    private func openPreview(_ photo: CameraLink.CardPhoto) {
        guard let id = session, !previewOpen else { return }
        previewOpen = true
        let cached = thumbnails.object(forKey: NSNumber(value: photo.handle))
        let controller = CameraCardPreviewViewController(title: photo.info.filename, placeholder: cached)
        controller.onClose = { [weak self] in
            self?.previewOpen = false
            self?.loadVisibleThumbnail()
        }
        let nav = UINavigationController(rootViewController: controller)
        nav.navigationBar.barStyle = .black
        nav.navigationBar.tintColor = Theme.accent
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
        CameraLink.shared.cardPreview(id, photo: photo, maxPixelSize: 1024) { [weak controller] result in
            switch result {
            case .success(let image): controller?.show(UIImage(cgImage: image), message: nil)
            case .failure(let error): controller?.show(cached, message: "Önizleme açılamadı. \(error)")
            }
        }
    }

    @objc private func downloadSelected() {
        beginDownload(photos.map { $0.handle }.filter { selected.contains($0) })
    }

    @objc private func confirmDownloadAll() {
        let alert = UIAlertController(title: "Karttaki tüm JPEG’ler indirilsin mi?",
                                      message: "FilmLab dosyaları sırayla telefona veya iPad’e kaydeder. Karttaki orijinaller korunur.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Vazgeç", style: .cancel))
        alert.addAction(UIAlertAction(title: "İndir", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.beginDownload(self.handles)
        })
        present(alert, animated: true)
    }

    private func beginDownload(_ handles: [UInt32]) {
        guard let id = session, !handles.isEmpty, !downloading else { return }
        batch = handles
        batchIndex = 0
        saved = 0
        alreadySaved = 0
        downloading = true
        updateControls()
        downloadNext(id)
    }

    private func downloadNext(_ id: UUID) {
        guard id == session else { return }
        guard batchIndex < batch.count else {
            downloading = false
            status.text = "\(saved) JPEG kaydedildi · \(alreadySaved) zaten kayıtlı"
            updateControls()
            loadVisibleThumbnail()
            return
        }
        progress.setProgress(Float(batchIndex) / Float(batch.count), animated: batchIndex > 0)
        status.text = "Kart aktarımı… \(batchIndex + 1)/\(batch.count) · \(saved) JPEG kaydedildi"
        CameraLink.shared.cardPhoto(id, handle: batch[batchIndex]) { [weak self] result in
            guard let self = self, self.session == id else { return }
            switch result {
            case .success(let photo?):
                CameraLink.shared.downloadCardPhoto(id, photo: photo) { [weak self] result in
                    guard let self = self, self.session == id else { return }
                    switch result {
                    case .success(let added):
                        if added { self.saved += 1 } else { self.alreadySaved += 1 }
                        self.batchIndex += 1
                        self.downloadNext(id)
                    case .failure(let error): self.downloadFailed(error)
                    }
                }
            case .success(nil):
                self.batchIndex += 1
                self.downloadNext(id)
            case .failure(let error): self.downloadFailed(error)
            }
        }
    }

    private func downloadFailed(_ error: Error) {
        downloading = false
        status.text = "\(saved) JPEG kaydedildi. Aktarım durdu. \(error)"
        updateControls()
    }
}


private final class CameraCardCell: UICollectionViewCell {
    let name = UILabel()
    private let preview = UIImageView()
    private let check = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = Theme.panel
        contentView.layer.cornerRadius = 6
        contentView.clipsToBounds = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        preview.contentMode = .scaleAspectFill
        preview.clipsToBounds = true
        contentView.addSubview(preview)
        preview.pin(to: contentView)

        name.font = .preferredFont(forTextStyle: .caption2)
        name.textColor = Theme.dim
        name.textAlignment = .center
        name.lineBreakMode = .byTruncatingMiddle
        name.adjustsFontForContentSizeCategory = true
        name.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(name)

        check.textAlignment = .center
        check.font = .systemFont(ofSize: 16, weight: .semibold)
        check.layer.cornerRadius = 12
        check.clipsToBounds = true
        check.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(check)
        NSLayoutConstraint.activate([
            name.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            name.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 4),
            name.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -4),
            check.widthAnchor.constraint(equalToConstant: 24),
            check.heightAnchor.constraint(equalToConstant: 24),
            check.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
            check.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -5),
        ])
    }

    required init?(coder: NSCoder) { fatalError("Storyboard is not supported") }

    func setImage(_ image: UIImage?) {
        preview.image = image
        name.isHidden = image != nil
    }

    func showSelection(selecting: Bool, selected: Bool) {
        check.isHidden = !selecting
        check.text = selected ? "✓" : "○"
        check.textColor = selected ? Theme.bg : Theme.text
        check.backgroundColor = selected ? Theme.accent : Theme.bg
        if selected { accessibilityTraits.insert(.selected) }
        else { accessibilityTraits.remove(.selected) }
    }
}

private final class CameraCardPreviewViewController: UIViewController, UIScrollViewDelegate {
    var onClose: (() -> Void)?
    private let scroll = UIScrollView()
    private let imageView = UIImageView()
    private let status = UILabel()

    init(title: String, placeholder: UIImage?) {
        super.init(nibName: nil, bundle: nil)
        self.title = title.isEmpty ? "Önizleme" : title
        show(placeholder, message: "Önizleme yükleniyor…")
    }

    required init?(coder: NSCoder) { fatalError("Storyboard is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Kapat", style: .done, target: self, action: #selector(close))
        imageView.contentMode = .scaleAspectFit
        imageView.accessibilityLabel = title
        imageView.isAccessibilityElement = true
        scroll.delegate = self
        scroll.maximumZoomScale = 3
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        scroll.addSubview(imageView)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])

        status.font = .preferredFont(forTextStyle: .footnote)
        status.adjustsFontForContentSizeCategory = true
        status.textColor = Theme.dim
        status.numberOfLines = 0
        status.textAlignment = .center
        let stack = UIStackView(arrangedSubviews: [scroll, status])
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8),
        ])
    }

    func show(_ image: UIImage?, message: String?) {
        imageView.image = image
        status.text = message
        status.isHidden = message == nil
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        return imageView.image == nil ? nil : imageView
    }

    @objc private func toggleZoom(_ gesture: UITapGestureRecognizer) {
        guard imageView.image != nil else { return }
        if scroll.zoomScale > 1 {
            scroll.setZoomScale(1, animated: true)
        } else {
            let point = gesture.location(in: imageView)
            let width = scroll.bounds.width / 2
            let height = scroll.bounds.height / 2
            scroll.zoom(to: CGRect(x: point.x - width / 2, y: point.y - height / 2,
                                   width: width, height: height), animated: true)
        }
    }

    @objc private func close() { dismiss(animated: true, completion: onClose) }
}
