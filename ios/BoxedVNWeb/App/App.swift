import UIKit
import WebKit
import UniformTypeIdentifiers

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = Player()
        window.makeKeyAndVisible()
        self.window = window
    }
}

final class Player: UIViewController, WKScriptMessageHandlerWithReply, WKNavigationDelegate, UIDocumentPickerDelegate {
    private let drive = FolderDrive()
    private let fsQueue = DispatchQueue(label: "bvn.drive", qos: .userInitiated)
    private var server: StaticServer?
    private var playerURL: URL?
    private var mountName = ""
    private var mounting = false
    private var closingSession = false
    private var web: WKWebView!
    private var lastSize = CGSize.zero
    private let status = UILabel()
    private let control = UIButton(type: .system)
    private let inkMetrics = ProcessInfo.processInfo.arguments.contains("--ink-metrics")

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .bottom }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .all }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        createWebView()

        var buttonConfig = UIButton.Configuration.filled()
        buttonConfig.title = "D:"
        buttonConfig.image = UIImage(systemName: "folder")
        buttonConfig.imagePadding = 4
        buttonConfig.cornerStyle = .capsule
        buttonConfig.baseBackgroundColor = .darkGray.withAlphaComponent(0.88)
        control.configuration = buttonConfig
        control.accessibilityLabel = "D: ドライブ設定"
        control.addTarget(self, action: #selector(options), for: .touchUpInside)
        layout(control)
        status.numberOfLines = 0
        status.textAlignment = .center
        status.textColor = .white
        status.font = .preferredFont(forTextStyle: .callout)
        status.backgroundColor = .black.withAlphaComponent(0.84)
        status.accessibilityIdentifier = "runtime-status"
        layout(status)
        NSLayoutConstraint.activate([
            control.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            control.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            status.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            status.bottomAnchor.constraint(equalTo: control.topAnchor, constant: -12),
            status.widthAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.widthAnchor, multiplier: 0.88)
        ])
        announce("SAIを準備しています…")
        start()
    }
    private func createWebView() {
        // The new private data store avoids reusing the previous Wine session
        // and its compiled Wasm in the same WebContent process.
        if let previous = web {
            previous.navigationDelegate = nil
            previous.configuration.userContentController.removeScriptMessageHandler(forName: "bvn")
            previous.stopLoading()
            previous.removeFromSuperview()
            web = nil
        }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addScriptMessageHandler(Bridge(self), contentWorld: .page, name: "bvn")
        if inkMetrics, let file = Bundle.main.resourceURL?.appendingPathComponent("Web/st-jit/measure-ink.js"),
           let js = try? String(contentsOf: file, encoding: .utf8) {
            configuration.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        web = WKWebView(frame: .zero, configuration: configuration)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = self
        #if DEBUG
        web.isInspectable = true
        #endif
        layout(web)
        NSLayoutConstraint.activate([web.leadingAnchor.constraint(equalTo: view.leadingAnchor), web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.topAnchor.constraint(equalTo: view.topAnchor), web.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
        view.sendSubviewToBack(web)
    }

    private func layout(_ child: UIView) { view.addSubview(child); child.translatesAutoresizingMaskIntoConstraints = false }

    private func start() {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("Web") else { return }
        let assets = ["st-jit/boxedwine.wasm", "data/pilot-wine11.zip", "data/sai-trial.zip", "data/viewport.zip"]
        let missing = assets.filter { !FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path) }
        guard missing.isEmpty else {
            announce("試験用ランタイムが未配置です。READMEの準備手順をご確認ください。\n" + missing.joined(separator: "\n"))
            return
        }
        fsQueue.async {
            #if targetEnvironment(simulator)
            if !ProcessInfo.processInfo.arguments.contains("--viewport-self-test") { self.drive.restore() }
            #else
            self.drive.restore()
            #endif
            #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--drive-self-test") {
                let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("DriveFixture-" + UUID().uuidString)
                try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                try? Data("old fixture".utf8).write(to: url.appendingPathComponent("作品.txt"))
                try? self.drive.select(url)
                try? Data(url.lastPathComponent.utf8).write(to: url.deletingLastPathComponent().appendingPathComponent("LatestDriveFixture"))
            }
            #endif
            let name = self.drive.name
            DispatchQueue.main.async {
                self.mountName = name ?? ""
                do {
                    let server = try StaticServer(root: root)
                    self.server = server
                    server.start { result in
                        switch result {
                        case .success(let base): self.playerURL = base.appendingPathComponent("st-jit/player.html"); self.loadPlayer()
                        case .failure(let e): self.announce("起動できません: " + e.localizedDescription)
                        }
                    }
                } catch { self.announce("起動できません: " + error.localizedDescription) }
            }
        }
    }

    private func loadPlayer() {
        guard let playerURL = playerURL, var c = URLComponents(url: playerURL, resolvingAgainstBaseURL: false) else { return }
        let viewport = view.bounds.size
        let width = max(640, Int(viewport.width.rounded(.down)))
        let height = max(480, Int(viewport.height.rounded(.down)))
        #if targetEnvironment(simulator)
        let test = ProcessInfo.processInfo.arguments.contains("--drive-self-test")
        #else
        let test = false
        #endif
        var params: [String:String] = [
            "root": "pilot-wine11.zip", "app": "sai-trial.zip", "p": test ? "c:/BVNDriveTest.exe" : "c:/BVNViewport.exe",
            "w": "c:/files", "overlay": "viewport.zip", "rootBase": "../data/", "appBase": "../data/",
            "sound": "false", "storage": mountName.isEmpty ? "memory" : "hostfolder", "rootfs": "memory",
            "resolution": "\(width)x\(height)", "env": "\"WINEDLLOVERRIDES:wintab32=n\"",
            "webpen": "1", "wine-override": "nomono", "webpen-virtual-hover": "1", "auto": "true",
            "network": "false", "overlayBase": "../data/"
        ]
        if ProcessInfo.processInfo.arguments.contains("--partial-screen-updates") {
            params["partial-screen-updates"] = "1"
        }
        c.queryItems = params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        if let url = c.url { announce("SAIを起動しています…"); web.load(URLRequest(url: url)) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        guard size.width > 0, size.height > 0, size != lastSize else { return }
        lastSize = size
        sendViewport()
    }
    private func sendViewport() {
        let w = Int(lastSize.width), h = Int(lastSize.height)
        guard w > 0, h > 0 else { return }
        web.evaluateJavaScript("window.BVNViewport?.(\(w),\(h))", completionHandler: nil)
    }
    private func announce(_ message: String?) {
        status.text = message
        status.isHidden = message == nil
    }

    @objc private func options() {
        guard !mounting else { return }
        let text = mountName.isEmpty ? "まだフォルダを割り当てていません。" : "割り当て先：\(mountName)"
        let alert = UIAlertController(title: "D: ドライブ", message: text + "\nフォルダを切り替えるとSAIを再起動します。作業中の絵は先に保存してください。", preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "ファイルからフォルダを選ぶ", style: .default) { _ in
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
            picker.delegate = self
            self.present(picker, animated: true)
        })
        if !mountName.isEmpty {
            alert.addAction(UIAlertAction(title: "割り当てを解除", style: .default) { _ in
                self.confirmDetach()
            })
            alert.addAction(UIAlertAction(title: "D: の書き込みを反映", style: .default) { _ in
                self.mounting = true
                self.flush { error in
                    self.mounting = false
                    self.announce(error ?? "選んだフォルダへの反映を確認しました。")
                }
            })
        }
        alert.addAction(UIAlertAction(title: "閉じる", style: .cancel))
        alert.popoverPresentationController?.sourceView = control
        alert.popoverPresentationController?.sourceRect = control.bounds
        present(alert, animated: true)
    }

    private func confirmDetach() {
        let alert = UIAlertController(title: "D: の割り当てを解除しますか？",
            message: "SAIを再起動します。未保存の作業は失われます。作業中の場合は、キャンセルして先に保存してください。",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "キャンセル", style: .cancel))
        alert.addAction(UIAlertAction(title: "解除して再起動", style: .destructive) { _ in self.changeFolder(nil) })
        present(alert, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let confirm = UIAlertController(title: "「\(url.lastPathComponent)」をD:に割り当てますか？",
            message: "SAIからフォルダ内の読み書き・削除ができます。試験には新しい空のフォルダをお使いください。割り当てるとSAIが再起動します。",
            preferredStyle: .alert)
        confirm.addAction(UIAlertAction(title: "キャンセル", style: .cancel))
        confirm.addAction(UIAlertAction(title: "割り当てて再起動", style: .default) { _ in self.changeFolder(url) })
        DispatchQueue.main.async { self.present(confirm, animated: true) }
    }
    private func flush(_ done: @escaping (String?) -> Void) {
        guard !mountName.isEmpty else { done(nil); return }
        let fallback = "D: の反映を確認できません。作品を閉じずに、もう一度お試しください。"
        web.isUserInteractionEnabled = false
        Task { @MainActor in
            let result = try? await web.callAsyncJavaScript("return await window.BVNFlush?.() ?? null",
                arguments: [:], in: nil, contentWorld: .page) as? [String: Any]
            web.isUserInteractionEnabled = true
            if result?["ok"] as? Bool == true { done(nil) }
            else if let reason = result?["error"] as? String {
                done("D: の反映を確認できません。作品を閉じないでください。\n" + String(reason.prefix(120)))
            } else { done(fallback) }
        }
    }
    private func changeFolder(_ url: URL?) {
        mounting = true
        flush { error in
            if let error = error { self.mounting = false; self.announce(error); return }
            self.closingSession = true
            self.fsQueue.async {
                do {
                    if let url = url { try self.drive.select(url) } else { self.drive.forget() }
                    let name = self.drive.name
                    DispatchQueue.main.async {
                        self.mounting = false
                        self.mountName = name ?? ""
                        self.createWebView()
                        self.loadPlayer()
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.closingSession = false
                        self.mounting = false
                        self.announce("フォルダを開けません: " + error.localizedDescription)
                    }
                }
            }
        }
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, isPlayer(url), action.targetFrame?.isMainFrame == true else {
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }

    private func isPlayer(_ url: URL) -> Bool {
        guard let expected = playerURL else { return false }
        return url.scheme == expected.scheme && url.host == expected.host && url.port == expected.port && url.path == expected.path
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === web else { return }
        announce("WebKitが停止しました。未保存の作業は復元できません。アプリを開き直してください。")
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === web else { return }
        announce("読み込めません: " + error.localizedDescription)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
        replyHandler: @escaping (Any?, String?) -> Void) {
        guard userContentController === web.configuration.userContentController,
              message.frameInfo.isMainFrame, let url = message.frameInfo.request.url, isPlayer(url),
              let request = message.body as? [String: Any], let op = request["op"] as? String else {
            replyHandler(nil, "Untrusted frame"); return
        }
        if op == "hello" {
            closingSession = false
            replyHandler(["mount": mountName, "width": Int(view.bounds.width), "height": Int(view.bounds.height)], nil)
            sendViewport()
        } else if op == "diagnostic" {
            if let line = request["value"] as? String, line.hasPrefix("BVNVIEW") {
                NSLog("%@", String(line.prefix(240)))
                #if targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("--viewport-self-test") { announce(line) }
                #endif
            }
            replyHandler(NSNull(), nil)
        } else if op == "inkMetrics", inkMetrics {
            if let value = request["value"] as? String, value.hasPrefix("BVNINK ") {
                let bounded = String(value.prefix(1400))
                if bounded.count <= 800 {
                    NSLog("%@", bounded)
                } else {
                    let split = bounded.index(bounded.startIndex, offsetBy: 750)
                    NSLog("%@", String(bounded[..<split]))
                    NSLog("BVNINK+ %@", String(bounded[split...]))
                }
                #if targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("--viewport-self-test") { announce(value) }
                #endif
            }
            replyHandler(NSNull(), nil)
        } else if op == "state" {
            let value = request["value"] as? String
            announce(value == "running" ? nil : value.map { String($0.prefix(240)) })
            if let value = value, value.hasPrefix("BVNDRIVE") || value.hasPrefix("BVNVIEW") { print(value) }
            replyHandler(NSNull(), nil)
        } else if closingSession {
            replyHandler(nil, "The previous D: session is closing")
        } else {
            fsQueue.async {
                do {
                    let result = try self.drive.handle(request)
                    DispatchQueue.main.async { replyHandler(result, nil) }
                } catch {
                    DispatchQueue.main.async { replyHandler(nil, error.localizedDescription) }
                }
            }
        }
    }
}

private final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
    weak var player: Player?
    init(_ player: Player) { self.player = player }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
      replyHandler: @escaping (Any?, String?) -> Void) {
        guard let player = player else { replyHandler(nil, "Player closed"); return }
        player.userContentController(controller, didReceive: message, replyHandler: replyHandler)
    }
}
