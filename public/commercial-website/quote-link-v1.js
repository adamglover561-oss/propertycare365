// A portable copy of the calculator selections only. The receiving calculator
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
