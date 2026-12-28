// Only the Android release workflow opts in. Do not edit the shared web page.
function replaceOnce(html, marker, replacement) {
  if (html.split(marker).length !== 2) throw Error('Review Android template marker: ' + marker);
  return html.replace(marker, () => replacement);
}
export function prepareAndroid(html) {
  const card = '<div id="authView" class="auth card">';
  if (html.includes('class="pc-services"')) throw Error('Review the existing service switcher');
  html = replaceOnce(html, '</head>', `<style>
    .pc-services{display:grid;grid-template-columns:1fr 2fr;gap:4px;margin-bottom:18px;padding:4px;border:1px solid #b9d3ce;border-radius:14px;background:#edf5f3}
    .pc-services span{display:flex;align-items:center;justify-content:center;text-align:center;border-radius:10px;font-size:14px;font-weight:700;line-height:1.2;min-height:46px;padding:6px 3px;color:#36534f}
    .pc-services [aria-current]{background:#142e40;color:white}
    #authView{margin-top:22px}
  </style></head>`);
  html = replaceOnce(html, card, card + `
    <nav class="pc-services" aria-label="Property Care 360 services" data-pc360-android-release>
      <span aria-current="page">Domestic</span>
      <span data-commercial>Commercial for Android<br>Coming soon</span>
    </nav>`);
  // Never put the incoming query string, fragment or an older saved URL into account metadata.
  html = replaceOnce(html, 'localStorage.setItem("pc360_partner_first_url",location.href)',
    'localStorage.setItem("pc360_partner_first_url",location.origin+location.pathname)');
  html = replaceOnce(html, 'partner_first_url:(localStorage.getItem("pc360_partner_first_url")||"").slice(0,500)',
    'partner_first_url:(localStorage.getItem("pc360_partner_first_url")||"").split(/[?#]/)[0].slice(0,500)');
  const original = 'if(error){showMessage(error.message);return;}if(!data.session){setAuthMode("signin");showMessage("Account created. Check your email to confirm it, then return here and sign in.");}';
  return replaceOnce(html, original, `
    const duplicate=error && ["user_already_exists","email_exists"].includes(error.code);
    if(error&&!duplicate){showMessage("We couldn’t complete sign-up. Check your details and try again later.");return;}
    if(duplicate||!data.session){
      el("signupPassword").value="";
      setAuthMode("signin");
      showMessage("If you’re new, check your inbox and junk folder for a confirmation link. If you already have an account, sign in or choose Forgot password.");
    }`);
}
