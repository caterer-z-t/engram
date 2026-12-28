import SwiftUI
import UniformTypeIdentifiers
import WebKit

#if os(macOS)
typealias PlatformViewRepresentable = NSViewRepresentable
#else
typealias PlatformViewRepresentable = UIViewRepresentable
#endif

/// Serves a collection's images and sounds to a web view as lueur://media/<name>.
final class MediaHandler: NSObject, WKURLSchemeHandler {
    static let page = URL(string: "lueur://media/")!
    private let folder: URL

    init(folder: URL) { self.folder = folder }

    func webView(_: WKWebView, start task: WKURLSchemeTask) {
        // Media is a flat folder, so only the file name is used.
        guard let url = task.request.url else { return }
        let file = folder.appending(path: url.lastPathComponent)
        guard url.lastPathComponent != "/", let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType
        task.didReceive(URLResponse(
            url: url, mimeType: type ?? "application/octet-stream",
            expectedContentLength: data.count, textEncodingName: nil))
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_: WKWebView, stop _: WKURLSchemeTask) {}
}

/// Shows a web view that something else owns.
struct WebHost: PlatformViewRepresentable {
    let web: WKWebView
    #if os(macOS)
    func makeNSView(context: Context) -> WKWebView { web }
    func updateNSView(_: WKWebView, context: Context) {}
    #else
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_: WKWebView, context: Context) {}
    #endif
}

@MainActor
func openInBrowser(_ url: URL) {
    #if os(macOS)
    NSWorkspace.shared.open(url)
    #else
    UIApplication.shared.open(url)
    #endif
}

extension View {
    func inlineTitle() -> some View {
        #if os(macOS)
        self
        #else
        navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// Sheets on the Mac shrink to fit their contents unless told otherwise.
    func sheetSize(_ width: CGFloat, _ height: CGFloat) -> some View {
        #if os(macOS)
        frame(minWidth: width, idealWidth: width, minHeight: height, idealHeight: height)
        #else
        self
        #endif
    }
}
