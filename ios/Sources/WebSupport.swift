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
        // The app's own scripts are in a folder that media can't have.
        let own = url.pathComponents.dropLast().last == "_lueur"
        let file = (own ? Bundle.main.resourceURL ?? folder : folder).appending(path: url.lastPathComponent)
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

/// A text file that comes with the app.
func bundled(_ name: String, _ type: String) -> String {
    Bundle.main.url(forResource: name, withExtension: type).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
}

/// The script that draws LaTeX, told where to find MathJax.
let mathScript = bundled("math", "js") + "\nlueurMath.source = \"lueur://media/_lueur/tex-svg-full.js\";"

/// The script that covers parts of an image, on cards and in the editor.
let occlusionScript = bundled("occlusion", "js")

/// The script that draws Markdown, on cards and in the editor's preview.
let markdownScript = bundled("markdown", "js")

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
