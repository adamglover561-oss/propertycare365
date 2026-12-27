// Carry only the known channel, the route and a valid unit count.
(() => {
  const field = document.querySelector('#units, #bulk-count');
  const links = [...document.querySelectorAll('a[data-portfolio]')];
  const update = () => {
    const n = field?.value?.trim();
    const channel = globalThis.pc360Campaign?.metadata()?.pc360_source;
    for (const link of links) {
      const url = new URL(link.href);
      if (channel) url.searchParams.set('ref',channel);
      if (/^[1-9]\d{2,6}$/.test(n)) url.searchParams.set('units',n);
      else url.searchParams.delete('units');
      if (link.href !== url.href) link.href = url.href;
    }
  };
  field?.addEventListener('input',update);
  field?.addEventListener('change',update);
  for (const link of links) link.addEventListener('click',update);
  window.addEventListener('pageshow',update);
  update();
})();
