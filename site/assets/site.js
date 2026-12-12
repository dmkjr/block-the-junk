(function () {
  var count = document.querySelector("[data-screening-count]");
  var date = document.querySelector("[data-screening-date]");
  if (!count || !date) return;

  fetch("https://junk.sitekings.net/v1/public/screening-count")
    .then(function (response) {
      if (response.ok) return response.json();
    })
    .then(function (data) {
      if (!data || !Number.isSafeInteger(data.count) || data.count < 0) return;
      count.textContent = data.count.toLocaleString("en-US");
      date.hidden = true;
    })
    .catch(function () {
      // Keep the dated count visible when the live feed is unavailable.
    });
})();
