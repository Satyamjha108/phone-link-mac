/* Apply saved or system color scheme before first paint without inline script */
try {
  const saved = window.localStorage.getItem("plm-color-scheme");
  if (saved === "light" || saved === "dark") {
    document.documentElement.dataset.theme = saved;
    const meta = document.querySelector('meta[name="color-scheme"]');
    if (meta) meta.setAttribute("content", saved);
  }
} catch {
  // Ignore storage access errors in private browsing modes
}
