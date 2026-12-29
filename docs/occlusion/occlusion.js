// Image occlusion: a picture with parts of it covered. The apps and the website's
// demo share this. Boxes are kept the way Anki writes them, so cards work in both:
//   {{c1::image-occlusion:rect:left=.1:top=.2:width=.3:height=.1:oi=1}}<br>
// Positions are shares of the picture's size, and "oi" covers a box on other cards too.
var lueurOcclusion = (function () {
  "use strict";
  var NS = "http://www.w3.org/2000/svg";

  // MARK: Reading and writing

  function parse(field) {
    var out = [];
    (field || "").replace(/\{\{c([\d,]+)::image-occlusion:([a-z]+):([\s\S]*?)\}\}/g, function (_, cards, type, rest) {
      var shape = { cards: cards, type: type, keys: [], p: {} };
      // A colon inside a value is written \:
      (rest.match(/(?:\\[\s\S]|[^:\\])+/g) || []).forEach(function (part) {
        var at = part.indexOf("=");
        if (at < 1) return;
        shape.keys.push(part.slice(0, at));
        shape.p[part.slice(0, at)] = part.slice(at + 1);
      });
      out.push(shape);
    });
    return out;
  }

  function write(shapes, coverAll) {
    return shapes.map(function (s) {
      var parts = s.keys.filter(function (k) { return k !== "oi"; }).map(function (k) { return ":" + k + "=" + s.p[k]; });
      return "{{c" + s.cards + "::image-occlusion:" + s.type + parts.join("") + (coverAll ? ":oi=1" : "") + "}}<br>";
    }).join("");
  }

  function decimal(n) { return (Math.round(n * 1e4) / 1e4).toFixed(4).replace(/^0+|0+$/g, "").replace(/^\.$/, ".0000"); }
  function num(s, key) { return parseFloat(s.p[key]) || 0; }
  function set(s, key, value) {
    if (s.keys.indexOf(key) < 0) s.keys.push(key);
    s.p[key] = decimal(value);
  }
  function points(s) {
    return (s.p.points || "").split(" ").filter(Boolean).map(function (p) { return p.split(",").map(Number); });
  }

  // MARK: Drawing

  function svg(tag, attributes, parent) {
    var e = document.createElementNS(NS, tag);
    for (var k in attributes) e.setAttribute(k, attributes[k]);
    if (parent) parent.append(e);
    return e;
  }

  function sizeOf(image) {
    return { w: image.naturalWidth || image.clientWidth || 600, h: image.naturalHeight || image.clientHeight || 400 };
  }

  // Where a shape is, in the picture's own pixels, before it is turned.
  function bounds(s, size) {
    var w = num(s, "width"), h = num(s, "height");
    if (s.type === "ellipse") { w = num(s, "rx") * 2; h = num(s, "ry") * 2; }
    if (s.type === "polygon") {
      var ps = points(s), xs = ps.map(function (p) { return p[0]; }), ys = ps.map(function (p) { return p[1]; });
      w = Math.max.apply(null, xs) - Math.min.apply(null, xs);
      h = Math.max.apply(null, ys) - Math.min.apply(null, ys);
    }
    return { x: num(s, "left") * size.w, y: num(s, "top") * size.h, w: w * size.w, h: h * size.h };
  }

  function draw(s, size, parent, look) {
    var b = bounds(s, size), g = svg("g", {}, parent);
    var angle = num(s, "angle") / 10000 * 360;
    if (angle) g.setAttribute("transform", "rotate(" + angle + " " + b.x + " " + b.y + ")");
    if (s.type === "text") return words(s, size, b, g);
    var style = { fill: look.fill, stroke: look.stroke, "stroke-width": look.width, "vector-effect": "non-scaling-stroke" };
    if (s.type === "ellipse") {
      svg("ellipse", Object.assign({ cx: b.x + b.w / 2, cy: b.y + b.h / 2, rx: b.w / 2, ry: b.h / 2 }, style), g);
    } else if (s.type === "polygon") {
      var ps = points(s);
      var left = Math.min.apply(null, ps.map(function (p) { return p[0]; })), top = Math.min.apply(null, ps.map(function (p) { return p[1]; }));
      svg("polygon", Object.assign({ points: ps.map(function (p) {
        return (b.x + (p[0] - left) * size.w) + "," + (b.y + (p[1] - top) * size.h);
      }).join(" ") }, style), g);
    } else {
      svg("rect", Object.assign({ x: b.x, y: b.y, width: b.w, height: b.h }, style), g);
    }
    if (look.label) {
      var t = svg("text", {
        x: b.x + b.w / 2, y: b.y + b.h / 2, "text-anchor": "middle", "dominant-baseline": "central", fill: "#212121",
        "font-family": "-apple-system, Helvetica, Arial, sans-serif", "font-weight": 600, "pointer-events": "none",
        "font-size": Math.min(b.h * .7, b.w * .7 / Math.max(1, look.label.length * .6), size.h * .09),
      }, g);
      t.textContent = look.label;
    }
    return g;
  }

  // Writing that was put on the picture in Anki. It is always shown.
  function words(s, size, b, g) {
    var scale = num(s, "scale") || 1, px = (s.p.fs ? num(s, "fs") * size.h : 40) * scale;
    var holder = document.createElement("textarea");
    holder.innerHTML = s.p.text || "";
    var lines = holder.value.replace(/\\([\\:])/g, "$1").split("\n");
    var back = svg("rect", { x: b.x, y: b.y, fill: "#fff" }, g);
    lines.forEach(function (line, i) {
      svg("text", { x: b.x, y: b.y + px * (i * 1.1 + .85), "font-size": px, "font-family": "Arial, sans-serif", fill: s.p.fill || "#000", "pointer-events": "none" }, g).textContent = line;
    });
    var longest = Math.max.apply(null, Array.from(g.querySelectorAll("text")).map(function (t) { return t.getComputedTextLength(); }));
    back.setAttribute("width", longest + 5);
    back.setAttribute("height", px * 1.1 * lines.length + 5);
    return g;
  }

  // MARK: On a card

  function css(name, standard, from) {
    return (from && getComputedStyle(from).getPropertyValue(name).trim()) || standard;
  }
  function border(name, color, from) {
    var parts = css(name, "1px " + color, from).split(/\s+/);
    return { width: parseFloat(parts[0]) || 0, stroke: parts[1] || color };
  }

  // Covers the picture in `box` from the marks Anki's engine leaves on the page.
  // With `peek`, only writing and the outline of what was asked stay.
  function cover(box, marks, peek) {
    var image = box.querySelector("img"), size = sizeOf(image), from = box.querySelector("canvas");
    var old = box.querySelector("svg.lueur-boxes");
    if (old) old.remove();
    var out = svg("svg", { "class": "lueur-boxes", viewBox: "0 0 " + size.w + " " + size.h, "aria-hidden": "true" });
    box.append(out);
    var shape = function (e) {
      var d = e.dataset, s = { type: d.shape, keys: [], p: {} };
      ["left", "top", "width", "height", "rx", "ry", "points", "angle", "text", "scale", "fill"].forEach(function (k) { if (d[k] !== undefined) s.p[k] = d[k]; });
      if (d.fontSize) s.p.fs = d.fontSize;
      return s;
    };
    var look = function (fill, line, label) { return { fill: fill, stroke: line.stroke, width: line.width, label: label }; };
    marks.querySelectorAll(".cloze-inactive[data-shape]").forEach(function (e) {
      if (peek || e.dataset.occludeinactive !== "1") return;
      draw(shape(e), size, out, look(css("--inactive-shape-color", "#ffeba2", from), border("--inactive-shape-border", "#212121", from)));
    });
    marks.querySelectorAll(".cloze-highlight[data-shape]").forEach(function (e) {
      var line = border("--highlight-shape-border", "#ff8e8e", from);
      line.width = Math.max(line.width, 3); // easy to spot on a small screen
      draw(shape(e), size, out, look(css("--highlight-shape-color", "#ff8e8e00", from), line));
    });
    marks.querySelectorAll(".cloze[data-shape]").forEach(function (e) {
      draw(shape(e), size, out, look(css("--active-shape-color", "#ff8e8e", from), border("--active-shape-border", "#212121", from), "?"));
    });
    return out;
  }

  // The same for a card that didn't come from Anki's engine, as in the demo.
  function study(box, field, card, shown) {
    var image = box.querySelector("img"), marks = document.createElement("div");
    parse(field).forEach(function (s) {
      var mark = document.createElement("div"), asked = s.cards.split(",").indexOf(String(card)) >= 0;
      mark.className = !asked ? "cloze-inactive" : shown ? "cloze-highlight" : "cloze";
      mark.dataset.shape = s.type;
      s.keys.forEach(function (k) { mark.dataset[k === "oi" ? "occludeinactive" : k === "fs" ? "fontSize" : k] = s.p[k]; });
      marks.append(mark);
    });
    var go = function () { cover(box, marks); box.classList.add("ready"); };
    if (image.complete && image.naturalWidth) go(); else image.addEventListener("load", go);
  }

  // What the card type's own script calls, as anki.imageOcclusion.setup().
  function setup() {
    var box = document.getElementById("image-occlusion-container");
    if (!box) return;
    var image = box.querySelector("img"), toggle = document.getElementById("toggle"), peek = false;
    if (!image) { box.textContent = "This card has no image."; return; }
    var go = function () { cover(box, document, peek); box.classList.add("ready"); };
    if (image.complete && image.naturalWidth) go();
    else {
      image.addEventListener("load", go);
      image.addEventListener("error", function () { box.textContent = "This card's image isn't on this device yet."; });
    }
    if (!toggle) return;
    toggle.hidden = !document.querySelector(".cloze-inactive[data-occludeinactive='1']");
    toggle.textContent = "Show the other parts";
    toggle.onclick = function () {
      peek = !peek;
      toggle.textContent = peek ? "Cover the other parts" : "Show the other parts";
      go();
    };
  }

  // MARK: Making a card

  // An editor for the boxes on one picture. `options` has the field to start
  // from, whether the card is new, and `choose`, which asks for a picture.
  function editor(options) {
    var shapes = parse(options.field), coverAll = !shapes.length || shapes.some(function (s) { return s.p.oi === "1"; });
    var source = "", chosen = -1, past = [], drag = null, oval = false;
    // A box added while editing never takes a removed box's number, or it
    // would take over the schedule of the card that goes with it.
    var used = highest();
    var root = make("div", "occlusion"), bar = make("div", "tools", root), stage = make("div", "picture", root);
    var note = make("p", "help", root), detail = make("div", "tools", root), modes = make("div", "modes", root);
    var pick = button(bar, "Choose image", options.choose);
    var kinds = [["Box", false], ["Oval", true]].map(function (k) {
      var b = button(bar, k[0], function () { oval = k[1]; show(); });
      b.setAttribute("aria-label", "Draw a" + (k[1] ? "n oval" : " box"));
      return { b: b, oval: k[1] };
    });
    var undo = button(bar, "Undo", function () {
      if (!past.length) return;
      shapes = JSON.parse(past.pop());
      chosen = -1;
      show();
    });
    var image = make("img", "", stage), top = svg("svg", {}, stage);
    image.alt = "The picture to cover parts of";
    image.onload = show;
    image.onerror = function () { note.textContent = "That image couldn't be opened."; };
    var which = make("select", "", detail), remove = button(detail, "Remove", removeChosen);
    which.setAttribute("aria-label", "Card for this part");
    which.onchange = function () {
      keep();
      shapes[chosen].cards = which.value;
      used = Math.max(used, Number(which.value));
      show();
    };
    [["Cover every part, ask about one", true], ["Cover only the part being asked", false]].forEach(function (m) {
      var label = make("label", "", modes), radio = make("input", "", label);
      radio.type = "radio";
      radio.name = "cover";
      radio.onchange = function () { coverAll = m[1]; };
      radio.checked = coverAll === m[1];
      label.append(" " + m[0]);
    });

    function make(tag, cls, parent) {
      var e = document.createElement(tag);
      if (cls) e.className = cls;
      if (parent) parent.append(e);
      return e;
    }
    function button(parent, text, press) {
      var b = make("button", "", parent);
      b.type = "button";
      b.textContent = text;
      b.onclick = press;
      return b;
    }
    function numbers(s) { return s.cards.split(",").map(Number); }
    function highest() { return shapes.reduce(function (n, s) { return Math.max.apply(null, numbers(s).concat(n)); }, 0); }
    function asked() { return shapes.filter(function (s) { return s.cards !== "0"; }); }
    function nextNumber() {
      if (!options.fresh) return used + 1;
      var n = 1;
      while (shapes.some(function (s) { return numbers(s).indexOf(n) >= 0; })) n++;
      return n;
    }
    function keep() {
      past.push(JSON.stringify(shapes));
      if (past.length > 100) past.shift();
    }
    function removeChosen() {
      if (chosen < 0) return;
      keep();
      shapes.splice(chosen, 1);
      chosen = -1;
      show();
    }

    function show() {
      var ready = !!source && image.complete && image.clientWidth > 0;
      stage.hidden = !source;
      modes.hidden = !source;
      pick.textContent = source ? "Change image" : "Choose image";
      pick.classList.toggle("main", !source);
      kinds.forEach(function (k) { k.b.hidden = !source; k.b.setAttribute("aria-pressed", String(k.oval === oval)); });
      undo.hidden = !source;
      undo.disabled = !past.length;
      detail.hidden = chosen < 0;
      var cards = new Set([].concat.apply([], asked().map(numbers))).size;
      note.textContent = !source ? "Use a diagram, a labeled photo or a screenshot. You can also paste one."
        : !asked().length ? "Drag across each part you want to hide."
        : chosen >= 0 ? "Drag it to move it, or its corner to resize it. Parts with the same number are asked together."
        : cards + (cards === 1 ? " card" : " cards") + ". Tap a part to change it.";
      if (chosen >= 0) {
        var s = shapes[chosen], all = new Set([s.cards]);
        asked().forEach(function (o) { all.add(o.cards); });
        all.add(String(nextNumber()));
        which.replaceChildren.apply(which, Array.from(all).sort(function (a, b) { return parseInt(a) - parseInt(b); }).map(function (n) {
          var o = document.createElement("option");
          o.value = n;
          o.textContent = "Card " + n;
          o.selected = n === s.cards;
          return o;
        }));
        which.hidden = s.cards === "0";
      }
      top.replaceChildren();
      if (!ready) return;
      var size = sizeOf(image), unit = size.w / image.clientWidth;
      top.setAttribute("viewBox", "0 0 " + size.w + " " + size.h);
      shapes.forEach(function (s, i) {
        var on = i === chosen;
        var g = draw(s, size, top, { fill: on ? "#ff8e8ee6" : "#ffeba2e6", stroke: on ? "#1d62c4" : "#212121", width: on ? 3 : 1, label: s.cards });
        g.dataset.i = i;
        g.setAttribute("role", "button");
        g.setAttribute("tabindex", "0");
        g.setAttribute("aria-label", s.cards === "0" ? "Text on the picture" : "Hidden part " + (i + 1) + ", card " + s.cards);
        g.addEventListener("keydown", function (e) { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); choose(i); } });
        if (on && resizable(s)) {
          var b = bounds(s, size), corner = svg("g", { "class": "corner" }, top);
          svg("circle", { cx: b.x + b.w, cy: b.y + b.h, r: 20 * unit, fill: "transparent" }, corner);
          svg("circle", { cx: b.x + b.w, cy: b.y + b.h, r: 7 * unit, fill: "#fff", stroke: "#1d62c4", "stroke-width": 3, "vector-effect": "non-scaling-stroke" }, corner);
        }
      });
    }
    // Turned shapes and outlines from Anki can be moved, but not resized here.
    function resizable(s) { return (s.type === "rect" || s.type === "ellipse") && !num(s, "angle"); }
    function choose(i) {
      chosen = i;
      show();
      var g = top.querySelector("[data-i='" + i + "']");
      if (g) g.focus({ preventScroll: true });
    }
    function at(e) {
      var r = top.getBoundingClientRect();
      var clamp = function (n) { return Math.min(1, Math.max(0, n)); };
      return { x: clamp((e.clientX - r.left) / r.width), y: clamp((e.clientY - r.top) / r.height) };
    }
    function resize(s, w, h) {
      if (s.type === "ellipse") { set(s, "rx", w / 2); set(s, "ry", h / 2); } else { set(s, "width", w); set(s, "height", h); }
    }

    top.addEventListener("pointerdown", function (e) {
      if (e.button || drag) return;
      e.preventDefault();
      if (document.activeElement && document.activeElement.blur) document.activeElement.blur();
      try { top.setPointerCapture(e.pointerId); } catch (_) { /* a pointer made up by the demo */ }
      var g = e.target.closest("[data-i]"), start = at(e);
      drag = { id: e.pointerId, start: start, x: e.clientX, y: e.clientY, moved: false, before: JSON.stringify(shapes) };
      if (e.target.closest(".corner")) drag.kind = "size";
      else if (g) { drag.kind = "move"; chosen = Number(g.dataset.i); } else { drag.kind = "new"; chosen = -1; }
      if (chosen >= 0) {
        var size = sizeOf(image), b = bounds(shapes[chosen], size);
        drag.from = { x: b.x / size.w, y: b.y / size.h, w: b.w / size.w, h: b.h / size.h };
      }
      show();
    });
    top.addEventListener("pointermove", function (e) {
      if (!drag || e.pointerId !== drag.id) return;
      // A tap is never quite still.
      if (!drag.moved && Math.hypot(e.clientX - drag.x, e.clientY - drag.y) < 6) return;
      var p = at(e), s;
      if (!drag.moved && drag.kind === "new") {
        shapes.push({ cards: String(nextNumber()), type: oval ? "ellipse" : "rect", keys: [], p: {} });
        chosen = shapes.length - 1;
      }
      drag.moved = true;
      s = shapes[chosen];
      if (drag.kind === "new") {
        set(s, "left", Math.min(p.x, drag.start.x));
        set(s, "top", Math.min(p.y, drag.start.y));
        resize(s, Math.abs(p.x - drag.start.x), Math.abs(p.y - drag.start.y));
      } else if (drag.kind === "move") {
        set(s, "left", Math.min(Math.max(0, 1 - drag.from.w), Math.max(0, drag.from.x + p.x - drag.start.x)));
        set(s, "top", Math.min(Math.max(0, 1 - drag.from.h), Math.max(0, drag.from.y + p.y - drag.start.y)));
      } else {
        resize(s, Math.min(1 - drag.from.x, Math.max(.01, drag.from.w + p.x - drag.start.x)), Math.min(1 - drag.from.y, Math.max(.01, drag.from.h + p.y - drag.start.y)));
      }
      show();
    });
    function finish(e) {
      if (!drag || e.pointerId !== drag.id) return;
      var d = drag;
      drag = null;
      if (e.type === "pointercancel") { shapes = JSON.parse(d.before); chosen = -1; return show(); }
      if (d.moved && d.kind === "new") {
        var size = sizeOf(image), b = bounds(shapes[chosen], size), unit = image.clientWidth / size.w;
        // Too thin to have been meant.
        if (b.w * unit < 8 || b.h * unit < 8) { shapes = JSON.parse(d.before); chosen = -1; return show(); }
        used = Math.max(used, Number(shapes[chosen].cards));
      }
      if (d.moved) past.push(d.before);
      // A new part isn't kept selected, so that the next one can be drawn right on.
      if (d.kind === "new") { chosen = -1; show(); } else choose(chosen);
    }
    top.addEventListener("pointerup", finish);
    top.addEventListener("pointercancel", finish);
    root.addEventListener("keydown", function (e) {
      if (chosen < 0 || /INPUT|SELECT/.test(e.target.tagName)) return;
      var step = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key];
      if (e.key === "Backspace" || e.key === "Delete") removeChosen();
      else if (step) {
        keep();
        var s = shapes[chosen];
        set(s, "left", Math.min(1, Math.max(0, num(s, "left") + step[0] * .005)));
        set(s, "top", Math.min(1, Math.max(0, num(s, "top") + step[1] * .005)));
        choose(chosen);
      } else return;
      e.preventDefault();
    });
    new ResizeObserver(function () { if (!drag) show(); }).observe(stage);

    show();
    return {
      element: root,
      open: function (src) {
        source = src || "";
        if (source) image.src = source; else image.removeAttribute("src");
        show();
      },
      empty: function () { return !source; },
      field: function () { return write(shapes, coverAll); },
      problem: function () { return !source ? "Choose an image." : !asked().length ? "Cover at least one part of the image by dragging across it." : null; },
    };
  }

  var style = "#image-occlusion-container, .lueur-covered { position: relative; display: inline-block; max-width: 100%; line-height: 0; }"
    + "#image-occlusion-container:not(.ready) img, .lueur-covered:not(.ready) img { visibility: hidden; }"
    + "#image-occlusion-container canvas { display: none; }"
    + "#toggle { font: inherit; font-size: 16px; margin: 10px 0; padding: 4px 14px; } #toggle[hidden] { display: none; }"
    + ".lueur-boxes { position: absolute; inset: 0; width: 100%; height: 100%; }"
    + ".occlusion .tools { display: flex; flex-wrap: wrap; gap: 6px; margin: 10px 0; }"
    + ".occlusion [hidden] { display: none !important; } .occlusion button:disabled { opacity: .4; }"
    + ".occlusion select { font: inherit; font-size: 15px; min-height: 34px; }"
    + ".occlusion .picture { position: relative; width: fit-content; max-width: 100%; margin: 0 auto; line-height: 0; }"
    + ".occlusion .picture img { display: block; max-width: 100%; max-height: 60vh; }"
    + ".occlusion .picture svg { position: absolute; inset: 0; width: 100%; height: 100%; cursor: crosshair; touch-action: none; -webkit-user-select: none; user-select: none; }"
    + ".occlusion .picture [data-i] { cursor: move; outline: none; } .occlusion .corner { cursor: nwse-resize; }"
    + ".occlusion .modes label { display: block; padding: 5px 0; }";
  var sheet = document.createElement("style");
  sheet.textContent = style;
  document.head.append(sheet);

  window.anki = window.anki || {};
  window.anki.imageOcclusion = { setup: setup };
  return { parse: parse, write: write, cover: cover, study: study, editor: editor };
})();
