/**
 * Minimal theme toggle controller for legal pages (privacy.html, terms.html).
 */
const THEME_KEY = "plm-color-scheme";
const btn = document.getElementById("theme-toggle");
const schemeMeta = document.querySelector('meta[name="color-scheme"]');

function currentTheme() {
  if (document.documentElement.dataset.theme) {
    return document.documentElement.dataset.theme;
  }
  return window.matchMedia("(prefers-color-scheme: light)").matches ? "light" : "dark";
}

function syncLabel() {
  if (!btn) return;
  const mode = currentTheme();
  btn.textContent = mode === "dark" ? "Paper" : "Dark";
  btn.setAttribute(
    "aria-label",
    mode === "dark" ? "Switch to paper light theme" : "Switch to darkroom theme"
  );
}

syncLabel();
if (btn) {
  btn.addEventListener("click", () => {
    const next = currentTheme() === "dark" ? "light" : "dark";
    document.documentElement.dataset.theme = next;
    if (schemeMeta) schemeMeta.setAttribute("content", next);
    try {
      window.localStorage.setItem(THEME_KEY, next);
    } catch {
      // Ignore storage errors
    }
    syncLabel();
  });
}
