(function () {
  function refresh(name, endpoint) {
    var count = document.querySelector("[data-" + name + "-count]");
    if (!count) return;
    var date = document.querySelector("[data-" + name + "-date]");
    fetch("https://junk.sitekings.net/v1/public/" + endpoint)
      .then(function (response) {
        if (response.ok) return response.json();
      })
      .then(function (data) {
        if (!data || !Number.isSafeInteger(data.count) || data.count < 0) return;
        count.textContent = data.count.toLocaleString("en-US");
        if (date) date.hidden = true;
      })
      .catch(function () {
        // Keep each dated figure or unavailable label until its own request succeeds.
      });
  }

  refresh("screening", "screening-count");
  refresh("confirmed", "confirmed-count");
  refresh("community", "feed-status");
})();
