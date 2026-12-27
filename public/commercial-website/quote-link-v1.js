// A portable copy of the calculator selections and public source labels. The receiving calculator
// validates each field and prices the selection again at its current rates.
(() => {
  const copy = document.getElementById('copy-restore');
  const checkout = document.getElementById('continue-estimate');
  const result = document.getElementById('restore-result');
  const manual = document.getElementById('restore-manual');
  let revision = 0;
  function refreshLink() {
    revision++;
    copy.disabled = checkout.disabled;
    manual.value = '';
    manual.hidden = true;
    result.textContent = '';
  }
  new MutationObserver(refreshLink).observe(checkout, {attributes:true, attributeFilter:['disabled']});
  refreshLink();
  copy.addEventListener('click', async () => {
    if (checkout.disabled || !latestEstimate) return;
    const version = revision;
    const target = new URL('/pricing.html', location.origin);
    // Keep recognised public labels only. Never copy the original query,
    // click identifiers, partner details, arbitrary text or contact data.
    const campaign = globalThis.pc360Campaign?.metadata?.() || {};
    const source = campaign.pc360_source;
    const incoming = new URLSearchParams(location.search);
    const approved = {
      utm_source: ['youtube','tiktok','print','qr_print','google','google_ads'],
      utm_medium: ['organic','qr','paid_video','cpc','ppc','paid_search','paid'],
      utm_campaign: ['profile','pc360_cornwall_test','engineer_jobs_10'],
      utm_content: ['channel_link','bio_link']
    };
    const explicit = incoming.get('ref') === source ||
      (!incoming.has('ref') && approved.utm_source.includes(campaign.utm_source));
    if (explicit && ['youtube','tiktok','qr_print','google_ads'].includes(source)) {
      target.searchParams.set('ref', source);
      for (const [key, values] of Object.entries(approved)) {
        if (values.includes(campaign[key])) target.searchParams.set(key, campaign[key]);
      }
    }
    target.hash = new URLSearchParams({estimate: JSON.stringify(estimatePayload(latestEstimate))}).toString();
    try {
      await navigator.clipboard.writeText(target.href);
      if (version === revision) result.textContent = 'Link copied. Save it in a note before continuing.';
    } catch {
      if (version !== revision) return;
      manual.hidden = false;
      manual.value = target.href;
      manual.focus();
      manual.select();
      result.textContent = 'Copy the selected link and keep it in a note.';
    }
  });
})();
