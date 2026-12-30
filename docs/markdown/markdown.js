// Draws Markdown in a card's text: tables, lists, headings, quotes, code, bold,
// italic and links. Cards keep what was typed, and this only changes how it is
// shown, so it stays easy to edit. Text without Markdown is left untouched, and
// where Markdown is ambiguous the text wins: "2 * 3", "____" and one lone "- 5"
// stay as they are.
var lueurMarkdown = (function () {
  "use strict";
  var INLINE = /^(B|I|U|S|EM|STRONG|SPAN|FONT|SUB|SUP|A|IMG|CODE|MARK|SMALL|BIG|DEL|INS|BUTTON|INPUT|KBD|TT|VAR)$/;
  var WHOLE = /^(A|IMG|CODE|BUTTON|INPUT|KBD|TT)$/; // nothing inside these is Markdown
  var HOLDS = /^(DIV|P|SECTION|ARTICLE|HEADER|FOOTER|MAIN|CENTER)$/;
  var kept; // finished pieces of HTML, which the text refers to by number

  function keep(html) { return "\uE000" + (kept.push(html) - 1) + "\uE001"; }
  function restore(s) {
    while (/\uE000/.test(s)) s = s.replace(/\uE000(\d+)\uE001/g, function (_, n) { return kept[n]; });
    return s;
  }
  function escape(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;"); }
  function all(list, test) { return Array.prototype.every.call(list, test); }

  // A <div> or <p> that only separates lines, as the editor makes them.
  function isLine(n) {
    return /^(DIV|P)$/.test(n.nodeName) && !n.id && !n.className && all(n.childNodes, function (c) { return isInline(c) || isLine(c); });
  }
  function isInline(n) {
    return n.nodeType === 3 || n.nodeName === "BR" || (INLINE.test(n.nodeName) && !n.querySelector("div, p, ul, ol, table, pre, h1, h2, h3, hr"));
  }

  // The lines of text in some nodes, with their tags put aside.
  function read(nodes) {
    var lines = [], line = "";
    function end() { if (line.trim()) lines.push(line); line = ""; }
    (function walk(nodes) {
      Array.prototype.forEach.call(nodes, function (n) {
        if (n.nodeType === 3) line += escape(n.data.replace(/[\n\r]/g, " "));
        else if (n.nodeName === "BR") { lines.push(line); line = ""; }
        else if (isLine(n)) { end(); walk(n.childNodes); end(); }
        else if (n.nodeType === 1) {
          if (WHOLE.test(n.nodeName) || n.querySelector("br")) return void (line += keep(n.outerHTML));
          var close = "</" + n.nodeName.toLowerCase() + ">";
          line += keep(n.cloneNode(false).outerHTML.slice(0, -close.length));
          walk(n.childNodes);
          line += keep(close);
        }
      });
    })(nodes);
    end();
    return lines;
  }

  function inline(s) {
    return s
      .replace(/(?<![!\\])\[([^\[\]\n]+)\]\((https?:\/\/[^\s()]+(?:\([^\s()]*\)[^\s()]*)?)\)/g, function (_, text, url) {
        return keep('<a href="' + url + '">') + text + keep("</a>");
      })
      .replace(/(?<![\p{L}\p{N}*])\*\*\*(?=[^\s*])(.+?)(?<=[^\s*])\*\*\*(?!\*)/gu, "<b><i>$1</i></b>")
      .replace(/(?<![\p{L}\p{N}*])\*\*(?=[^\s*])(.+?)(?<=\S)\*\*(?!\*)/gu, "<b>$1</b>")
      .replace(/(?<![\p{L}\p{N}_])__(?=[^\s_])(.+?)(?<=[^\s_])__(?![\p{L}\p{N}_])/gu, "<b>$1</b>")
      .replace(/(?<![\p{L}\p{N}*])\*(?=[^\s*])([^*]*[^\s*]|[^\s*])\*(?![\p{L}\p{N}*])/gu, "<i>$1</i>")
      .replace(/(?<![\p{L}\p{N}_])_(?=[^\s_])([^_]*[^\s_]|[^\s_])_(?![\p{L}\p{N}_])/gu, "<i>$1</i>")
      .replace(/(?<!~)~~(?=[^\s~])(.+?)(?<=[^\s~])~~(?!~)/g, "<s>$1</s>");
  }

  // Autocorrect turns "--" into a long dash, so those count too.
  var RULE = /^\s*\|?\s*:?[-–—]+:?\s*(\|\s*:?[-–—]+:?\s*)*\|?\s*$/;
  var ITEM = /^(\s*)([-*•]|(\d{1,3})[.)])\s+(?=\S)/;

  function cells(line) {
    return line.trim().replace(/^\|/, "").replace(/\|$/, "").split("|").map(function (c) { return c.trim(); });
  }
  function isTable(lines, i) {
    var head = lines[i], rule = lines[i + 1];
    return rule !== undefined && /\|/.test(head) && /\|/.test(rule) && RULE.test(rule) && !RULE.test(head) &&
      Math.abs(cells(head).length - cells(rule).length) < 2;
  }
  function table(lines, i, out) {
    var head = cells(lines[i]);
    var sides = cells(lines[i + 1]).map(function (c) { return /^:.*:$/.test(c) ? "center" : /:$/.test(c) ? "right" : ""; });
    function row(tag, line) {
      return "<tr>" + head.map(function (_, n) {
        return "<" + tag + (sides[n] ? ' style="text-align:' + sides[n] + '"' : "") + ">" + inline(line[n] || "") + "</" + tag + ">";
      }).join("") + "</tr>";
    }
    var html = "<thead>" + row("th", head) + "</thead><tbody>";
    // A line of only dashes closes the table, or separates rows, and says nothing.
    for (i += 2; i < lines.length && /\|/.test(lines[i]); i++) if (!RULE.test(lines[i])) html += row("td", cells(lines[i]));
    out.push({ block: '<div class="md-block"><table class="md">' + html + "</tbody></table></div>" });
    return i;
  }

  function indent(line) { return /^\s*/.exec(line)[0].length; }
  function list(lines, i, out) {
    var first = ITEM.exec(lines[i]), base = first[1].length, numbered = !!first[3], items = [];
    function same(line) {
      var m = line !== undefined && ITEM.exec(line);
      return m && Math.abs(m[1].length - base) < 2 && !!m[3] === numbered && (numbered || m[2] === first[2]) ? m : null;
    }
    for (var at = i, m; at < lines.length; at++) {
      if ((m = same(lines[at]))) items.push([lines[at].slice(m[0].length)]);
      else if (lines[at].trim() && indent(lines[at]) >= base + 2) items[items.length - 1].push(lines[at]);
      else if (!lines[at].trim() && same(lines[at + 1])) continue;
      else break;
    }
    if (items.length < 2) return i;
    out.push({ block: '<div class="md-block"><' + (numbered ? 'ol class="md" start="' + first[3] + '"' : 'ul class="md"') + ">" +
      items.map(function (item) { return "<li>" + blocks(item) + "</li>"; }).join("") + (numbered ? "</ol>" : "</ul>") + "</div>" });
    return at;
  }

  // Lines of text, turned into HTML.
  function blocks(lines) {
    var out = [], i = 0, m, next;
    while (i < lines.length) {
      var line = lines[i];
      if ((m = /^\s{0,3}(#{1,6})\s+(\S.*?)[\s#]*$/.exec(line))) {
        out.push({ block: '<div class="md-h md-h' + m[1].length + '" role="heading" aria-level="' + m[1].length + '">' + inline(m[2]) + "</div>" });
        i++;
      } else if (isTable(lines, i)) i = table(lines, i, out);
      else if (/^\s*([-*])(\s*\1){2,}\s*$/.test(line)) { out.push({ block: '<hr class="md">' }); i++; }
      else if (/^\s*&gt;\s/.test(line)) {
        var quote = [];
        while (i < lines.length && /^\s*&gt;/.test(lines[i])) quote.push(lines[i++].replace(/^\s*&gt;\s?/, ""));
        out.push({ block: '<blockquote class="md">' + blocks(quote) + "</blockquote>" });
      } else if (ITEM.test(line) && (next = list(lines, i, out)) > i) i = next;
      else if (/^\uE000\d+\uE001\s*$/.test(line) && /^<pre/.test(kept[/\d+/.exec(line)[0]])) { out.push({ block: line }); i++; }
      else { out.push({ text: inline(line) }); i++; }
    }
    // Blocks have space around them, so an empty line beside one isn't needed.
    out = out.filter(function (o, n) {
      return o.block || o.text.trim() || !((out[n - 1] || {}).block || (out[n + 1] || {}).block);
    });
    return out.map(function (o, n) { return o.block || o.text + (out[n + 1] && !out[n + 1].block ? "<br>" : ""); }).join("");
  }

  // The nodes' text as HTML, or null when there is no Markdown in it.
  function convert(nodes) {
    kept = [];
    var text = read(nodes).join("\n");
    if (!/[|*_`~#\[\\]|&gt;|^\s*([-•]|\d+[.)])\s|^\s*---/m.test(text)) return null;
    var before = kept.length;
    text = text
      .replace(/(^|\n)\s*```[^\n]*\n([\s\S]*?)\n?\s*```\s*(?=\n|$)/g, function (_, start, code) {
        return start + keep('<pre class="md"><code>' + code.replace(/\u00a0/g, " ") + "</code></pre>");
      })
      .replace(/\\\[[\s\S]*?\\\]|\\\([\s\S]*?\\\)|(?<![\p{L}\p{N}`\\])`([^`\n]+)`(?![\p{L}\p{N}`])/gu, function (all, code) {
        // Math is left for MathJax.
        return code === undefined ? keep(all.replace(/\n/g, " ")) : keep('<code class="md">' + code + "</code>");
      })
      .replace(/\\([*_|#`~])/g, function (_, mark) { return keep(mark); });
    var changed = kept.slice(before).some(function (k) { return !/^\\[(\[]/.test(k); });
    var lines = text.split("\n"), html = blocks(lines);
    if (!changed && html === lines.join("<br>")) return null;
    return /class="md|<(b|i|s|a)\b/.test(restoreOwn(html, before)) || changed ? restore(html) : null;
  }
  // Only what was added here, without the tags that the text already had.
  function restoreOwn(html, before) {
    return html.replace(/\uE000(\d+)\uE001/g, function (_, n) { return n < before ? "" : kept[n]; });
  }

  function format(element) {
    var run = [], changed = false;
    function flush() {
      if (!run.length) return;
      var html = convert(run);
      if (html !== null) {
        var t = document.createElement("template");
        t.innerHTML = html;
        run[0].before(t.content);
        run.forEach(function (n) { n.remove(); });
        changed = true;
      }
      run = [];
    }
    Array.from(element.childNodes).forEach(function (n) {
      if (isInline(n) && !(n.nodeType === 1 && n.querySelector(".mcat-label")) || isLine(n)) return void run.push(n);
      flush();
      if (HOLDS.test(n.nodeName) && format(n)) changed = true;
    });
    flush();
    return changed;
  }

  var style = document.createElement("style");
  style.textContent =
    ".md-block { margin: .5em 0; max-width: 100%; overflow-x: auto; }" +
    "table.md { display: inline-table; border-collapse: collapse; text-align: left; vertical-align: top; }" +
    "table.md th, table.md td { border: 1px solid #8887; padding: .3em .65em; vertical-align: top; }" +
    "table.md th { background: #8882; font-weight: 600; }" +
    "ul.md, ol.md { display: inline-block; vertical-align: top; text-align: left; margin: 0; padding-left: 1.6em; max-width: 100%; box-sizing: border-box; }" +
    "li > .md-block { margin: 0; }" +
    ".md-h { font-weight: 650; line-height: 1.3; margin: .7em 0 .3em; } .md-h1 { font-size: 1.4em; } .md-h2 { font-size: 1.25em; } .md-h3 { font-size: 1.1em; }" +
    "blockquote.md { margin: .5em 0; padding-left: .8em; border-left: 3px solid #8887; text-align: left; }" +
    "code.md, pre.md { font-family: ui-monospace, Menlo, monospace; font-size: .9em; background: #8882; border-radius: 5px; }" +
    "code.md { padding: .1em .35em; } pre.md { margin: .5em 0; padding: .6em .8em; overflow-x: auto; text-align: left; white-space: pre; }" +
    "hr.md { border: 0; border-top: 1px solid #8887; margin: .8em 0; }";
  document.head.append(style);

  return {
    /// Draw the Markdown inside an element. Says whether there was any.
    format: function (element) {
      var changed = format(element);
      // A choice is a button, whose text is formatted by itself.
      element.querySelectorAll(".mcat-label").forEach(function (l) { changed = format(l) || changed; });
      return changed;
    },
  };
})();
