import UIKit
import PhotosUI
import MobileCoreServices

/// Imports photos that did not arrive over the live link (shot while the app was closed,
/// sent to the phone with Sony Creators' App, imported with a card reader / USB adapter …).
/// Files are copied with their original bytes, so EXIF (camera, lens, ISO, date) is kept.
final class PhotoImporter: NSObject {
    private weak var host: UIViewController?
    private var completion: ((Int) -> Void)?
    private var keepAlive: PhotoImporter?

    static func present(from vc: UIViewController, sourceView: UIView, browseCamera: @escaping () -> Void,
                        completion: @escaping (Int) -> Void) {
        let a = UIAlertController(title: "İçe aktar", message: nil,
                                  preferredStyle: .actionSheet)
        a.addAction(UIAlertAction(title: "Kameradaki fotoğraflar", style: .default) { _ in browseCamera() })
        a.addAction(UIAlertAction(title: "Fotoğraflar'dan", style: .default) { _ in
            PhotoImporter(host: vc, completion: completion).pickFromPhotos()
        })
        a.addAction(UIAlertAction(title: "Dosyalar'dan", style: .default) { _ in
            PhotoImporter(host: vc, completion: completion).pickFromFiles()
        })
        a.addAction(UIAlertAction(title: "Vazgeç", style: .cancel))
        a.popoverPresentationController?.sourceView = sourceView
        a.popoverPresentationController?.sourceRect = sourceView.bounds
        vc.present(a, animated: true)
    }

    private init(host: UIViewController, completion: @escaping (Int) -> Void) {
        self.host = host
        self.completion = completion
        super.init()
        keepAlive = self   // released in finish()
    }

    private func finish(_ n: Int) {
        DispatchQueue.main.async {
            if n > 0 { NotificationCenter.default.post(name: .photosChanged, object: nil) }
            self.completion?(n)
            self.keepAlive = nil
        }
    }

    /// Copies one file into Documents/Kamera. Skips exact duplicates (same name and size).
    @discardableResult
    static func importFile(_ src: URL, suggestedName: String? = nil) -> Bool {
        let fm = FileManager.default
        var name = suggestedName ?? src.lastPathComponent
        if (name as NSString).pathExtension.isEmpty { name += "." + (src.pathExtension.isEmpty ? "jpg" : src.pathExtension) }
        let store = PhotoStore.shared
        let target = store.cameraDir.appendingPathComponent(PhotoStore.safeName(name))
        let srcSize = (try? fm.attributesOfItem(atPath: src.path)[.size] as? NSNumber)??.uint64Value
        if let a = try? fm.attributesOfItem(atPath: target.path), (a[.size] as? NSNumber)?.uint64Value == srcSize { return false }
        let dest = store.uniqueURL(in: .camera, name: name)
        do { try fm.copyItem(at: src, to: dest); return true } catch { return false }
    }

    // MARK: Photos

    private func pickFromPhotos() {
        guard let vc = host else { return }
        if #available(iOS 14.0, *) {
            var cfg = PHPickerConfiguration()
            cfg.filter = .images
            cfg.selectionLimit = 0
            let p = PHPickerViewController(configuration: cfg)
            p.delegate = self
            vc.present(p, animated: true)
        } else {
            let p = UIImagePickerController()
            p.sourceType = .photoLibrary
            p.mediaTypes = [kUTTypeImage as String]
            p.delegate = self
            vc.present(p, animated: true)
        }
    }

    // MARK: Files

    private func pickFromFiles() {
        guard let vc = host else { return }
        let p = UIDocumentPickerViewController(documentTypes: [kUTTypeImage as String], in: .import)
        p.allowsMultipleSelection = true
        p.delegate = self
        vc.present(p, animated: true)
    }
}

@available(iOS 14.0, *)
extension PhotoImporter: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        if results.isEmpty { finish(0); return }
        let group = DispatchGroup()
        var count = 0
        let lock = NSLock()
        for r in results {
            let p = r.itemProvider
            // prefer the camera's original JPEG, then HEIC, then anything image-like
            let type = [kUTTypeJPEG as String, "public.heic", kUTTypeImage as String].first { p.hasItemConformingToTypeIdentifier($0) }
            guard let t = type else { continue }
            group.enter()
            p.loadFileRepresentation(forTypeIdentifier: t) { url, _ in
                if let u = url, PhotoImporter.importFile(u, suggestedName: p.suggestedName.map { $0 + "." + u.pathExtension }) {
                    lock.lock(); count += 1; lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) { self.finish(count) }
    }
}

extension PhotoImporter: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        var ok = false
        if let u = info[.imageURL] as? URL {
            ok = PhotoImporter.importFile(u)
        } else if let img = info[.originalImage] as? UIImage, let d = img.jpegData(compressionQuality: 0.95) {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("IMG_\(Int(Date().timeIntervalSince1970)).jpg")
            ok = (try? d.write(to: tmp)) != nil && PhotoImporter.importFile(tmp)
        }
        finish(ok ? 1 : 0)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        finish(0)
    }
}

extension PhotoImporter: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        DispatchQueue.global(qos: .userInitiated).async {
            let n = urls.filter { PhotoImporter.importFile($0) }.count
            self.finish(n)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(0) }
}
