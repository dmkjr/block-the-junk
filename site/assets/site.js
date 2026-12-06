(function () {
  var screeningCount = document.querySelector("[data-screening-count]");
  if (screeningCount) {
    fetch("https://junk.sitekings.net/v1/public/screening-count")
      .then(function (response) {
        if (response.ok) return response.json();
      })
      .then(function (data) {
        if (!data || !Number.isSafeInteger(data.count) || data.count < 0) return;
        screeningCount.textContent = data.count.toLocaleString("en-US");
        document.querySelector("[data-screening-date]").hidden = true;
      })
      .catch(function () {
        // Keep the dated count in the page when the live feed is unavailable.
      });
  }

  var reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  if (reduce) return;

  function write(el, step, extra) {
    if (!el || el.dataset.chalk === "1") return 0;
    var text = el.textContent;
    var label = text.replace(/\s+/g, " ").trim();
    if (!label) return 0;
    el.dataset.chalk = "1";
    el.setAttribute("aria-label", label);
    var ink = document.createElement("span");
    ink.className = "chalk-ink";
    ink.setAttribute("aria-hidden", "true");
    var i = 0;
    text.split(/(\s+)/).forEach(function (part) {
      if (!part) return;
      if (/^\s+$/.test(part)) {
        ink.appendChild(document.createTextNode(part));
        return;
      }
      var word = document.createElement("span");
      word.className = "chalk-word";
      Array.from(part).forEach(function (ch) {
        var glyph = document.createElement("span");
        var gap = step * (0.55 + Math.random() * 0.85);
        i += gap;
        glyph.className = "chalk-ch";
        glyph.dataset.t = String(Math.round(extra + i));
        glyph.style.animationDelay = glyph.dataset.t + "ms";
        glyph.style.animationDuration = Math.round(190 + Math.random() * 160) + "ms";
        glyph.style.setProperty("--press", (0.7 + Math.random() * 0.3).toFixed(2));
        glyph.style.setProperty("--tilt", ((Math.random() * 5.4) - 2.7).toFixed(2) + "deg");
        glyph.textContent = ch;
        word.appendChild(glyph);
      });
      ink.appendChild(word);
    });
    el.textContent = "";
    el.classList.add("chalk-write");
    el.appendChild(ink);

    var total = extra + i + 340;
    if (i > 0 && (el.tagName === "H1" || el.tagName === "H2")) trackNib(el, ink, step, extra, total);

    var line = el.nextElementSibling;
    if (line && line.classList.contains("chalk-line")) {
      line.querySelectorAll("path").forEach(function (path) {
        path.style.animation = "none";
        path.style.animationDelay = total + "ms";
        path.getBoundingClientRect();
        path.style.animation = "";
      });
    }
    return total;
  }

  function trackNib(el, ink, step, extra, total) {
    var nib = document.createElement("span");
    nib.className = "chalk-nib";
    nib.setAttribute("aria-hidden", "true");
    el.appendChild(nib);
    var chars = ink.querySelectorAll(".chalk-ch");
    var start = performance.now();
    function frame(now) {
      var elapsed = now - start;
      var idx = 0;
      for (var n = 0; n < chars.length; n++) {
        if (elapsed + 30 >= Number(chars[n].dataset.t)) idx = n;
      }
      var ch = chars[idx];
      var er = el.getBoundingClientRect();
      var cr = ch.getBoundingClientRect();
      nib.style.left = (cr.right - er.left - 2) + "px";
      nib.style.top = (cr.bottom - er.top - 9) + "px";
      if (elapsed >= extra) nib.classList.add("on");
      if (elapsed < total) requestAnimationFrame(frame);
      else nib.classList.add("done");
    }
    requestAnimationFrame(frame);
  }

  function replayDraw(section) {
    section.querySelectorAll(".icon path").forEach(function (path) {
      path.style.animation = "none";
      path.getBoundingClientRect();
      path.style.animation = "";
    });
  }

  function arm(section) {
    var heads = section.querySelectorAll("h2");
    heads.forEach(function (el, idx) { write(el, 66, idx * 300); });
    var after = heads.length ? 500 : 0;
    section.querySelectorAll("h3").forEach(function (el, idx) {
      write(el, 52, after + idx * 260);
    });
    replayDraw(section);
  }

  document.querySelectorAll("main h1").forEach(function (el) { write(el, 96, 150); });
  document.querySelectorAll(".num.phrase").forEach(function (el) { write(el, 82, 200); });

  var nodes = document.querySelectorAll(".reveal");
  if ("IntersectionObserver" in window) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (!entry.isIntersecting) return;
        entry.target.classList.add("in");
        arm(entry.target);
        io.unobserve(entry.target);
      });
    }, { threshold: 0.2 });
    nodes.forEach(function (node) { io.observe(node); });
  } else {
    nodes.forEach(function (node) {
      node.classList.add("in");
      arm(node);
    });
  }

  document.querySelectorAll("[data-count]").forEach(function (el) {
    var target = Number(el.getAttribute("data-count"));
    if (!Number.isFinite(target)) return;
    var shown = document.createElement("span");
    shown.className = "count-val";
    shown.textContent = "0";
    var nib = document.createElement("span");
    nib.className = "chalk-nib count-nib on";
    nib.setAttribute("aria-hidden", "true");
    el.textContent = "";
    el.classList.add("chalk-write");
    el.appendChild(shown);
    el.appendChild(nib);
    var start = performance.now();
    var duration = 2400;
    function tick(now) {
      var t = Math.min(1, (now - start) / duration);
      var eased = t * t * (3 - 2 * t);
      shown.textContent = Math.round(target * eased).toLocaleString("en-US");
      nib.style.left = (eased * Math.max(28, shown.offsetWidth - 6)) + "px";
      if (t < 1) requestAnimationFrame(tick);
      else nib.classList.add("done");
    }
    requestAnimationFrame(tick);
  });
})();
