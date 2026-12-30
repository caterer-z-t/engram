import SwiftUI
import WebKit

/// Shows a card in a web view, the way the desktop app does: one page whose
/// contents are swapped, so a card's scripts can carry state from the question
/// to the answer.
struct CardView: PlatformViewRepresentable {
    let card: Card
    let showingAnswer: Bool
    let media: URL
    let play: (_ side: String, _ index: Int) -> Void
    @ObservedObject private var theme = Theme.shared
    @Environment(\.colorScheme) private var scheme

    func makeCoordinator() -> Coordinator { Coordinator() }

    #if os(macOS)
    func makeNSView(context: Context) -> WKWebView { make(context) }
    func updateNSView(_ web: WKWebView, context: Context) { update(web, context) }
    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) { dismantle(web) }
    #else
    func makeUIView(context: Context) -> WKWebView { make(context) }
    func updateUIView(_ web: WKWebView, context: Context) { update(web, context) }
    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) { dismantle(web) }
    #endif

    private func make(_ context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(MediaHandler(folder: media), forURLScheme: "lueur")
        config.userContentController.add(context.coordinator, name: "play")
        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        #endif
        let web = WKWebView(frame: .zero, configuration: config)
        #if os(iOS)
        web.isOpaque = false
        web.backgroundColor = .systemBackground
        #endif
        web.navigationDelegate = context.coordinator
        web.loadHTMLString(Self.page, baseURL: MediaHandler.page)
        return web
    }

    private func update(_ web: WKWebView, _ context: Context) {
        context.coordinator.play = play
        web.pageZoom = theme.cardSize
        #if os(iOS)
        web.backgroundColor = theme.canvas(scheme).map(UIColor.init) ?? .systemBackground
        #endif
        let html = showingAnswer ? card.answer : card.question
        context.coordinator.show(
            .init(html: html, css: card.css, ordinal: card.ordinal + 1, dark: scheme == .dark, look: theme.look(scheme),
                  key: "\(card.id)-\(showingAnswer)-\(card.states.hashValue)"),
            in: web)
    }

    private static func dismantle(_ web: WKWebView) {
        web.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    private static let page = """
    <!DOCTYPE html><html><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <style>
      html { -webkit-text-size-adjust: 100%; }
      body { margin: 16px; overflow-wrap: break-word; --canvas: #fff; }
      body.nightMode { --canvas: #000; }
      img { max-width: 100%; height: auto; }
      img:not([width], [height], [style]) { max-height: 75vh; }
      mjx-container { overflow-x: auto; overflow-y: hidden; max-width: 100%; }
      mjx-container svg { max-width: none; }
      #qa.drawing { visibility: hidden; }
      .lueur-play { font: inherit; padding: 4px 14px; }
    </style><style id="css"></style>
    <style>
      body.card { background: var(--canvas); }
      body.card.nightMode { color: #eee; }
      /* Enough classes to win over the note type's own color. */
      body.accented .mcat.mcat { --accent: var(--chosen); }
    </style></head><body><div id="qa"></div><script>\(mathScript)</script><script>\(occlusionScript)</script><script>\(markdownScript)</script><script>
      function lueurShow(c) {
        document.getElementById("css").textContent = c.css;
        document.documentElement.classList.toggle("night-mode", c.dark);
        document.body.className = "card card" + c.ordinal + (c.dark ? " nightMode night_mode" : "");
        document.body.classList.toggle("accented", !!c.look.accent);
        document.body.style.setProperty("--chosen", c.look.accent);
        document.body.style.setProperty("--canvas", c.look.canvas);
        if (!c.changed) return;
        var qa = document.getElementById("qa");
        if (window.MathJax && MathJax.typesetClear) MathJax.typesetClear([qa]);
        qa.innerHTML = lueurMath.modern(c.html)
          .replace(/\\[\\[type:[^\\]]+\\]\\]/g, "")
          .replace(/\\[anki:play:([qa]):(\\d+)\\]/g,
            '<button class="lueur-play" onclick="webkit.messageHandlers.play.postMessage([\\'$1\\', $2])">Play</button>');
        // Scripts added through innerHTML don't run, so recreate them.
        qa.querySelectorAll("script").forEach(function (old) {
          var s = document.createElement("script");
          for (var a of old.attributes) s.setAttribute(a.name, a.value);
          s.textContent = old.textContent;
          old.replaceWith(s);
        });
        // After the card's own script, which reads the choices from the text.
        lueurMarkdown.format(qa);
        function settle() {
          qa.classList.remove("drawing");
          window.scrollTo(0, 0);
          var answer = document.getElementById("answer");
          if (answer) answer.scrollIntoView();
        }
        settle();
        if (!lueurMath.found(qa.textContent)) return;
        // Don't show the LaTeX itself first, but never hide a card for long.
        var turn = window.lueurTurn = (window.lueurTurn || 0) + 1;
        function done() { if (turn === window.lueurTurn && qa.classList.contains("drawing")) settle(); }
        qa.classList.add("drawing");
        setTimeout(done, 1500);
        lueurMath.draw(qa).then(done, done);
      }
    </script></body></html>
    """

    struct Content: Equatable {
        let html: String
        let css: String
        let ordinal: Int
        let dark: Bool
        let look: Theme.Look
        let key: String
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var play: (String, Int) -> Void = { _, _ in }
        private var wanted: Content?
        private var shown: Content?
        private var ready = false

        func show(_ content: Content, in web: WKWebView) {
            wanted = content
            guard ready, content != shown else { return }
            // Switching between light and dark must not reset a card in progress.
            let changed = content.key != shown?.key
            shown = content
            web.callAsyncJavaScript(
                "lueurShow(c)",
                arguments: ["c": ["html": content.html, "css": content.css, "ordinal": content.ordinal,
                                  "dark": content.dark, "look": content.look.script, "changed": changed]],
                in: nil, in: .page)
        }

        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            if let wanted { show(wanted, in: web) }
        }

        // The system can stop a web view's process to free memory.
        func webViewWebContentProcessDidTerminate(_ web: WKWebView) {
            ready = false
            shown = nil
            web.loadHTMLString(CardView.page, baseURL: MediaHandler.page)
        }

        func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType == .linkActivated, let url = action.request.url else { return .allow }
            if url.scheme == "https" || url.scheme == "http" { openInBrowser(url) }
            return .cancel
        }

        func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let parts = message.body as? [Any], parts.count == 2,
                  let side = parts[0] as? String, let index = parts[1] as? Int else { return }
            play(side, index)
        }
    }
}
