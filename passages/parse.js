// Reads a question field. Shared by the card and by lueur's passage editor.
var mcatParseQuestion = (function () {
  "use strict";

  // Split a question field into its stem, choices, answer letter and explanation.
  function parseQuestion(html) {
    var lines = html
      .replace(/<br\s*\/?>/gi, "\n")
      .replace(/<\/?(div|p)(\s[^>]*)?>/gi, "\n")
      .split("\n")
      .map(function (l) { return l.trim(); })
      .filter(function (l) { return l && l !== "&nbsp;"; });
    var q = { stem: [], choices: [], answer: null, explanation: [] };
    var part = "stem";
    lines.forEach(function (line) {
      var text = plain(line);
      var m;
      if (part !== "explanation") {
        if ((m = /^\s*answer\s*:\s*\(?([A-E])\b/i.exec(text)) && q.choices.length) {
          q.answer = m[1].toUpperCase();
          return;
        }
        if ((m = /^\s*explanation\s*:\s*/i.exec(text))) {
          part = "explanation";
          line = dropPrefix(line, m[0].length);
          if (plain(line).trim() || /<img/i.test(line)) q.explanation.push(line);
          return;
        }
        m = /^\s*(\*?)\s*\(?([A-E])[).]\s*/.exec(text);
        // Choices must run A, B, C... so a sentence such as "A. Smith" later on is not one.
        if (m && m[2] === "ABCDE"[q.choices.length]) {
          part = "choices";
          if (m[1]) q.answer = m[2];
          q.choices.push({ letter: m[2], html: dropPrefix(line, m[0].length) });
          return;
        }
      }
      if (part === "choices") q.choices[q.choices.length - 1].html += "<br>" + line;
      else q[part].push(line);
    });
    return q;
  }

  function plain(html) {
    var d = document.createElement("div");
    d.innerHTML = html;
    return d.textContent;
  }

  // Remove the first n characters of text while keeping the formatting tags.
  function dropPrefix(html, n) {
    var d = document.createElement("div");
    d.innerHTML = html;
    var walk = document.createTreeWalker(d, NodeFilter.SHOW_TEXT);
    while (n > 0 && walk.nextNode()) {
      var t = walk.currentNode;
      var cut = Math.min(n, t.data.length);
      t.data = t.data.slice(cut);
      n -= cut;
    }
    return d.innerHTML;
  }

  return parseQuestion;
})();
