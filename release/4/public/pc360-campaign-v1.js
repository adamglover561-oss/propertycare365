// Identical static asset in each of the three independent publish roots.
(() => {
  'use strict';
  const q = new URLSearchParams(location.search);
  const one = key => q.getAll(key).length === 1 ? q.get(key).trim() : '';
  const slug = value => /^[a-z0-9_-]{1,80}$/i.test(value) ? value.toLowerCase() : '';
  const ref = slug(one('ref'));
  const utm = slug(one('utm_source'));
  const medium = slug(one('utm_medium'));
  const channels = new Map([
    ['tiktok','tiktok'], ['tik_tok','tiktok'], ['youtube','youtube'], ['yt','youtube'],
    ['google_ads','google_ads'], ['googleads','google_ads'], ['google-ads','google_ads'],
    ['qr_print','qr_print'], ['printed_qr','qr_print'], ['print_qr','qr_print'],
    ['qr','qr_print']
  ]);
  const google = ['gclid','gbraid','wbraid'].some(k => !!one(k));
  const googlePaid = utm === 'google' && (google || ['cpc','ppc','paid','paid_search'].includes(medium));
  const print = utm === 'print' && ['qr','qr_code'].includes(medium);
  const fromUtm = channels.get(utm) || (googlePaid ? 'google_ads' : print ? 'qr_print' : '');
  const click = !!one('ttclid') === google ? '' : google ? 'google_ads' : 'tiktok';
  const ambiguous = ['ref','utm_source','utm_medium'].some(k => q.getAll(k).length > 1);
  const source = ambiguous ? '' : channels.get(ref) || fromUtm || (!q.has('utm_source') && click) || '';
  const tags = {};
  if (source) {
    tags.ref = source;
    if (fromUtm === source) tags.utm_source = utm;
    if (medium) tags.utm_medium = medium;
    for (const key of ['utm_campaign','utm_content','utm_id','utm_term']) {
      const value = one(key);
      if (/^[a-z0-9][a-z0-9 ._-]{0,79}$/i.test(value)) tags[key] = value;
    }
  }
  // Existing partner introductions stay on Domestic, separate from ad attribution.
  const partnerRef = !ambiguous && ref && !channels.has(ref) ? ref : '';
  const name = partnerRef ? one('partner').replace(/[\u0000-\u001f\u007f]/g,'').slice(0,120) : '';
  const domestic = new Set(['/truro-boiler-care/','/newquay-boiler-care/','/st-austell-boiler-care/','/','/app/','/join/','/partner/','/holiday-home-maintenance-cornwall/',
    '/lpg-boiler-service-plans-cornwall/','/oil-boiler-service-plans-cornwall/','/sunamp-repairs-cornwall/']);
  const web = new Set(['/','/pricing.html','/terms.html','/software.html']);
  function decorate(url) {
    const home = url.origin === 'https://propertycare360.co.uk' && domestic.has(url.pathname);
    const site = url.origin === 'https://commercial.propertycare360.co.uk' && web.has(url.pathname);
    const portal = url.origin === 'https://propertycare360-commercial.onrender.com' &&
      url.pathname === '/' && url.searchParams.get('customer') === '1' && !url.searchParams.has('guestReports');
    if (!(home || site || portal) || url.username || url.password || url.searchParams.has('ref')) return url;
    for (const [key,value] of Object.entries(tags)) url.searchParams.set(key,value);
    if (home && partnerRef) {
      url.searchParams.set('ref',partnerRef);
      if (name) url.searchParams.set('partner',name);
      if (source && !tags.utm_source) url.searchParams.set('utm_source',source);
    }
    return url;
  }
  function metadata() {
    if (!source) return {};
    const {ref: channel, ...labels} = tags;
    return {pc360_source:channel, ...labels};
  }
  function partner() {
    return {partner_ref: partnerRef || source, partner_name:name, partner_first_url:''};
  }
  globalThis.pc360Campaign = Object.freeze({decorate,metadata,partner});
  function links() {
    if (!source && !partnerRef) return;
    for (const link of document.querySelectorAll('a[href]')) {
      if (typeof link.href !== 'string' || link.getAttribute('href').startsWith('#')) continue;
      const url = new URL(link.href);
      if (decorate(url).href !== link.href) link.href = url.href;
    }
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded',links,{once:true});
  else links();
})();
