// Pass only the campaign labels validated by the existing PC360 attribution helper.
(() => {
  const {pc360_source, ...tags} = globalThis.pc360Campaign?.metadata() || {};
  if (!pc360_source) return;
  for (const link of document.querySelectorAll('a[href^="/software.html"],a[href^="/software-terms.html"]')) {
    const url = new URL(link.href);
    if (url.origin !== location.origin || url.searchParams.has('ref')) continue;
    url.searchParams.set('ref', pc360_source);
    for (const [key, value] of Object.entries(tags)) url.searchParams.set(key, value);
    link.href = url.href;
  }
})();
