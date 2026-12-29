// The simulated Mac, iPhone and iPad on the home page. Each device has its own
// copy of the cards. A change is applied where it is made, sent to the hub on the
// Mac, and replayed on the others, which is also how the real apps behave.
(function () {
  "use strict";

  var root = document.getElementById("demo");
  if (!root) return;

  var COLORS = {
    blue: "#0088ff", indigo: "#5856d6", purple: "#cb30e0", pink: "#ff2d55", red: "#ff3b30",
    orange: "#ff8d28", green: "#34c759", teal: "#30b0c7", yellow: "#ffcc00", brown: "#a2845e",
  };
  var ACCENTS = ["blue", "indigo", "purple", "pink", "red", "orange", "green", "teal"];
  var TINTS = {
    paper: "#d09a3a", rose: "#e0607e", lavender: "#8a6fe0", sky: "#3a8fe0", mint: "#2fae7a", slate: "#6b7a90",
  };
  var NAMES = { mac: "Mac", phone: "iPhone", pad: "iPad" };
  var ORDER = ["mac", "phone", "pad"];

  // MARK: Example cards

  var PASSAGE = {
    title: "Enzyme inhibition",
    text: "<p>Researchers characterized an enzyme, E1, that converts substrate S to product P. Initial reaction velocities were measured at several concentrations of S, first without any inhibitor and then with a fixed concentration of compound X or compound Y.</p><p>Without inhibitor, the maximum velocity was 100 µmol/min and the K<sub>m</sub> was 5 µM. With compound X, the maximum velocity stayed at 100 µmol/min and the apparent K<sub>m</sub> rose to 15 µM. With compound Y, the maximum velocity fell to 40 µmol/min and the K<sub>m</sub> stayed at 5 µM.</p><p>In a second experiment, the researchers dialyzed each mixture to remove unbound small molecules. Enzyme activity returned to its original level in both cases.</p>",
    questions: [
      { stem: "Which type of inhibition does compound X show?", choices: ["Competitive", "Noncompetitive", "Uncompetitive", "Irreversible"], answer: 0, why: "The maximum velocity is unchanged while the apparent Km rises, so enough substrate can outcompete X." },
      { stem: "Where does compound Y most likely bind?", choices: ["Only the active site", "Only the enzyme-substrate complex", "A site other than the active site, with or without substrate bound", "The substrate itself"], answer: 2, why: "A lower maximum velocity with an unchanged Km is the pattern of pure noncompetitive inhibition." },
      { stem: "What is the reaction velocity without inhibitor when the concentration of S is 5 µM?", choices: ["25 µmol/min", "50 µmol/min", "75 µmol/min", "100 µmol/min"], answer: 1, why: "When the substrate concentration equals Km, velocity is half of the maximum." },
      { stem: "What does the dialysis experiment show about both compounds?", choices: ["They bind covalently", "They denature the enzyme", "They bind reversibly", "They are used up by the enzyme"], answer: 2, why: "Removing the unbound compound restored activity, so binding was not permanent." },
      { stem: "With compound X present, which change would bring the velocity closest to 100 µmol/min?", choices: ["Lowering the concentration of S", "Adding more compound X", "Adding compound Y", "Greatly raising the concentration of S"], answer: 3, why: "A competitive inhibitor can be overcome by a high substrate concentration." },
    ],
  };

  function exampleCards() {
    var n = 0;
    // Two cards from one diagram. The other label stays covered on each.
    function occluded(id, part, back) {
      return { id: id, deck: "bio", type: "Image Occlusion", state: "new", front: "Name this part of the cell", image: "img/cell.svg", part: part, back: back,
        alt: "A cell with its parts labeled, and some labels covered",
        parts: "{{c1::image-occlusion:rect:left=.69:top=.84:width=.275:height=.095:oi=1}}<br>{{c2::image-occlusion:rect:left=.785:top=.155:width=.145:height=.095:oi=1}}<br>" };
    }
    function basic(deck, front, back) { return { id: "c" + ++n, deck: deck, type: "Basic", front: front, back: back, state: "new" }; }
    return {
      decks: [
        { id: "mcat", name: "MCAT", cls: true, color: "green" },
        { id: "bio", name: "Biology", parent: "mcat" },
        { id: "phys", name: "Physics", parent: "mcat", color: "blue" },
        { id: "exam", name: "Practice exam 1", cls: true, parent: "mcat" },
        { id: "pass", name: "Passages", parent: "exam", color: "purple" },
        { id: "span", name: "Spanish", cls: true, color: "orange" },
        { id: "verbs", name: "Verbs", parent: "span" },
        { id: "calc", name: "Calculus", color: "blue" },
      ],
      cards: [
        { id: "atp", deck: "bio", type: "Multiple Choice", state: "new", front: "Which organelle makes most of a cell's ATP?",
          questions: [{ stem: "Which organelle makes most of a cell's ATP?", choices: ["Nucleus", "Mitochondrion", "Ribosome", "Lysosome"], answer: 1, why: "Oxidative phosphorylation happens on its inner membrane." }] },
        basic("bio", "What does helicase do?", "Unwinds the DNA double helix"),
        basic("bio", "Where does glycolysis happen?", "In the cytoplasm"),
        basic("bio", "What carries amino acids to the ribosome?", "tRNA"),
        { id: "enzyme", deck: "pass", type: "Passage", state: "new", front: PASSAGE.title, passage: PASSAGE.text, questions: PASSAGE.questions },
        { id: "neuron", deck: "bio", type: "Basic", state: "new", front: "Which part carries the signal away from the cell body?", image: "img/neuron.svg", alt: "A neuron with three labeled parts: A, B and C", back: "B, the axon" },
        occluded("cell1", 1, "Mitochondrion"), occluded("cell2", 2, "Golgi"),
        { id: "energy", deck: "phys", type: "Basic", state: "new", front: "What is the kinetic energy of a mass \\(m\\) moving at speed \\(v\\)?", back: "\\[E_k = \\frac{1}{2}mv^2\\]" },
        basic("phys", "What is the unit of force?", "The newton"),
        basic("phys", "Work done by a constant force?", "Force × distance × cos θ"),
        basic("verbs", "to speak", "hablar"),
        basic("verbs", "to eat", "comer"),
        basic("calc", "Derivative of sin x?", "cos x"),
      ],
    };
  }

  // MARK: Changes. Each returns the ids it touched, so the other devices can light them up.

  var CHANGES = {
    grade: function (doc, op) {
      var card = byId(doc.cards, op.card);
      if (!card) return [];
      card.state = op.rating === 4 || (op.rating === 3 && card.state === "learning") ? "done" : "learning";
      doc.cards.splice(doc.cards.indexOf(card), 1);
      doc.cards.push(card);
      return [card.id, card.deck];
    },
    addCard: function (doc, op) { doc.cards.unshift(copy(op.card)); return [op.card.id, op.card.deck]; },
    remove: function (doc, op) {
      doc.cards = doc.cards.filter(function (c) { return c.id !== op.card; });
      return [];
    },
    move: function (doc, op) {
      doc.cards.forEach(function (c) { if (op.cards.indexOf(c.id) >= 0) c.deck = op.deck; });
      return op.cards.concat(op.deck);
    },
    place: function (doc, op) {
      var deck = byId(doc.decks, op.deck);
      // A class can't go inside itself, or inside a class it holds.
      if (!deck || (op.parent && parts(doc, op.deck).indexOf(op.parent) >= 0)) return [];
      deck.parent = op.parent;
      return [op.deck];
    },
    color: function (doc, op) {
      var deck = byId(doc.decks, op.deck);
      if (deck) deck.color = op.color;
      return [op.deck];
    },
    addDeck: function (doc, op) { doc.decks.push(copy(op.deck)); return [op.deck.id]; },
  };

  function copy(x) { return JSON.parse(JSON.stringify(x)); }
  function byId(list, id) { return list.filter(function (x) { return x.id === id; })[0]; }
  function esc(s) { return String(s).replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; }); }
  function bare(s) { return s.replace(/\\[()[\]]/g, ""); } // as the apps' lists show LaTeX

  // Text with its math drawn. The first time, MathJax has to load, and then everything is drawn again.
  var drawn = {}, mathReady = null;
  lueurMath.source = "mathjax/tex-svg-full.js";
  function rich(text) {
    return text.split(/(\\\([\s\S]*?\\\)|\\\[[\s\S]*?\\\])/).map(function (part, i) {
      if (i % 2 === 0) return esc(part);
      if (window.MathJax && MathJax.tex2svg) {
        return drawn[part] || (drawn[part] = MathJax.tex2svg(part.slice(2, -2), { display: part[1] === "[" }).outerHTML);
      }
      loadMath();
      return "<span>" + esc(part.slice(2, -2)) + "</span>";
    }).join("");
  }
  function loadMath() {
    if (!mathReady) mathReady = lueurMath.load().then(function () {
      document.head.append(MathJax.svgStylesheet());
      ORDER.forEach(function (id) { if (!devices[id].ui.sheet) draw(devices[id]); });
    }, function () { mathReady = null; });
    return mathReady;
  }
  function wait(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }

  // MARK: Devices and syncing

  var devices = {}, hub, focus, feature, made = 0, turn = 0;
  var calm = window.matchMedia("(prefers-reduced-motion: reduce)");

  function start() {
    turn++;
    hub = [];
    ORDER.forEach(function (id) {
      var d = devices[id] || (devices[id] = { id: id });
      d.doc = exampleCards();
      d.queue = [];
      d.seen = 0;
      d.online = true;
      d.syncing = false;
      d.lit = [];
      d.look = { mode: "light", accent: "", tint: "", size: 1 };
      d.ui = { deck: id === "phone" ? "" : "bio", closed: {} };
    });
  }

  function linked(d) { return d.id === "mac" || (d.online && devices.mac.online); }
  function behind(d) { return hub.slice(d.seen).some(function (op) { return op.from !== d.id; }); }

  function change(d, op) {
    op.from = d.id;
    CHANGES[op.type](d.doc, op);
    d.queue.push(op);
    draw(d);
    sync();
  }

  function sync() {
    var senders = ORDER.map(function (id) { return devices[id]; }).filter(function (d) { return linked(d) && d.queue.length; });
    senders.forEach(function (d) { hub = hub.concat(d.queue); d.queue = []; });
    var takers = ORDER.map(function (id) { return devices[id]; }).filter(function (d) { return linked(d) && behind(d); });
    var now = turn;
    takers.concat(senders).forEach(function (d) { d.syncing = true; });
    status();
    fly(senders, takers).then(function () {
      if (now !== turn) return;
      takers.forEach(function (d) {
        if (!linked(d)) return;
        d.lit = [];
        hub.slice(d.seen).forEach(function (op) {
          if (op.from !== d.id) d.lit = d.lit.concat(CHANGES[op.type](d.doc, op));
        });
        d.seen = hub.length;
        // Leave a form that is being filled in alone.
        if (!d.ui.sheet) draw(d);
      });
      takers.concat(senders).forEach(function (d) { d.syncing = false; });
      status();
      if (takers.length) say("Synced to " + takers.map(function (d) { return NAMES[d.id]; }).join(" and ") + ".");
      setTimeout(function () { takers.forEach(function (d) { d.lit = []; }); }, 1500);
    });
  }

  // A glimmer goes from the device that changed to the Mac, then on to the others.
  function fly(senders, takers) {
    if (!senders.length && !takers.length) return Promise.resolve();
    if (calm.matches || !root.animate) return wait(400);
    var first = senders.filter(function (d) { return d.id !== "mac"; })
      .map(function (d) { return glimmer(d, devices.mac); });
    return Promise.all(first).then(function () {
      return Promise.all(takers.filter(function (d) { return d.id !== "mac"; })
        .map(function (d) { return glimmer(devices.mac, d); }));
    }).then(function () { return first.length ? null : wait(100); });
  }

  function glimmer(from, to) {
    function middle(d) {
      var box = d.frame.getBoundingClientRect(), all = root.getBoundingClientRect();
      return [box.left + box.width / 2 - all.left, box.top + box.height / 2 - all.top];
    }
    var a = middle(from), b = middle(to), star = document.createElement("div");
    star.className = "glimmer";
    star.innerHTML = STAR;
    root.appendChild(star);
    function at(p, scale) { return "translate(" + p[0] + "px," + p[1] + "px) scale(" + scale + ")"; }
    var half = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2 - 30];
    var move = star.animate([
      { transform: at(a, .3), opacity: 0 }, { transform: at(half, 1.2), opacity: 1 }, { transform: at(b, .4), opacity: .2 },
    ], { duration: 650, easing: "ease-in-out" });
    var end = function () { star.remove(); };
    // A tab in the background doesn't finish animations, so don't wait on them alone.
    return Promise.race([move.finished, wait(900)]).then(end, end);
  }

  // MARK: Reading a device's cards

  // A deck and everything inside it, however deep.
  function parts(doc, id) {
    return doc.decks.filter(function (d) { return d.parent === id; }).reduce(function (all, d) { return all.concat(parts(doc, d.id)); }, [id]);
  }
  function placeOf(doc, deck) {
    var parent = deck.parent && byId(doc.decks, deck.parent);
    return (parent ? placeOf(doc, parent) + " › " : "") + deck.name;
  }
  function cardsIn(doc, id) {
    var ids = parts(doc, id);
    return doc.cards.filter(function (c) { return ids.indexOf(c.deck) >= 0; });
  }
  function counts(doc, id) {
    var cards = cardsIn(doc, id);
    return ["new", "learning"].map(function (s) { return cards.filter(function (c) { return c.state === s; }).length; });
  }
  function colorOf(doc, deck) {
    var parent = deck.parent && byId(doc.decks, deck.parent);
    return deck.color || (parent ? colorOf(doc, parent) : "");
  }
  function nextCard(d) {
    var cards = cardsIn(d.doc, d.ui.deck), only = d.ui.only && byId(cards, d.ui.only);
    if (only && only.state === "new") return only; // the tour starts at a certain card
    return cards.filter(function (c) { return c.state === "new"; })[0] || cards.filter(function (c) { return c.state === "learning"; })[0];
  }

  // MARK: Drawing

  var STAR = '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M12 0l2 9.2L20 6l-4.6 5L24 12l-8.600 1L20 18l-6-3.200L12 24l-2-9.200L4 18l4.600-5L0 12l8.600-1L4 6l6 3.200z"/></svg>';
  var PATHS = {
    deck: '<rect x="4" y="9" width="16" height="12" rx="2.500" fill="currentColor"/><path d="M6 6.200h12M8 3.200h8" stroke-width="1.800"/>',
    folder: '<path fill="currentColor" stroke="none" d="M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
    plus: '<path d="M12 5v14M5 12h14"/>', back: '<path d="M15 5l-7 7 7 7"/>', down: '<path d="M6 9l6 6 6-6"/>',
    right: '<path d="M9 6l6 6-6 6"/>', more: '<g fill="currentColor" stroke="none"><circle cx="5" cy="12" r="1.800"/><circle cx="12" cy="12" r="1.800"/><circle cx="19" cy="12" r="1.800"/></g>',
    sync: '<path d="M20 11a8 8 0 0 0-14.500-3.500M4 13a8 8 0 0 0 14.500 3.500M5 3v5h5M19 21v-5h-5"/>',
    off: '<path d="M7 18a4.500 4.500 0 0 1-.5-9A6 6 0 0 1 17.500 10a4 4 0 0 1 .5 8zM4 4l16 16"/>',
    palette: '<path d="M12 3a9 9 0 1 0 0 18c1.500 0 2-1 1.500-2-.7-1.500.3-3 2-3H18a3 3 0 0 0 3-3c0-5.500-4-10-9-10z"/><g fill="currentColor" stroke="none"><circle cx="8" cy="10" r="1.200"/><circle cx="12" cy="7.500" r="1.200"/><circle cx="16" cy="10" r="1.200"/></g>',
    pencil: '<path d="M4 20l1-4.500L16.500 4a2.100 2.100 0 0 1 3 3L8 18.500z"/>',
    lock: '<rect x="5" y="11" width="14" height="9.500" rx="2" fill="currentColor"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
    check: '<path d="M5 12.500l4.500 4.500L19 7.500"/>',
  };
  function icon(name) {
    return '<svg class="i" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + PATHS[name] + "</svg>";
  }
  function button(act, arg, label, cls, extra) {
    return '<button type="button" data-act="' + act + '" data-arg="' + esc(arg === undefined ? "" : arg) + '" class="' + (cls || "") + '" ' + (extra || "") + ">" + label + "</button>";
  }
  function iconButton(act, arg, name, label) { return button(act, arg, icon(name), "ib", 'aria-label="' + esc(label) + '"'); }
  function lit(d, id) { return d.lit.indexOf(id) >= 0 ? " lit" : ""; }

  function drawList(d) {
    var doc = d.doc;
    function pad(deep) { return deep ? ' style="padding-left:' + deep * 20 + 'px"' : ""; }
    function row(deck, deep) {
      var n = counts(doc, deck.id), color = colorOf(doc, deck), open = !d.ui.closed[deck.id];
      return '<div class="row' + (d.id !== "phone" && d.ui.deck === deck.id ? " on" : "") + lit(d, deck.id) + '" data-drop="' + (deck.cls ? deck.id : deck.parent || "") + '"' + pad(deep) + '>' +
        (deck.cls ? button("fold", deck.id, icon(open ? "down" : "right"), "fold", 'aria-expanded="' + open + '" aria-label="Decks in ' + esc(deck.name) + '"') : "") +
        button("open", deck.id,
          '<span class="tint" style="color:' + (COLORS[color] || "var(--muted)") + '">' + icon(deck.cls ? "folder" : "deck") + "</span>" +
          '<span class="name">' + esc(deck.name) + '</span><span class="n new">' + (n[0] || "") + '</span><span class="n learn">' + (n[1] || "") + "</span>",
          "deck" + (deck.cls ? " cls" : ""), 'data-drag="' + deck.id + '"') +
        "</div>";
    }
    var html = '<div class="bar"><b>' + (d.id === "phone" ? "Decks" : "") + "</b><span>" + iconButton("menu", "add", "plus", "Add") +
      iconButton("syncnow", "", linked(d) ? "sync" : "off", "Sync") + '</span></div><div class="scroll list" data-scroll="list"><h4>Classes</h4>';
    function tree(deck, deep) {
      if (!deck.cls || d.ui.closed[deck.id]) return row(deck, deep);
      var inside = doc.decks.filter(function (x) { return x.parent === deck.id; });
      return row(deck, deep) + (inside.map(function (x) { return tree(x, deep + 1); }).join("") ||
        '<div class="hint" data-drop="' + deck.id + '"' + pad(deep + 1) + '>Drag decks here</div>');
    }
    html += doc.decks.filter(function (x) { return x.cls && !x.parent; }).map(function (x) { return tree(x, 0); }).join("");
    var loose = doc.decks.filter(function (x) { return !x.cls && !x.parent; });
    html += '<h4 data-drop="">Decks</h4>' + (loose.map(function (x) { return row(x, 0); }).join("") ||
      '<div class="hint" data-drop="">Drag a deck here to take it out of its class</div>');
    return '<nav class="side" aria-label="Decks">' + html + "</div>" +
      button("sheet", "looks", icon("palette") + "Appearance", "looks") + "</nav>";
  }

  function drawDeck(d) {
    var deck = byId(d.doc.decks, d.ui.deck), back = d.id === "phone" ? iconButton("home", "", "back", "Back to decks") : "";
    if (!deck) return '<section class="main"><p class="empty">Choose a deck</p></section>';
    var n = counts(d.doc, deck.id), picked = d.ui.picked;
    var due = [n[0] ? n[0] + " new" : "", n[1] ? n[1] + " learning" : ""].filter(Boolean).join(", ");
    var html = '<div class="bar">' + back + "<b>" + esc(deck.name) + "</b><span>" + (deck.cls ? "" : iconButton("sheet", "card", "plus", "Add to this deck")) +
      iconButton("menu", "deck:" + deck.id, "more", "Deck options") + '</span></div><div class="due"><span class="tint" style="color:' + (COLORS[colorOf(d.doc, deck)] || "var(--muted)") + '">' +
      icon(deck.cls ? "folder" : "deck") + "</span><span>" + (due ? due + " today" : "Nothing due right now") + "</span>" + button("study", "", "Study", "go") + "</div>";
    html += '<div class="scroll cards" data-scroll="cards">' + cardsIn(d.doc, deck.id).map(function (c) {
      var on = picked && picked.indexOf(c.id) >= 0;
      return '<div class="card' + lit(d, c.id) + '">' +
        button(picked ? "pick" : "peek", c.id,
          (picked ? '<span class="circle' + (on ? " on" : "") + '">' + (on ? icon("check") : "") + "</span>" : "") +
          "<span><span class=\"front\">" + esc(bare(c.front)) + "</span><small>" + c.type + "</small></span>", "what", picked ? 'aria-pressed="' + on + '"' : "") +
        (picked ? "" : iconButton("menu", "card:" + c.id, "more", "More for " + bare(c.front))) + "</div>";
    }).join("") + "</div>";
    if (picked) html += '<div class="foot">' + button("unpick", "", "Cancel", "plain") + "<span>" + picked.length + " selected</span>" +
      button("menu", "move", "Move to deck", "go", picked.length ? "" : "disabled") + "</div>";
    return '<section class="main">' + html + "</section>";
  }

  function drawStudy(d) {
    var deck = byId(d.doc.decks, d.ui.deck), card = nextCard(d), n = counts(d.doc, d.ui.deck), shown = d.ui.shown;
    var html = '<div class="bar">' + iconButton("stop", "", "back", "Back to " + deck.name) + "<b>" + esc(deck.name) +
      "</b>" + (card ? iconButton("peek", card.id, "pencil", "Edit card") : "") + '<span class="counts" aria-label="' + n[0] + " new, " + n[1] + ' learning"><i class="new">' + n[0] + '</i><i class="learn">' + n[1] + '</i><i class="rev">0</i></span></div>';
    if (!card) return '<section class="main">' + html + '<div class="empty"><strong>Done for now</strong>Nothing else is due in ' + esc(deck.name) + " today.</div></section>";
    html += card.questions ? drawQuiz(d, card) : '<div class="scroll face" data-scroll="face"><p>' + rich(card.front) + "</p>" + (card.image ? (card.parts ? '<div class="lueur-covered" data-card="' + card.id + '">' : "") + '<img src="' + esc(card.image) + '" alt="' + esc(card.alt || "") + '">' + (card.parts ? "</div>" : "") : "") +
      (shown ? "<hr><p>" + rich(card.back) + "</p>" : "") + "</div>";
    var labels = card.state === "learning" ? ["1m", "6m", "1d", "4d"] : ["1m", "6m", "10m", "4d"];
    html += '<div class="answer">' + (shown ? ["Again", "Hard", "Good", "Easy"].map(function (name, i) {
      return button("grade", i + 1, "<small>" + labels[i] + "</small>" + name, "grade");
    }).join("") : button("show", "", "Show answer", "go wide")) + "</div>";
    return '<section class="main study">' + html + "</section>";
  }

  function drawQuiz(d, card) {
    var quiz = d.ui.quiz || (d.ui.quiz = { at: 0, picks: {}, struck: {} }), shown = d.ui.shown, single = !card.passage;
    function question(q, i) {
      return '<article class="q">' + (single ? "" : '<div class="num">Question ' + (i + 1) + " of " + card.questions.length + "</div>") + '<div class="stem">' + rich(q.stem) + "</div>" +
        q.choices.map(function (c, k) {
          var picked = quiz.picks[i] === k, key = i + "-" + k, cls = "choice";
          if (picked) cls += " picked";
          if (quiz.struck[key]) cls += " struck";
          if (shown && q.answer === k) cls += " right";
          if (shown && picked && q.answer !== k) cls += " wrong";
          return '<div class="' + cls + '">' + button("choose", key, "<b>" + "ABCDE"[k] + "</b><span>" + rich(c) + "</span>", "pickbox", (shown ? "disabled " : "") + 'aria-pressed="' + picked + '"') +
            (shown ? "" : button("strike", key, "×", "strike", 'aria-label="Rule out ' + "ABCDE"[k] + '"')) + "</div>";
        }).join("") + (shown ? '<div class="verdict">' + (quiz.picks[i] === undefined ? "Not answered. Correct answer: " + "ABCDE"[q.answer]
          : quiz.picks[i] === q.answer ? "Correct" : "You chose " + "ABCDE"[quiz.picks[i]] + ". Correct answer: " + "ABCDE"[q.answer]) + "</div><div>" + rich(q.why) + "</div>" : "") + "</article>";
    }
    var right = card.questions.filter(function (q, i) { return quiz.picks[i] === q.answer; }).length;
    var ratio = right / card.questions.length;
    var score = shown ? '<div class="score">' + (single ? "" : right + " of " + card.questions.length + " correct. ") +
      "Suggested grade: " + (ratio === 1 ? "Good" : ratio >= .6 ? "Hard" : "Again") + "</div>" : "";
    if (single) return '<div class="scroll quiz" data-scroll="quiz">' + score + question(card.questions[0], 0) + "</div>";
    var dots = '<div class="dots">' + card.questions.map(function (q, i) {
      var cls = "dot";
      if (shown) cls += quiz.picks[i] === q.answer ? " right" : " wrong";
      else cls += (i === quiz.at ? " at" : "") + (quiz.picks[i] !== undefined ? " done" : "");
      return button("goto", i, i + 1, cls, 'aria-label="Question ' + (i + 1) + '"');
    }).join("") + "</div>";
    return '<div class="split"><div class="scroll passage" data-scroll="passage"><b>' + esc(card.front) + "</b>" + card.passage + '</div><div class="scroll quiz" data-scroll="quiz">' +
      dots + score + (shown ? card.questions.map(question).join("") : question(card.questions[quiz.at], quiz.at) +
        '<div class="step">' + button("goto", quiz.at - 1, "Previous", "plain", quiz.at ? "" : "disabled") + button("goto", quiz.at + 1, "Next", "plain", quiz.at < card.questions.length - 1 ? "" : "disabled") + "</div>") + "</div></div>";
  }

  function swatches(act, list, chosen, none) {
    return '<div class="swatches">' + button(act, "", chosen ? "" : icon("check"), "swatch none", 'aria-label="' + none + '" aria-pressed="' + !chosen + '"') + Object.keys(list).map(function (id) {
      return button(act, id, chosen === id ? icon("check") : "", "swatch", 'style="background:' + list[id] + '" aria-label="' + id + '" aria-pressed="' + (chosen === id) + '"');
    }).join("") + "</div>";
  }

  var SYMBOLS = [["a/b", "\\frac{•}{}", "Fraction"], ["xⁿ", "^{•}", "Power"], ["xₙ", "_{•}", "Below the line"], ["√", "\\sqrt{•}", "Square root"], ["Δ", "\\Delta •", "Delta"], ["→", "\\to •", "Arrow"], ["H₂O", "\\ce{•}", "Chemistry"]];
  var TOOLS = '<div class="tools">' + button("math", "•", "Math", "tool") + button("image", "", "Image", "tool") +
    SYMBOLS.map(function (s) { return button("math", s[1], s[0], "tool", 'aria-label="' + s[2] + '" title="' + s[2] + '"'); }).join("") + "</div>" +
    '<div class="preview" hidden></div><input type="file" class="files" accept="image/*" hidden>';

  // Draws the math of the box being typed in, as the real editor does.
  function preview(d) {
    var out = d.screen.querySelector(".preview"), box = d.box;
    if (!out || !box || !box.isConnected) return;
    var text = lueurMath.dollars(box.value);
    out.hidden = !lueurMath.found(text);
    if (out.hidden) return;
    if (!window.MathJax || !MathJax.tex2svg) loadMath().then(function () { preview(d); });
    out.innerHTML = "<small>Preview</small>" + rich(text);
  }

  // The same boxes as the real editor. They can be typed in, but nothing is kept.
  function drawEditor(card) {
    function box(label, text, tall) {
      return "<label>" + label + (tall ? '<textarea rows="' + tall + '">' + esc(text) + "</textarea>" : '<input value="' + esc(text) + '" autocomplete="off">') + "</label>";
    }
    function plain(html) { var e = document.createElement("div"); e.innerHTML = html.replace(/<\/p><p>/g, "\n\n"); return e.textContent; }
    if (card.parts) return TOOLS + '<div class="covering" data-card="' + card.id + '"></div>' + box("Header", card.front);
    if (!card.questions) return TOOLS + box("Front", card.front) + (card.image ? '<img class="kept" src="' + esc(card.image) + '" alt="' + esc(card.alt || "") + '">' : "") + box("Back", card.back);
    return (card.passage ? box("Title", card.front) + box("Passage", plain(card.passage), 5) : "") + card.questions.map(function (q, i) {
      var name = card.passage ? "Question " + (i + 1) : "Question";
      return (card.passage ? "<h4>" + name + "</h4>" : "") + box(card.passage ? "Text" : name, q.stem, 2) + '<fieldset><legend>Choices. Pick the right one.</legend>' + q.choices.map(function (c, k) {
        return '<div class="opt"><input type="radio" name="right' + i + '"' + (q.answer === k ? " checked" : "") + ' aria-label="' + "ABCDE"[k] + ' is right"><input value="' + esc(c) + '" autocomplete="off" aria-label="Choice ' + "ABCDE"[k] + '"></div>';
      }).join("") + "</fieldset>" + box("Explanation", q.why, 2);
    }).join("");
  }

  function drawSheet(d) {
    var ui = d.ui, look = d.look, title, body, foot;
    if (!ui.sheet) return "";
    if (ui.sheet.indexOf("edit:") === 0) {
      title = "Edit card";
      body = drawEditor(byId(d.doc.cards, ui.sheet.slice(5)));
      foot = '<span class="why">' + icon("lock") + "Saving is off in this demo</span>" + button("close", "", "Cancel", "plain") +
        button("locked", "", icon("lock") + "Save", "go locked", 'aria-disabled="true"');
    } else if (ui.sheet === "looks") {
      var accents = {};
      ACCENTS.forEach(function (c) { accents[c] = COLORS[c]; });
      title = "Appearance";
      body = "<h4>Light or dark</h4><div class=\"seg\">" + ["light", "dark"].map(function (m) {
        return button("mode", m, m === "light" ? "Light" : "Dark", look.mode === m ? "on" : "", 'aria-pressed="' + (look.mode === m) + '"');
      }).join("") + "</div><h4>Buttons and highlights</h4>" + swatches("accent", accents, look.accent, "Standard color") +
        "<h4>Background</h4>" + swatches("tintbg", TINTS, look.tint, "Plain background") +
        '<h4>Card size</h4><div class="seg">' + [["1", "Normal"], ["1.25", "Large"]].map(function (s) {
          return button("size", s[0], s[1], look.size === +s[0] ? "on" : "", 'aria-pressed="' + (look.size === +s[0]) + '"');
        }).join("") + "</div>";
      foot = button("close", "", "Done", "go");
    } else if (ui.sheet.indexOf("color:") === 0) {
      var deck = byId(d.doc.decks, ui.sheet.slice(6));
      title = "Color for " + esc(deck.name);
      body = swatches("paint", COLORS, deck.color || "", deck.parent ? "Same as its class" : "No color") + "<p>" +
        (deck.cls ? "What's in this class uses its color unless you give it its own." : deck.parent ? "With no color of its own, this deck uses its class's color." : "") + "</p>";
      foot = button("close", "", "Done", "go");
    } else if (ui.sheet.indexOf("class:") === 0) {
      var into = byId(d.doc.decks, ui.sheet.slice(6));
      title = "New class" + (into ? " in " + esc(into.name) : "");
      body = '<p>A class holds decks and other classes, like a folder.</p><label>Name<input name="name" maxlength="24" autocomplete="off"></label>';
      foot = button("close", "", "Cancel", "plain") + button("saveclass", "", "Save", "go");
    } else {
      var kind = ui.kind || "Basic";
      title = "New card";
      body = '<div class="seg">' + ["Basic", "Multiple Choice"].map(function (k) { return button("kind", k, k, kind === k ? "on" : "", 'aria-pressed="' + (kind === k) + '"'); }).join("") + "</div>" +
        (kind === "Basic" ? TOOLS + '<label>Front<input name="front" maxlength="120" autocomplete="off"></label><label>Back<input name="back" maxlength="120" autocomplete="off"></label><img class="kept" alt="" hidden>'
          : '<label>Question<input name="front" maxlength="120" autocomplete="off"></label><fieldset><legend>Choices. Pick the right one.</legend>' + [0, 1, 2, 3].map(function (i) {
            return '<div class="opt"><input type="radio" name="answer" value="' + i + '"' + (i ? "" : " checked") + ' aria-label="' + "ABCD"[i] + ' is right"><input name="c' + i + '" maxlength="80" autocomplete="off" aria-label="Choice ' + "ABCD"[i] + '" placeholder="' + "ABCD"[i] + '"></div>';
          }).join("") + "</fieldset>");
      foot = button("close", "", "Cancel", "plain") + button("savecard", "", "Add", "go");
    }
    return '<div class="shade"><div class="sheet" role="dialog" aria-label="' + title + '"><div class="bar"><b>' + title + '</b></div><div class="scroll body" data-scroll="sheet">' + body +
      '<p class="problem" role="alert"></p></div><div class="foot">' + foot + "</div></div></div>";
  }

  function drawMenu(d) {
    var menu = d.ui.menu, doc = d.doc, items = [];
    if (!menu) return "";
    var kind = menu.id.split(":")[0], id = menu.id.split(":")[1];
    function item(act, arg, label, cls) { items.push(button(act, arg, label, cls)); }
    if (kind === "add") {
      item("sheet", "card", "New card");
      item("sheet", "class:", "New class");
    } else if (kind === "deck") {
      var deck = byId(doc.decks, id);
      item("sheet", "color:" + id, "Color…");
      if (deck.cls) item("sheet", "class:" + id, "New class in this class…");
      var within = parts(doc, id);
      doc.decks.filter(function (x) { return x.cls && x.id !== deck.parent && within.indexOf(x.id) < 0; }).forEach(function (x) { item("place", x.id, "Move to " + esc(placeOf(doc, x))); });
      if (deck.parent) item("place", "", "Take out of " + esc(byId(doc.decks, deck.parent).name));
    } else if (kind === "card") {
      item("peek", id, "Edit");
      item("menu", "one:" + id, "Move to deck");
      item("select", id, "Select several");
      item("remove", id, "Delete", "danger");
    } else {
      items.push("<h4>Move to deck</h4>");
      doc.decks.filter(function (x) { return !x.cls; }).forEach(function (x) { item("moveto", x.id, esc(placeOf(doc, x))); });
    }
    return '<div class="cover" data-act="nomenu"></div><div class="menu" style="left:' + menu.x + "px;top:" + menu.y + 'px">' + items.join("") + "</div>";
  }

  function draw(d) {
    var screen = d.screen, ui = d.ui, look = d.look, scrolls = {}, had = null;
    screen.querySelectorAll("[data-scroll]").forEach(function (e) { scrolls[e.dataset.scroll] = e.scrollTop; });
    var at = document.activeElement;
    if (screen.contains(at) && at.dataset.act) had = [at.dataset.act, at.dataset.arg];
    if (ui.deck && !byId(d.doc.decks, ui.deck)) ui.deck = "";
    var main = ui.studying && ui.deck ? drawStudy(d) : drawDeck(d);
    screen.className = "screen " + look.mode + (look.tint ? " tinted" : "");
    screen.style.setProperty("--accent", COLORS[look.accent] || (look.mode === "dark" ? "#0a84ff" : COLORS.blue));
    screen.style.setProperty("--bgtint", TINTS[look.tint] || "transparent");
    screen.style.setProperty("--size", look.size);
    screen.innerHTML = (d.id === "phone" ? (ui.deck ? main : drawList(d)) : drawList(d) + main) + drawSheet(d) + drawMenu(d);
    screen.querySelectorAll("[data-scroll]").forEach(function (e) { e.scrollTop = scrolls[e.dataset.scroll] || 0; });
    screen.querySelectorAll("[data-card].lueur-covered").forEach(function (box) {
      var card = byId(d.doc.cards, box.dataset.card);
      lueurOcclusion.study(box, card.parts, card.part, ui.shown);
    });
    screen.querySelectorAll("[data-card].covering").forEach(function (box) {
      var card = byId(d.doc.cards, box.dataset.card);
      d.covering = lueurOcclusion.editor({ field: card.parts, choose: function () { screen.querySelector(".files").click(); } });
      box.append(d.covering.element);
      d.covering.open(card.image);
    });
    var menu = screen.querySelector(".menu");
    if (menu) {
      menu.style.left = Math.max(8, Math.min(ui.menu.x, screen.clientWidth - menu.offsetWidth - 8)) + "px";
      menu.style.top = Math.max(8, Math.min(ui.menu.y, screen.clientHeight - menu.offsetHeight - 8)) + "px";
    }
    if (had) screen.querySelectorAll("[data-act]").forEach(function (e) {
      if (e.dataset.act === had[0] && e.dataset.arg === had[1]) e.focus({ preventScroll: true });
    });
  }

  // MARK: What the buttons do

  function field(d, name) { var e = d.screen.querySelector('[name="' + name + '"]'); return e ? e.value.trim() : ""; }
  function problem(d, text) { d.screen.querySelector(".problem").textContent = text; }
  function clearCard(ui) { ui.shown = false; ui.quiz = null; }

  var ACTIONS = {
    open: function (d, id) { var ui = d.ui; ui.deck = id; ui.studying = false; ui.picked = null; clearCard(ui); },
    home: function (d) { d.ui.deck = ""; d.ui.picked = null; },
    fold: function (d, id) { d.ui.closed[id] = !d.ui.closed[id]; },
    study: function (d) { d.ui.studying = true; d.ui.picked = null; clearCard(d.ui); },
    peek: function (d, id) { d.ui.sheet = "edit:" + id; },
    math: function (d, latex) {
      var box = d.box && d.box.isConnected ? d.box : d.screen.querySelector(".sheet label input");
      var at = box.selectionStart, end = box.selectionEnd, before = box.value.slice(0, at), inside = box.value.slice(at, end);
      if (before.lastIndexOf("\\(") <= before.lastIndexOf("\\)")) latex = "\\(" + latex + "\\)";
      var put = latex.split("•");
      box.value = before + put[0] + inside + put[1] + box.value.slice(end);
      at += put[0].length + inside.length;
      if (!touring) box.focus({ preventScroll: true });
      box.setSelectionRange(at, at);
      d.box = box;
      preview(d);
      return true;
    },
    image: function (d) { d.screen.querySelector(".files").click(); return true; },
    locked: function (d) {
      d.screen.querySelector(".why").classList.add("no");
      say("You can try out editing here, but changes can't be saved in the demo.");
      return true;
    },
    stop: function (d) { d.ui.studying = false; },
    show: function (d) { d.ui.shown = true; },
    grade: function (d, rating) {
      var card = nextCard(d);
      clearCard(d.ui);
      change(d, { type: "grade", card: card.id, rating: +rating });
    },
    choose: function (d, key) {
      var k = key.split("-").map(Number), quiz = d.ui.quiz;
      quiz.picks[k[0]] = k[1];
      delete quiz.struck[key];
    },
    strike: function (d, key) {
      var k = key.split("-").map(Number), quiz = d.ui.quiz;
      quiz.struck[key] = !quiz.struck[key];
      if (quiz.struck[key] && quiz.picks[k[0]] === k[1]) delete quiz.picks[k[0]];
    },
    goto: function (d, i) { d.ui.quiz.at = +i; },
    menu: function (d, id, e) {
      var x = 40, y = 60;
      if (e) {
        var box = e.getBoundingClientRect(), all = d.screen.getBoundingClientRect(), scale = all.width / d.screen.offsetWidth;
        x = (box.left - all.left) / scale;
        y = (box.bottom - all.top) / scale + 4;
      }
      // The second of two menus opens where the first one was.
      if (d.ui.menu) { x = d.ui.menu.x; y = d.ui.menu.y; }
      d.ui.menu = { id: id, x: x, y: y };
    },
    nomenu: function () {},
    sheet: function (d, id) { d.ui.sheet = id; d.ui.kind = "Basic"; },
    close: function (d) { d.ui.sheet = ""; },
    kind: function (d, k) { d.ui.kind = k; },
    select: function (d, id) { d.ui.picked = [id]; },
    pick: function (d, id) {
      var p = d.ui.picked, i = p.indexOf(id);
      if (i < 0) p.push(id); else p.splice(i, 1);
    },
    unpick: function (d) { d.ui.picked = null; },
    moveto: function (d, deck, e, menu) {
      var one = menu && menu.id.indexOf("one:") === 0 && menu.id.slice(4), cards = one ? [one] : d.ui.picked;
      d.ui.picked = null;
      change(d, { type: "move", cards: cards, deck: deck });
    },
    remove: function (d, id) { change(d, { type: "remove", card: id }); },
    place: function (d, parent) { change(d, { type: "place", deck: d.ui.deck, parent: parent }); },
    paint: function (d, color) { change(d, { type: "color", deck: d.ui.sheet.slice(6), color: color }); },
    mode: function (d, m) { d.look.mode = m; },
    accent: function (d, c) { d.look.accent = c; },
    tintbg: function (d, c) { d.look.tint = c; },
    size: function (d, s) { d.look.size = +s; },
    syncnow: function (d) {
      if (linked(d)) sync();
      say(linked(d) ? "Everything is up to date." : "Not synced: " + (d.online ? "the Mac is asleep." : NAMES[d.id] + " is away from home."));
    },
    saveclass: function (d) {
      var name = field(d, "name");
      if (!name) return problem(d, "Give it a name."), true;
      var parent = d.ui.sheet.slice(6);
      d.ui.sheet = "";
      if (parent) d.ui.closed[parent] = false;
      change(d, { type: "addDeck", deck: { id: "d" + ++made, name: name, cls: true, parent: parent } });
    },
    savecard: function (d) {
      var deck = byId(d.doc.decks, d.ui.deck), front = field(d, "front");
      var card = { id: "m" + ++made, deck: deck && !deck.cls ? deck.id : "bio", type: d.ui.kind || "Basic", front: front, state: "new" };
      if (!front) return problem(d, "Fill in the first box."), true;
      card.front = front = lueurMath.dollars(front);
      if (card.type === "Basic") {
        card.back = lueurMath.dollars(field(d, "back"));
        var kept = d.screen.querySelector(".kept");
        if (!kept.hidden) card.image = kept.src;
      }
      else {
        var texts = [0, 1, 2, 3].map(function (i) { return field(d, "c" + i); });
        var chosen = +d.screen.querySelector('[name="answer"]:checked').value, choices = texts.filter(Boolean);
        if (choices.length < 2 || !texts[chosen]) return problem(d, "Fill in at least two choices, including the right one."), true;
        card.questions = [{ stem: front, choices: choices, answer: texts.slice(0, chosen).filter(Boolean).length, why: "" }];
      }
      d.ui.sheet = "";
      change(d, { type: "addCard", card: card });
    },
  };

  function act(d, name, arg, e) {
    var menu = d.ui.menu;
    if (name !== "menu") d.ui.menu = null;
    // True means the form isn't finished, and drawing again would empty it.
    if (ACTIONS[name](d, arg, e, menu) !== true) draw(d);
    if (name === "study" || name === "show" || name === "grade") {
      if (focus === d.id && d.screen.contains(document.activeElement) || document.activeElement === document.body) d.screen.focus({ preventScroll: true });
    }
    var input = (name === "sheet" || name === "kind") && focus === d.id && !touring && d.screen.querySelector(".sheet input");
    if (input) input.focus({ preventScroll: true });
  }

  // MARK: Dragging decks. With a finger, hold first, as on a real iPhone or iPad.

  var drag = null, skipClick = false;
  function listen(d) {
    var screen = d.screen;
    screen.addEventListener("click", function (event) {
      if (skipClick) { skipClick = false; return; }
      var e = event.target.closest("[data-act]");
      if (e && !e.disabled) act(d, e.dataset.act, e.dataset.arg, e);
    });
    screen.addEventListener("keydown", function (event) {
      if (event.key === "Escape" && (d.ui.menu || d.ui.sheet)) { d.ui.menu = null; d.ui.sheet = ""; draw(d); return; }
      if (event.key === "Enter" && event.target.tagName === "INPUT") {
        var save = screen.querySelector(".sheet .foot .go");
        if (save) { event.preventDefault(); act(d, save.dataset.act, save.dataset.arg, save); }
        return;
      }
      if (!d.ui.studying || d.ui.sheet || event.metaKey || event.ctrlKey || event.altKey || !nextCard(d)) return;
      if (event.key === " " && !d.ui.shown && event.target.tagName !== "BUTTON") { event.preventDefault(); act(d, "show"); }
      else if (d.ui.shown && /^[1-4]$/.test(event.key)) { event.preventDefault(); act(d, "grade", event.key); }
    });
    ["focusin", "input"].forEach(function (name) {
      screen.addEventListener(name, function (event) {
        if (event.target.matches(".sheet label input, .sheet textarea")) { d.box = event.target; preview(d); }
      });
    });
    // Read in the browser only. It isn't sent anywhere.
    screen.addEventListener("change", function (event) {
      var file = event.target.matches(".files") && event.target.files[0], kept = d.screen.querySelector(".kept");
      if (!file || !/^image\//.test(file.type)) return;
      var reader = new FileReader();
      reader.onload = function () {
        if (d.screen.querySelector(".covering")) return d.covering.open(reader.result);
        if (!kept) { kept = document.createElement("img"); kept.className = "kept"; kept.alt = ""; d.screen.querySelector(".sheet .problem").before(kept); }
        kept.src = reader.result;
        kept.hidden = false;
      };
      reader.readAsDataURL(file);
    });
    screen.addEventListener("pointerdown", function (event) {
      var e = event.target.closest("[data-drag]");
      skipClick = false;
      if (!e || event.button || drag) return;
      drag = { d: d, deck: e.dataset.drag, e: e, x: event.clientX, y: event.clientY, id: event.pointerId };
      if (event.pointerType !== "mouse") drag.hold = setTimeout(function () { if (drag) lift(); }, 300);
    });
    screen.addEventListener("dragstart", function (event) { event.preventDefault(); });
    screen.addEventListener("contextmenu", function (event) { if (drag) event.preventDefault(); });
    screen.addEventListener("touchmove", function (event) { if (drag && drag.ghost) event.preventDefault(); }, { passive: false });
  }
  function lift() {
    drag.ghost = drag.e.cloneNode(true);
    drag.ghost.className = "ghost deck";
    drag.ghost.removeAttribute("data-act");
    root.appendChild(drag.ghost);
    drag.d.screen.classList.add("dragging");
    follow(drag.x, drag.y);
  }
  function follow(x, y) {
    var all = root.getBoundingClientRect();
    drag.ghost.style.transform = "translate(" + (x - all.left + 10) + "px," + (y - all.top - 16) + "px)";
    var under = document.elementFromPoint(x, y), over = under && drag.d.screen.contains(under) && under.closest("[data-drop]");
    if (drag.over && drag.over !== over) drag.over.classList.remove("over");
    if (over) over.classList.add("over");
    drag.over = over || null;
  }
  function endDrag(drop) {
    if (!drag) return;
    var was = drag;
    clearTimeout(was.hold);
    drag = null;
    if (!was.ghost) return;
    was.ghost.remove();
    was.d.screen.classList.remove("dragging");
    skipClick = true;
    setTimeout(function () { skipClick = false; }, 50);
    var parent = was.over && was.over.dataset.drop, deck = byId(was.d.doc.decks, was.deck);
    if (was.over) was.over.classList.remove("over");
    if (drop && was.over && deck && (deck.parent || "") !== parent) change(was.d, { type: "place", deck: was.deck, parent: parent });
  }
  window.addEventListener("pointermove", function (event) {
    if (!drag || event.pointerId !== drag.id) return;
    var far = Math.abs(event.clientX - drag.x) + Math.abs(event.clientY - drag.y) > 6;
    if (!drag.ghost && far) {
      // A finger that moves before the deck lifts is scrolling.
      if (drag.hold) return endDrag(false);
      lift();
    }
    if (drag.ghost) follow(event.clientX, event.clientY);
  });
  window.addEventListener("pointerup", function () { endDrag(true); });
  window.addEventListener("pointercancel", function () { endDrag(false); });

  // MARK: The tour. "scene" sets things up and "show" plays the feature.

  var touring = false;
  function press(d, name, arg) {
    var found = null;
    d.screen.querySelectorAll("[data-act]").forEach(function (e) { if (e.dataset.act === name && (arg === undefined || e.dataset.arg === String(arg))) found = found || e; });
    if (found && !calm.matches && found.animate) found.animate([{ boxShadow: "0 0 0 0 #f2c14e" }, { boxShadow: "0 0 0 8px #f2c14e00" }], 500);
    return wait(found ? 450 : 0).then(function () { if (touring) act(d, name, arg === undefined ? "" : String(arg), found); return wait(650); });
  }
  function online(d, on) { d.online = on; draw(d); status(); sync(); return wait(900); }

  // Types at the end of the last box, a letter at a time.
  function typeIn(d, text) {
    var boxes = d.screen.querySelectorAll(".sheet label input"), e = boxes[boxes.length - 1];
    return text.split("").reduce(function (before, c) {
      return before.then(function () { if (touring && e.isConnected) { e.value += c; d.box = e; preview(d); } return wait(45); });
    }, Promise.resolve()).then(function () { return wait(500); });
  }

  // Draws a box over a part of the picture, as a finger would.
  function coverPart(d) {
    var top = d.screen.querySelector(".occlusion .picture svg"), r = top && top.getBoundingClientRect(), from = [.05, .15], to = [.27, .25];
    if (!r || !r.width) return wait(300);
    function send(type, k) {
      var p = { clientX: r.left + (from[0] + (to[0] - from[0]) * k) * r.width, clientY: r.top + (from[1] + (to[1] - from[1]) * k) * r.height };
      top.dispatchEvent(new PointerEvent(type, Object.assign({ bubbles: true, cancelable: true, pointerId: -7 }, p)));
    }
    send("pointerdown", 0);
    return [.2, .4, .6, .8, 1].reduce(function (before, k) {
      return before.then(function () { send("pointermove", k); return wait(110); });
    }, Promise.resolve()).then(function () { send("pointerup", 1); return wait(1300); });
  }

  function writeFront(d, text) { d.screen.querySelector('[name="front"]').value = text; return wait(500); }

  var FEATURES = [
    { id: "sync", name: "Sync your own devices", on: "phone",
      text: "Study on the iPhone and watch the Mac and iPad keep up. Your Mac does the syncing, over your home Wi-Fi.",
      anki: "Anki syncs through AnkiWeb, its free online service. lueur doesn't need an account or a server outside your home.",
      scene: function (d) { d.ui = { deck: "bio", closed: {} }; },
      show: function (d) { return [["study"], ["choose", "0-1"], ["show"], ["grade", 4], ["show"], ["grade", 4]]; } },
    { id: "offline", name: "Study away from home", on: "phone",
      text: "Turn the iPhone's Wi-Fi off, keep studying, then come home. The waiting changes sync by themselves.",
      anki: "Anki's apps also work offline and sync later. In lueur, later means when you're back near your Mac.",
      scene: function (d) { d.ui = { deck: "bio", studying: true, closed: {} }; },
      show: function (d) { return [[online, false], ["show"], ["grade", 4], ["show"], ["grade", 4], [online, true]]; } },
    { id: "passage", name: "Passage-based questions", on: "pad",
      text: "Read one passage and answer its questions together, as in the MCAT, ACT and SAT. Rule out choices with ×, then see your score and a suggested grade.",
      anki: "Anki has no built-in card like this. Questions made as separate cards come up apart from each other.",
      scene: function (d) { d.ui = { deck: "pass", studying: true, closed: {} }; },
      show: function (d) { return [["strike", "0-3"], ["choose", "0-0"], ["goto", 1], ["choose", "1-2"], ["goto", 2], ["choose", "2-1"], ["show"]]; } },
    { id: "choice", name: "Multiple choice", on: "phone",
      text: "Pick an answer, see if you were right and why. Add your own with + in a deck.",
      anki: "Anki has no built-in multiple choice card. People add one with a template or an add-on.",
      scene: function (d) { d.ui = { deck: "bio", studying: true, closed: {} }; },
      show: function (d) { return [["strike", "0-0"], ["choose", "0-2"], ["choose", "0-1"], ["show"]]; } },
    { id: "math", name: "Math and chemistry", on: "mac",
      text: "Write LaTeX and see it drawn as you type. Buttons help with fractions, powers and formulas. Try your own with + in a deck.",
      anki: "Anki uses the same notation, so cards with math work in both.",
      scene: function (d) { loadMath(); d.ui = { deck: "phys", closed: {} }; },
      show: function (d) { return [["sheet", "card"], [function () { return wait(300); }], [writeFront, "Balance the reaction"], [typeIn, "$\\ce{2H2 + O2 -> 2H2O}$ and $\\Delta H < 0$"], ["savecard"], ["study"], ["show"]]; } },
    { id: "images", name: "Images", on: "phone",
      text: "Put diagrams, screenshots and photos on any card. Choose one, paste it, or take a photo on an iPhone or iPad. Images sync too.",
      anki: "Anki has images too, and cards with them work in both.",
      scene: function (d) { d.ui = { deck: "bio", studying: true, only: "neuron", closed: {} }; },
      show: function (d) { return [["show"], [function () { return wait(1800); }], ["grade", 4]]; } },
    { id: "occlusion", name: "Image occlusion", on: "mac",
      text: "Drag across parts of a picture to hide them. Each part becomes a card. Draw on the diagram to try it; saving is locked in this demo.",
      anki: "Anki has this too, and lueur uses the same cards. lueur numbers the parts, so you can see which are asked together.",
      scene: function (d) { d.ui = { deck: "bio", studying: true, only: "cell1", closed: {} }; },
      show: function (d) { return [["show"], [function () { return wait(1600); }], ["peek", "cell1"], [function () { return wait(500); }], [coverPart, null], ["locked"]]; } },
    { id: "classes", name: "Classes for your decks", on: "mac",
      text: "Drag Calculus onto Practice exam 1, a class inside MCAT. With a finger, hold the deck until it lifts, then drag. Studying a class studies everything in it.",
      anki: "Anki can put decks inside decks. lueur gives them folders of their own, and makes them easy to fill.",
      scene: function (d) { d.ui = { deck: "calc", closed: {} }; },
      show: function (d) { return [["menu", "deck:calc"], ["place", "exam"], ["open", "mcat"]]; } },
    { id: "colors", name: "Deck colors", on: "mac",
      text: "Pick a color for a deck or a whole class. It shows up on every device.",
      anki: "Anki doesn't color decks.",
      scene: function (d) { d.ui = { deck: "span", sheet: "color:span", closed: {} }; },
      show: function (d) { return [["paint", "pink"], ["paint", "teal"], ["close"]]; } },
    { id: "edit", name: "Edit any card", on: "mac",
      text: "Open a deck, choose a card and change anything on it. Type in the boxes to try it. Saving is locked in this demo.",
      anki: "Anki edits cards from its card browser or while you study. lueur lists a deck's cards as soon as you open it.",
      scene: function (d) { d.ui = { deck: "bio", closed: {} }; },
      show: function (d) { return [["peek", "c1"], [typeIn, " so it can be copied"], ["locked"]]; } },
    { id: "move", name: "Move cards", on: "pad",
      text: "Added a card to the wrong deck? Tick the cards and choose where they belong.",
      anki: "Anki can move cards too, from its card browser. lueur does it right in the deck.",
      scene: function (d) { d.ui = { deck: "bio", picked: [], closed: {} }; },
      show: function (d) { return [["pick", "c1"], ["pick", "c2"], ["menu", "move"], ["moveto", "phys"], ["open", "phys"]]; } },
    { id: "looks", name: "Make it yours", on: "phone",
      text: "Choose light or dark, a highlight color, a background and the card size. Each device keeps its own look, so this one doesn't sync.",
      anki: "Anki has light and dark. Accent and background colors usually need an add-on or card styling.",
      scene: function (d) { d.ui = { deck: "", sheet: "looks", closed: {} }; },
      show: function (d) { return [["tintbg", "lavender"], ["accent", "purple"], ["mode", "dark"], ["close"], ["open", "bio"]]; } },
  ];

  function play() {
    var f = byId(FEATURES, feature);
    begin(f.id);
    touring = true;
    $(".switch").scrollIntoView({ block: "start", behavior: calm.matches ? "auto" : "smooth" });
    controls();
    var now = turn, d = devices[f.on], steps = f.show(d);
    steps.reduce(function (before, s) {
      return before.then(function () {
        if (!touring || now !== turn) return;
        return typeof s[0] === "function" ? s[0](d, s[1]) : press(d, s[0], s[1]);
      });
    }, wait(500)).then(function () { if (now === turn) { touring = false; controls(); } });
  }

  function begin(id) {
    var f = byId(FEATURES, id);
    touring = false;
    start();
    feature = id;
    focus = f.on;
    f.scene(devices[f.on]);
    ORDER.forEach(function (x) { draw(devices[x]); });
    controls();
    arrange();
    status();
  }

  // MARK: Around the devices

  var ABOUT = {
    mac: "The Mac runs the sync hub, even when lueur is closed. It has menus and shortcuts too: Space shows the answer, and 1 to 4 grade it.",
    phone: "The iPhone shows one screen at a time: your decks, then a deck's cards, then studying.",
    pad: "The iPad keeps your decks beside the cards, like the Mac, and everything works by touch.",
  };
  var $ = function (s) { return root.querySelector(s); };

  function say(text) { $(".said").textContent = text; }

  function status() {
    ORDER.forEach(function (id) {
      var d = devices[id], n = d.queue.length, text;
      if (d.syncing) text = "Syncing…";
      else if (!d.online) text = id === "mac" ? "Asleep" : "Away" + (n ? ", " + n + (n === 1 ? " change" : " changes") + " waiting" : "");
      else if (!linked(d)) text = "Waiting for the Mac" + (n ? ", " + n + (n === 1 ? " change" : " changes") : "");
      else text = "Up to date";
      d.label.textContent = text;
      d.figure.classList.toggle("away", !d.online);
      d.figure.classList.toggle("busy", d.syncing);
      d.toggle.checked = d.online;
    });
  }

  function controls() {
    root.querySelectorAll("[data-device]").forEach(function (b) { b.setAttribute("aria-pressed", b.dataset.device === focus); });
    root.querySelectorAll("[data-feature]").forEach(function (b) { b.setAttribute("aria-pressed", b.dataset.feature === feature); });
    var f = byId(FEATURES, feature);
    $(".f-name").textContent = f.name;
    $(".f-text").textContent = f.text;
    $(".f-anki").textContent = f.anki;
    $(".about").textContent = ABOUT[focus];
    $(".play").textContent = touring ? "Playing…" : "Show me";
    $(".play").disabled = touring;
  }

  function choose(id) {
    touring = false;
    focus = id;
    ORDER.forEach(function (x) { draw(devices[x]); });
    controls();
    arrange();
  }

  // Real sizes, shrunk to fit. The two devices beside the chosen one are small and only for looking at.
  function arrange() {
    var stage = $(".stage"), all = stage.clientWidth, narrow = all < 760;
    var room = narrow ? all : all - 250, fit = Math.max(620, Math.min(room, 880));
    var sizes = { mac: [fit, 540], pad: [Math.min(fit, 780), 560], phone: [320, 620] };
    ORDER.forEach(function (id) {
      var d = devices[id], big = id === focus, size = sizes[id];
      var scale = big ? Math.min(1, room / size[0]) : Math.min((narrow ? all / 2 - 14 : 220) / size[0], (narrow ? 150 : 215) / size[1]);
      d.figure.className = d.figure.className.replace(/ ?\b(big|small)\b/g, "") + (big ? " big" : " small");
      d.frame.style.width = size[0] * scale + "px";
      d.frame.style.height = size[1] * scale + "px";
      d.body.style.width = size[0] + "px";
      d.body.style.height = size[1] + "px";
      d.body.style.transform = "scale(" + scale + ")";
      d.body.inert = !big;
      d.swap.hidden = big;
    });
  }

  function build() {
    root.innerHTML =
      '<div class="tour"><div class="features" role="group" aria-label="Features">' + FEATURES.map(function (f) {
        return '<button type="button" data-feature="' + f.id + '">' + f.name + "</button>";
      }).join("") + '</div><div class="told"><h3 class="f-name"></h3><p class="f-text"></p></div><p class="vs"><b>In Anki</b><br><span class="f-anki"></span></p>' +
      '<div class="run"><button type="button" class="play"></button><button type="button" class="again">Start over</button></div></div>' +
      '<div class="switch" role="group" aria-label="Device">' + ORDER.map(function (id) { return '<button type="button" data-device="' + id + '">' + NAMES[id] + "</button>"; }).join("") + "</div>" +
      '<p class="about"></p>' +
      '<div class="stage">' + ORDER.map(function (id) {
        return '<figure class="device ' + id + '" data-id="' + id + '"><div class="frame"><div class="body"><div class="screen" tabindex="-1"></div></div>' +
          '<button type="button" class="swap" data-device="' + id + '" aria-label="Use the ' + NAMES[id] + '"></button></div>' +
          "<figcaption><b>" + NAMES[id] + '</b><span class="state"></span><label><input type="checkbox" checked data-online="' + id + '">' + (id === "mac" ? "Awake" : "On home Wi-Fi") + "</label></figcaption></figure>";
      }).join("") + "</div>" +
      '<p class="said" aria-live="polite"></p>';
    ORDER.forEach(function (id) {
      var d = devices[id], figure = root.querySelector('figure[data-id="' + id + '"]');
      d.figure = figure;
      ["frame", "body", "screen", "swap"].forEach(function (c) { d[c] = figure.querySelector("." + c); });
      d.label = figure.querySelector(".state");
      d.toggle = figure.querySelector("input");
      listen(d);
    });
    root.addEventListener("click", function (event) {
      var b = event.target.closest("[data-device],[data-feature],.play,.again");
      if (!b) return;
      say("");
      if (b.dataset.device) choose(b.dataset.device);
      else if (b.dataset.feature) begin(b.dataset.feature);
      else if (b.classList.contains("play")) play();
      else begin(feature);
    });
    root.addEventListener("change", function (event) {
      var id = event.target.dataset.online;
      if (id) { touring = false; controls(); online(devices[id], event.target.checked); }
    });
    // Taking over stops the tour.
    root.addEventListener("pointerdown", function (event) {
      if (touring && event.isTrusted && event.target.closest(".screen")) { touring = false; controls(); }
    }, true);
    window.addEventListener("resize", arrange);
  }

  start();
  build();
  begin("sync");
})();
