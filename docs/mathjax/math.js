// Draws LaTeX with MathJax, which is only loaded once something needs it. The
// apps and the website's demo share this. Math is written as in Anki: \( \) in a
// line of text and \[ \] on a line of its own.
var lueurMath = (function () {
  "use strict";
  var loading = null;

  function load(source) {
    return loading || (loading = new Promise(function (done, fail) {
      window.MathJax = {
        tex: {
          inlineMath: [["\\(", "\\)"]], displayMath: [["\\[", "\\]"]],
          processEscapes: false, processEnvironments: false, processRefs: false,
          packages: { "[-]": ["textmacros"] }, // as Anki does, so cards look alike in both
        },
        svg: { fontCache: "none" },
        options: { enableMenu: false },
        startup: { typeset: false },
      };
      var s = document.createElement("script");
      s.src = source;
      s.onload = function () { window.MathJax.startup.promise.then(done, fail); };
      s.onerror = function () { loading = null; fail(new Error("no MathJax")); };
      document.head.append(s);
    }));
  }

  return {
    source: "",
    load: function () { return load(this.source); },
    /// Whether some text or HTML has math in it.
    found: function (text) { return /\\\(|\\\[/.test(text); },
    /// Anki's older [$] tags, turned into the current ones.
    modern: function (html) {
      return html.replace(/\[\$\$\]([\s\S]*?)\[\/\$\$\]/g, "\\[$1\\]").replace(/\[\$\]([\s\S]*?)\[\/\$\]/g, "\\($1\\)");
    },
    /// Math typed the common way, between dollar signs. Prices are left alone.
    dollars: function (text) {
      return text.replace(/\$\$([^$]+)\$\$/g, "\\[$1\\]").replace(/\$(?!\s)([^$\n]*[^$\s])\$(?!\d)/g, function (all, math) {
        return /[\\^_={}]/.test(math) || /^[A-Za-z]$/.test(math) ? "\\(" + math + "\\)" : all;
      });
    },
    /// Draw the math inside an element. Resolves when it is in place.
    draw: function (element) {
      if (!this.found(element.textContent)) return Promise.resolve();
      return load(this.source).then(function () { return window.MathJax.typesetPromise([element]); });
    },
  };
})();
