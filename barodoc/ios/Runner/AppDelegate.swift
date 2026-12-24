import Flutter
import UIKit
import PDFKit
import QuickLook

@main
@objc class AppDelegate: FlutterAppDelegate, UIDocumentPickerDelegate, QLPreviewControllerDataSource {
    private var channel: FlutterMethodChannel!
    private var pickerResult: FlutterResult?
    private var pending: [URL] = []
    private var ready = false
    private let queue = DispatchQueue(label: "kr.yesol.barodoc.files", qos: .userInitiated)
    private let allowed = ["pdf", "docx", "doc", "xlsx", "xls", "ppt", "pptx", "hwp", "hwpx"]
    private var preview: URL?
    private var library: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("library", isDirectory: true)
    }
    private var host: UIViewController { window!.rootViewController! }

    override func application(_ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        GeneratedPluginRegistrant.register(with: self)
        let vc = host as! FlutterViewController
        channel = FlutterMethodChannel(name: "kr.yesol.barodoc/files", binaryMessenger: vc.binaryMessenger)
        channel.setMethodCallHandler { [weak self] call, result in
            self?.handle(call, result)
        }
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    override func application(_ app: UIApplication, open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        guard url.isFileURL, allowed.contains(url.pathExtension.lowercased()) else {
            return super.application(app, open: url, options: options)
        }
        if ready { receive(url, nil) } else { pending.append(url) }
        return true
    }

    private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        if call.method == "start" {
            do {
                var directory = library
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try directory.setResourceValues(values)
                result(["directory": directory.path, "opening": !pending.isEmpty])
                ready = true
                for url in pending { receive(url, nil) }
                pending.removeAll()
            } catch { result(failure("저장 공간을 확인해 주세요.")) }
            return
        }
        if call.method == "pick" {
            guard pickerResult == nil else { result(nil); return }
            pickerResult = result
            let picker = UIDocumentPickerViewController(documentTypes: ["public.data"], in: .open)
            picker.delegate = self
            picker.allowsMultipleSelection = false
            host.present(picker, animated: true)
            return
        }
        guard let a = call.arguments as? [String: Any], let path = a["path"] as? String,
            URL(fileURLWithPath: path).resolvingSymlinksInPath().path.hasPrefix(
                library.resolvingSymlinksInPath().path + "/")
        else { result(failure("문서를 찾을 수 없어요.")); return }
        let url = URL(fileURLWithPath: path)
        switch call.method {
        case "share":
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = host.view
            sheet.popoverPresentationController?.sourceRect = CGRect(x:host.view.bounds.midX, y:host.view.bounds.midY, width:1, height:1)
            host.present(sheet, animated: true)
            result(nil)
        case "preview":
            guard QLPreviewController.canPreview(url as NSURL) else {
                result(failure("이 문서의 원본 보기는 지원되지 않아요.")); return
            }
            preview = url
            let controller = QLPreviewController()
            controller.dataSource = self
            host.present(controller, animated: true)
            result(nil)
        case "pdf":
            queue.async {
                let data = self.render(url, a)
                DispatchQueue.main.async { result(data) }
            }
        default: result(FlutterMethodNotImplemented)
        }
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { preview == nil ? 0 : 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        preview! as NSURL
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        pickerResult?(nil)
        pickerResult = nil
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let callback = pickerResult
        pickerResult = nil
        if let url = urls.first { receive(url, callback) } else { callback?(nil) }
    }

    private func failure(_ message: String) -> FlutterError {
        FlutterError(code: "read", message: message, details: nil)
    }
    private func receive(_ url: URL, _ callback: FlutterResult?) {
        let scoped = url.startAccessingSecurityScopedResource()
        queue.async {
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".tmp")
            var message = "파일을 읽을 수 없어요. 다운로드 상태를 확인해 주세요."
            var ok = false
            var problem: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &problem) { item in
                guard self.allowed.contains(url.pathExtension.lowercased()) else {
                    message = "PDF, 한글, Word, Excel, PowerPoint 문서를 선택해 주세요."
                    return
                }
                do {
                    let values = try item.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
                    guard values.isRegularFile == true, values.isSymbolicLink != true,
                          let size = values.fileSize, size > 0 else { return }
                    guard size <= 100 * 1024 * 1024 else {
                        message = "100MB 이하의 문서를 선택해 주세요."
                        return
                    }
                    try FileManager.default.copyItem(at: item, to: temp)
                    ok = true
                } catch { try? FileManager.default.removeItem(at: temp) }
            }
            let errorMessage = message
            let success = ok
            let value = ["path": temp.path, "name": url.lastPathComponent]
            DispatchQueue.main.async {
                if let callback = callback {
                    if success { callback(value) } else { callback(self.failure(errorMessage)) }
                } else if success { self.channel.invokeMethod("incoming", arguments: value) }
                else { self.channel.invokeMethod("failed", arguments: errorMessage) }
            }
        }
    }

    private func render(_ url: URL, _ args: [String:Any]) -> Any {
        let error = failure("PDF 잠금 또는 파일 상태를 확인해 주세요.")
        guard let doc = PDFDocument(url: url), !doc.isLocked else { return error }
        guard let index = args["page"] as? Int else { return doc.pageCount }
        guard let page = doc.page(at: index) else { return error }
        let box = page.bounds(for: .cropBox)
        let turned = page.rotation % 180 != 0
        let w = turned ? box.height : box.width
        let h = turned ? box.width : box.height
        guard w > 0 && h > 0 else { return error }
        let width = CGFloat(args["width"] as? Int ?? 1400)
        let scale = min(width / w, 4096 / h, sqrt(5500000 / (w*h)))
        let image = page.thumbnail(of: CGSize(width: max(1,w*scale), height: max(1,h*scale)), for: .cropBox)
        guard let data = image.jpegData(compressionQuality: 0.94) else { return error }
        return FlutterStandardTypedData(bytes: data)
    }
}
