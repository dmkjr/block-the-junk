const form = document.querySelector("#phone-search");
const input = document.querySelector("#phone-query");
const status = document.querySelector("#search-status");
const results = document.querySelector("#number-results");
const region = document.querySelector("#result-region");
let activeSearch;

form.addEventListener("submit", async (event) => {
  event.preventDefault();
  activeSearch?.abort();
  const controller = new AbortController();
  activeSearch = controller;
  results.replaceChildren();
  region.hidden = true;
  status.textContent = "Searching…";
  const endpoint = new URL(form.action);
  endpoint.searchParams.set("q", input.value.trim());
  const timeout = setTimeout(() => controller.abort(), 6000);

  try {
    const response = await fetch(endpoint, { signal: controller.signal, credentials: "omit" });
    if (response.status === 400) {
      if (activeSearch === controller) status.textContent = "Enter a US number or at least its first three digits.";
      return;
    }
    if (!response.ok) throw new Error("Directory unavailable");
    const data = await response.json();
    if (activeSearch !== controller) return;
    const { results: entries, truncated } = data;
    if (!entries.length) {
      status.textContent = "No matching numbers in the published directory.";
      return;
    }
    for (const entry of entries) {
      const row = results.insertRow();
      row.insertCell().textContent = entry.address;
      row.insertCell().textContent = entry.reports.toLocaleString();
      row.insertCell().textContent = entry.distinct_reporters.toLocaleString();
    }
    region.hidden = false;
    status.textContent = truncated
      ? "Showing the first 25 results. Enter more digits to narrow your search."
      : entries.length === 1 ? "1 matching number." : entries.length + " matching numbers.";
  } catch {
    if (activeSearch === controller) status.textContent = "Search is temporarily unavailable. Try again.";
  } finally {
    clearTimeout(timeout);
  }
});
