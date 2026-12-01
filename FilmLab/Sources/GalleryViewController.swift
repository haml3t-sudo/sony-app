import UIKit
import ImageIO

final class GalleryViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var onPick: ((PhotoItem) -> Void)?
    private var items: [PhotoItem] = []
    private let seg = UISegmentedControl(items: ["Tümü", "Kamera", "Gelen", "Favori"])
    private var collection: UICollectionView!
    private let cache = NSCache<NSString, UIImage>()
    private let thumbQueue = DispatchQueue(label: "thumbs", qos: .userInitiated, attributes: .concurrent)
    private let empty = UILabel()

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.bg
        title = "Galeri"
        let nb = navigationController?.navigationBar
        nb?.barStyle = .black
        nb?.tintColor = Theme.accent
        nb?.titleTextAttributes = [.foregroundColor: Theme.text]
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Kapat", style: .done, target: self, action: #selector(close))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "İçe aktar", style: .plain, target: self, action: #selector(importPhotos))
        seg.selectedSegmentIndex = 0
        seg.tintColor = Theme.accent
        seg.addTarget(self, action: #selector(reload), for: .valueChanged)
        navigationItem.titleView = seg

        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 4; layout.minimumLineSpacing = 4
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = Theme.bg
        collection.register(ThumbCell.self, forCellWithReuseIdentifier: "c")
        collection.dataSource = self; collection.delegate = self
        collection.contentInset = UIEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
        view.addSubview(collection)
        collection.pin(to: view)

        empty.textColor = Theme.dim; empty.textAlignment = .center; empty.numberOfLines = 0
        view.addSubview(empty)
        empty.pin(to: view, insets: UIEdgeInsets(top: 0, left: 40, bottom: 0, right: 40))

        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .photosChanged, object: nil)
        reload()
    }

    @objc private func close() { dismiss(animated: true) }

    @objc private func importPhotos() {
        let anchor = navigationController?.navigationBar ?? view!
        PhotoImporter.present(from: self, sourceView: anchor, browseCamera: { [weak self] in
            self?.navigationController?.pushViewController(CameraCardViewController(), animated: true)
        }) { [weak self] n in
            guard let self = self else { return }
            self.toast(n > 0 ? "\(n) fotoğraf eklendi" : "Yeni fotoğraf eklenmedi")
            if n > 0 { self.seg.selectedSegmentIndex = 1; self.reload() }
        }
    }

    @objc private func reload() {
        let s = PhotoStore.shared
        switch seg.selectedSegmentIndex {
        case 1: items = s.list(.camera)
        case 2: items = s.list(.received)
        case 3: items = s.favorites()
        default: items = s.all()
        }
        empty.text = items.isEmpty ? "Bu bölümde fotoğraf yok." : nil
        collection.reloadData()
    }

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection section: Int) -> Int { return items.count }

    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let w = cv.bounds.width - 8
        let cols: CGFloat = w > 700 ? 5 : (w > 450 ? 4 : 3)
        let side = floor((w - (cols - 1) * 4) / cols)
        return CGSize(width: side, height: side)
    }

    func collectionView(_ cv: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: "c", for: indexPath) as! ThumbCell
        let it = items[indexPath.item]
        cell.tagId = it.id
        cell.badge.isHidden = it.box != .received
        cell.star.isHidden = !PhotoStore.shared.isFavorite(it)
        if let img = cache.object(forKey: it.id as NSString) { cell.imageView.image = img; return cell }
        cell.imageView.image = nil
        thumbQueue.async { [weak self] in
            guard let src = CGImageSourceCreateWithURL(it.url as CFURL, nil) else { return }
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
                                         kCGImageSourceCreateThumbnailWithTransform: true,
                                         kCGImageSourceThumbnailMaxPixelSize: 320]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return }
            let img = UIImage(cgImage: cg)
            DispatchQueue.main.async {
                self?.cache.setObject(img, forKey: it.id as NSString)
                if cell.tagId == it.id { cell.imageView.image = img }
            }
        }
        return cell
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let it = items[indexPath.item]
        dismiss(animated: true) { self.onPick?(it) }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in self.collection.collectionViewLayout.invalidateLayout() })
    }
}

final class ThumbCell: UICollectionViewCell {
    let imageView = UIImageView()
    let badge = UILabel()
    let star = UILabel()
    var tagId = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = Theme.panel
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        contentView.addSubview(imageView)
        imageView.pin(to: contentView)
        badge.text = " Gelen "; badge.font = UIFont.systemFont(ofSize: 10, weight: .bold)
        badge.backgroundColor = Theme.cyan; badge.textColor = .black
        star.text = "★"; star.textColor = Theme.accent; star.font = UIFont.systemFont(ofSize: 16)
        for v in [badge, star] { contentView.addSubview(v); v.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            badge.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 4),
            badge.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            star.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -4),
            star.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}
