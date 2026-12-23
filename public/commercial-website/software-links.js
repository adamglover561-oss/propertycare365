// Preserve only a valid unit count and the existing approved campaign labels.
// This deferred script runs after the calculator has installed its input handlers.
(() => {
  const {pc360_source, ...tags} = globalThis.pc360Campaign?.metadata() || {};
  const pricing = location.pathname === '/software.html';
  const terms = location.pathname === '/software-terms.html';
  const units = pricing ? document.getElementById('units') : null;
  const incoming = new URLSearchParams(location.search).getAll('units');
  const links = [...document.querySelectorAll('a[href^="/software.html"],a[href^="/software-terms.html"]')];

  function syncLinks() {
    const count = units ? units.value.trim() : terms && incoming.length === 1 ? incoming[0] : '';
    for (const link of links) {
      const url = new URL(link.href);
      if (url.origin !== location.origin) continue;
      const toPrice = url.pathname === '/software.html';
      const toTerms = url.pathname === '/software-terms.html';
      if (!toPrice && !toTerms) continue;
      if (pc360_source && !url.searchParams.has('ref')) {
        url.searchParams.set('ref', pc360_source);
        for (const [key, value] of Object.entries(tags)) url.searchParams.set(key, value);
      }
      if ((pricing && toTerms) || (terms && toPrice)) {
        if (/^(?:[1-9][0-9]?|100)$/.test(count)) url.searchParams.set('units', count);
        else url.searchParams.delete('units');
      }
      if (url.href !== link.href) link.href = url.href;
    }
  }
  if (units) {
    for (const event of ['input','change']) units.addEventListener(event, syncLinks);
    for (const id of ['minus','plus']) document.getElementById(id)?.addEventListener('click', syncLinks);
    window.addEventListener('pageshow', syncLinks);
  }
  syncLinks();
})();
