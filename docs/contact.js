// The "email me" pop-up. Where messages go is set on this script's tag.
(function () {
  "use strict";
  var to = document.currentScript.dataset;
  var box = document.createElement("dialog");
  box.className = "contact";
  box.setAttribute("aria-labelledby", "contact-title");
  box.innerHTML =
    '<form novalidate><h2 id="contact-title">Send me a message</h2>' +
    '<div class="names"><label>First name<input name="first" autocomplete="given-name" maxlength="80" required></label>' +
    '<label>Last name <span>(optional)</span><input name="last" autocomplete="family-name" maxlength="80"></label></div>' +
    '<label>Email<input name="email" type="email" autocomplete="email" maxlength="200" required></label>' +
    '<label>Subject <span>(optional)</span><input name="subject" maxlength="150"></label>' +
    '<label>Message<textarea name="message" rows="6" maxlength="5000" required></textarea></label>' +
    '<p class="told" role="alert"></p>' +
    '<div class="buttons"><button type="button" class="cancel">Cancel</button><button type="submit" class="cta">Send</button></div></form>';
  document.body.append(box);

  var form = box.querySelector("form"), note = box.querySelector(".told"), send = box.querySelector("[type=submit]");
  var ASK = { first: "Add your first name.", email: "Add your email address, like name@example.com.", message: "Write a message." };

  document.querySelectorAll("[data-contact]").forEach(function (b) {
    b.addEventListener("click", function () { tell(""); box.showModal(); form.first.focus(); });
  });
  // What was typed stays, in case it was closed by accident.
  box.querySelector(".cancel").addEventListener("click", function () { box.close(); });

  function tell(text, good) { note.textContent = text; note.classList.toggle("good", !!good); }

  form.addEventListener("input", function (e) { e.target.removeAttribute("aria-invalid"); tell(""); });
  form.addEventListener("submit", function (e) {
    e.preventDefault();
    var wrong = Object.keys(ASK).filter(function (n) {
      var f = form.elements[n], bad = !f.value.trim() || !f.validity.valid;
      if (bad) f.setAttribute("aria-invalid", "true"); else f.removeAttribute("aria-invalid");
      return bad;
    });
    if (wrong.length) { tell(ASK[wrong[0]]); form.elements[wrong[0]].focus(); return; }
    var v = function (n) { return form.elements[n].value.trim(); };
    var subject = v("subject") || "An idea for lueur";
    var name = (v("first") + " " + v("last")).trim();
    if (to.service) return post(name, subject, v);
    if (!to.email) return tell("Sending isn't set up yet.");
    var mail = document.createElement("a");
    mail.href = "mailto:" + to.email + "?subject=" + encodeURIComponent(subject) +
      "&body=" + encodeURIComponent(v("message") + "\n\n" + name + "\n" + v("email"));
    box.append(mail);
    mail.click();
    mail.remove();
    tell("Your email app should open with the message. Press send there.", true);
  });

  function post(name, subject, v) {
    send.disabled = true;
    tell("Sending…", true);
    fetch(to.service, {
      method: "POST", headers: { "Content-Type": "application/json", Accept: "application/json" },
      body: JSON.stringify({ name: name, email: v("email"), subject: subject, message: v("message") }),
    }).then(function (r) {
      if (!r.ok) throw new Error(r.status);
      form.reset();
      tell("Sent. Thank you!", true);
    }).catch(function () { tell("That didn't go through. Your message is still here, so please try again."); })
      .then(function () { send.disabled = false; });
  }
})();
