import UIKit
import ImageIO

final class CameraCardViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView()
    private let status = UILabel()
    private let progress = UIProgressView(progressViewStyle: .default)
    private let actions = UIStackView()
    private let more = UIButton(type: .system)
    private let selectedButton = UIButton(type: .system)
    private let allButton = UIButton(type: .system)
    private let thumbnails = NSCache<NSNumber, UIImage>()
    private let decodeQueue = DispatchQueue(label: "camera.card.thumbnails", qos: .utility)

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

        table.backgroundColor = Theme.bg
        table.separatorColor = Theme.chip
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 62
        table.tableFooterView = UIView()
        table.register(CameraCardCell.self, forCellReuseIdentifier: "photo")
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = true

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
        let stack = UIStackView(arrangedSubviews: [status, progress, table, more, actions])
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
        table.reloadData()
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
        table.allowsSelection = ready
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
                    let index = IndexPath(row: self.photos.count, section: 0)
                    self.photos.append(photo)
                    self.table.insertRows(at: [index], with: .none)
                }
                self.readPage(id, end: end)
            case .failure(let error):
                self.loading = false
                self.status.text = "Liste tamamlanamadı. \(error)"
                self.updateControls()
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { return photos.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "photo", for: indexPath) as! CameraCardCell
        let photo = photos[indexPath.row]
        cell.name.text = photo.info.filename.isEmpty ? "JPEG \(photo.handle)" : photo.info.filename
        cell.detail.text = ByteCountFormatter.string(fromByteCount: Int64(photo.info.size), countStyle: .file)
        cell.accessibilityLabel = cell.name.text
        cell.accessibilityValue = cell.detail.text
        cell.preview.image = thumbnails.object(forKey: NSNumber(value: photo.handle))
        cell.showSelection(selected.contains(photo.handle))
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        selected.insert(photos[indexPath.row].handle)
        (tableView.cellForRow(at: indexPath) as? CameraCardCell)?.showSelection(true)
        updateControls()
    }

    func tableView(_ tableView: UITableView, didDeselectRowAt indexPath: IndexPath) {
        selected.remove(photos[indexPath.row].handle)
        (tableView.cellForRow(at: indexPath) as? CameraCardCell)?.showSelection(false)
        updateControls()
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        DispatchQueue.main.async { [weak self] in self?.loadVisibleThumbnail() }
    }

    private func loadVisibleThumbnail() {
        guard let id = session, !readingThumbnail && !loading && !downloading else { return }
        let visible = table.indexPathsForVisibleRows ?? []
        guard let index = visible.first(where: {
            guard photos.indices.contains($0.row) else { return false }
            let handle = photos[$0.row].handle
            return !missingThumbnails.contains(handle) && thumbnails.object(forKey: NSNumber(value: handle)) == nil
        }) else { return }
        let handle = photos[index.row].handle
        readingThumbnail = true
        CameraLink.shared.cardThumbnail(id, handle: handle) { [weak self] result in
            guard let self = self, self.session == id else { return }
            guard case .success(let data?) = result else {
                self.finishThumbnail(nil, id: id, handle: handle)
                return
            }
            self.decodeQueue.async {
                let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                 kCGImageSourceCreateThumbnailWithTransform: true,
                                                 kCGImageSourceThumbnailMaxPixelSize: 112]
                let image = CGImageSourceCreateWithData(data as CFData, nil)
                    .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }
                    .map { UIImage(cgImage: $0) }
                DispatchQueue.main.async { [weak self] in self?.finishThumbnail(image, id: id, handle: handle) }
            }
        }
    }

    private func finishThumbnail(_ image: UIImage?, id: UUID, handle: UInt32) {
        guard session == id else { return }
        readingThumbnail = false
        if let image = image {
            thumbnails.setObject(image, forKey: NSNumber(value: handle), cost: 112 * 112 * 4)
            if let row = photos.firstIndex(where: { $0.handle == handle }) {
                let cell = table.cellForRow(at: IndexPath(row: row, section: 0)) as? CameraCardCell
                cell?.preview.image = image
            }
        } else {
            missingThumbnails.insert(handle)
        }
        loadVisibleThumbnail()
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


private final class CameraCardCell: UITableViewCell {
    let preview = UIImageView()
    let name = UILabel()
    let detail = UILabel()
    private let check = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.panel
        selectionStyle = .none
        isAccessibilityElement = true

        preview.backgroundColor = Theme.chip
        preview.contentMode = .scaleAspectFill
        preview.clipsToBounds = true
        preview.layer.cornerRadius = 6
        name.font = .preferredFont(forTextStyle: .subheadline)
        name.textColor = Theme.text
        name.numberOfLines = 2
        detail.font = .preferredFont(forTextStyle: .caption1)
        detail.textColor = Theme.dim
        name.adjustsFontForContentSizeCategory = true
        detail.adjustsFontForContentSizeCategory = true
        check.textAlignment = .center
        check.font = .systemFont(ofSize: 19, weight: .semibold)
        let metadata = UIStackView(arrangedSubviews: [name, detail])
        metadata.axis = .vertical
        metadata.spacing = 3

        let row = UIStackView(arrangedSubviews: [preview, metadata, check])
        row.alignment = .center
        row.spacing = 12
        contentView.addSubview(row)
        row.pin(to: contentView, insets: UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 10))
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalToConstant: 48),
            preview.heightAnchor.constraint(equalToConstant: 44),
            check.widthAnchor.constraint(equalToConstant: 26),
        ])
    }

    required init?(coder: NSCoder) { fatalError("Storyboard is not supported") }

    func showSelection(_ selected: Bool) {
        check.text = selected ? "✓" : "○"
        check.textColor = selected ? Theme.accent : Theme.dim
        backgroundColor = selected ? Theme.chip : Theme.panel
        if selected { accessibilityTraits.insert(.selected) }
        else { accessibilityTraits.remove(.selected) }
    }
}
