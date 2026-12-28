// Runs both the passage card and the multiple choice card, which is one
// question without a passage or the buttons for moving between questions.
(function () {
  "use strict";

  function el(tag, cls, html) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (html !== undefined) e.innerHTML = html;
    return e;
  }

  var root = document.getElementById("mcat");
  if (!root) return;
  var $ = function (s) { return root.querySelector(s); };
  var single = root.classList.contains("single");
  var reviewing = root.dataset.mode === "review";
  var questions = Array.prototype.map
    .call(root.querySelectorAll(".mcat-src > div"), function (d) { return d.innerHTML.trim(); })
    .filter(Boolean)
    .map(mcatParseQuestion);

  // Picks are kept on the window because Anki swaps the card's contents in
  // place when the answer is shown. The key stops them leaking between cards.
  var key = single ? $(".mcat-src").innerHTML
    : $(".mcat-title").textContent + "|" + $(".mcat-text").textContent.length + "|" +
      $(".mcat-text").textContent.slice(0, 200);
  $(".mcat-src").remove();
  var state = window.__mcatState;
  if (!reviewing || !state || state.key !== key) {
    state = { key: key, picks: {}, struck: {}, at: 0 };
    window.__mcatState = state;
  }

  var list = $(".mcat-questions");
  var nav = $(".mcat-nav");

  questions.forEach(function (q, i) {
    var item = el("article", "mcat-q");
    if (!single) item.appendChild(el("div", "mcat-num", "Question " + (i + 1) + " of " + questions.length));
    item.appendChild(el("div", "mcat-stem", q.stem.join("<br>")));
    q.choices.forEach(function (c) {
      var row = el("div", "mcat-row");
      row.dataset.letter = c.letter;
      var pick = el("button", "mcat-choice");
      pick.type = "button";
      pick.appendChild(el("span", "mcat-letter", c.letter));
      pick.appendChild(el("span", "mcat-label", c.html));
      row.appendChild(pick);
      if (reviewing) {
        pick.disabled = true;
      } else {
        pick.addEventListener("click", function () {
          state.picks[i] = c.letter;
          delete state.struck[i + c.letter];
          paint();
        });
        var strike = el("button", "mcat-strike", "&times;");
        strike.type = "button";
        strike.setAttribute("aria-label", "Rule out " + c.letter);
        strike.addEventListener("click", function () {
          var k = i + c.letter;
          if (state.struck[k]) delete state.struck[k];
          else {
            state.struck[k] = true;
            if (state.picks[i] === c.letter) delete state.picks[i];
          }
          paint();
        });
        row.appendChild(strike);
      }
      item.appendChild(row);
    });
    if (reviewing) {
      var verdict = !q.answer ? "No answer is marked for this question."
        : !state.picks[i] ? "Not answered. Correct answer: " + q.answer
        : state.picks[i] === q.answer ? "Correct"
        : "You chose " + state.picks[i] + ". Correct answer: " + q.answer;
      item.appendChild(el("div", "mcat-verdict", verdict));
      if (q.explanation.length) item.appendChild(el("div", "mcat-why", q.explanation.join("<br>")));
    }
    list.appendChild(item);

    if (single) return;
    var dot = el("button", "mcat-dot", String(i + 1));
    dot.type = "button";
    dot.addEventListener("click", function () { go(i); });
    nav.appendChild(dot);
  });

  function go(i) {
    state.at = Math.max(0, Math.min(questions.length - 1, i));
    paint();
    if (reviewing) list.children[state.at].scrollIntoView({ block: "start" });
    else $(".mcat-panel").scrollTop = 0;
  }

  function paint() {
    questions.forEach(function (q, i) {
      var item = list.children[i];
      item.hidden = !reviewing && i !== state.at;
      if (!single) {
        var dot = nav.children[i];
        dot.classList.toggle("at", !reviewing && i === state.at);
        dot.classList.toggle("done", !reviewing && !!state.picks[i]);
        if (reviewing && q.answer) dot.classList.add(state.picks[i] === q.answer ? "right" : "wrong");
      }
      Array.prototype.forEach.call(item.querySelectorAll(".mcat-row"), function (row) {
        var l = row.dataset.letter;
        row.classList.toggle("picked", state.picks[i] === l);
        row.classList.toggle("struck", !!state.struck[i + l]);
        if (reviewing) {
          row.classList.toggle("right", q.answer === l);
          row.classList.toggle("wrong", !!q.answer && state.picks[i] === l && q.answer !== l);
        }
      });
    });
    if (single) return;
    $(".mcat-prev").disabled = state.at === 0;
    $(".mcat-next").disabled = state.at >= questions.length - 1;
  }

  if (!single) {
    $(".mcat-prev").addEventListener("click", function () { go(state.at - 1); });
    $(".mcat-next").addEventListener("click", function () { go(state.at + 1); });
    $(".mcat-grow").addEventListener("click", function () {
      var big = root.classList.toggle("big");
      this.textContent = big ? "Shrink" : "Expand";
    });
  }

  if (reviewing) {
    if (!single) $(".mcat-step").hidden = true;
    var marked = questions.filter(function (q) { return q.answer; }).length;
    var right = questions.filter(function (q, i) { return q.answer && state.picks[i] === q.answer; }).length;
    var ratio = marked ? right / marked : 0;
    var grade = ratio === 1 ? "Good" : ratio >= 0.6 ? "Hard" : "Again";
    var score = $(".mcat-score");
    score.hidden = !marked;
    score.textContent = (single ? "" : right + " of " + marked + " correct. ") + "Suggested grade: " + grade;
  }
  paint();
})();
