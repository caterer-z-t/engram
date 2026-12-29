// The three-line button that opens a page's contents list on narrow screens.
// Without this script, the guide's list stays at the top of the page.
(function () {
  "use strict";
  var list = document.querySelector(".contents"), top = document.querySelector(".top"), page = document.documentElement;
  var b = document.createElement("button");
  b.type = "button";
  b.className = "lines";
  b.setAttribute("aria-label", "Contents");
  b.setAttribute("aria-controls", list.id = "contents");
  b.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.200" stroke-linecap="round" aria-hidden="true"><path d="M4 6.500h16M4 12h16M4 17.500h16"/></svg>';
  top.querySelector("nav").prepend(b);
  page.classList.add("has-lines");

  function show(on) {
    page.style.setProperty("--top", top.offsetHeight + "px");
    page.classList.toggle("contents-open", on);
    b.setAttribute("aria-expanded", on);
  }
  function open() { return page.classList.contains("contents-open"); }
  show(false);
  b.addEventListener("click", function () { page.classList.add("contents-moves"); show(!open()); });
  document.addEventListener("click", function (e) {
    if (open() && !b.contains(e.target) && (e.target.closest(".contents a") || !list.contains(e.target))) show(false);
  });
  document.addEventListener("keydown", function (e) {
    if (e.key === "Escape" && open()) { show(false); b.focus(); }
  });
  window.addEventListener("resize", function () { show(false); });
})();
