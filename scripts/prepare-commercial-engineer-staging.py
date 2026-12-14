"""Build the isolated engineer pilot from the reviewed production portal.

Engineer management, diary, uploads and assignment delivery code stay identical.
Only the deployment configuration, local links and production-only owner
approval/notification summary panels differ. This never changes hosted settings.
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "public/commercial-production-admin/index.html"
DEST = ROOT / "public/business-preview/engineer-pilot/index.html"
STAGE_PATH = "/business-preview/engineer-pilot/"


def replace_function(source, start, following, replacement):
    assert source.count(start) == 1, f"Expected one function: {start}"
    first = source.index(start)
    last = source.index(following, first)
    return source[:first] + replacement + "\n" + source[last:]


def build():
    source = SOURCE.read_text()
    assert "engineerEntry" in source, "Engineer entry implementation is missing"
    source = source.replace("https://banoyvyvkbnpbkwktoyo.supabase.co", "https://enswcgozxupywqxpvits.supabase.co")
    source = source.replace("sb_publishable_OfFnE6s9-YXE65RrcjXvxA__ClAk0cG", "sb_publishable_fuun0JPPt9y7Eue4euQv7Q_1wFzl2gc")
    source = source.replace("https://propertycare360-commercial.onrender.com", "https://propertycare360-business-testing.onrender.com")
    source = source.replace('href="/?', f'href="{STAGE_PATH}?').replace('href="/"', f'href="{STAGE_PATH}"')
    source = source.replace("'/?", f"'{STAGE_PATH}?")
    source = source.replace("link.href='/'", f"link.href='{STAGE_PATH}'")
    source = source.replace("pc360-commercial-privileged-ephemeral", "pc360-engineer-staging-privileged-ephemeral")
    source = source.replace("pc360-commercial-customer-session-v1", "pc360-engineer-staging-session-v1")
    source = source.replace("Production configuration mismatch. Sign-in disabled.", "Staging configuration mismatch. Sign-in disabled.")
    source = source.replace("Production setup in progress. New customer enrolment and automatic email delivery are not open.", "Engineer staging test only. Use a pre-approved engineer account. No live subscriptions are available.")
    source = re.sub(r"<title>.*?</title>", "<title>Property Care 360 — Engineer staging test</title>", source, count=1)
    source = replace_function(source, "async function refreshApprovals()", "$('#approve-owner-form')", """async function refreshApprovals(){
 if(!isOperator)return;
 $('#approve-owner-form').hidden=true;$('#refresh-approvals').hidden=true;
 $('#owner-approvals').replaceChildren();$('#customer-orgs').replaceChildren();
 $('#enrolment-state').textContent='Engineer staging test only. Customer approvals are managed in the existing customer pilot.';
}""")
    source = replace_function(source, "async function refreshNotificationHealth()", "$('#notification-refresh')", """async function refreshNotificationHealth(){
 if(!isOperator)return;const revision=viewRevision,panel=$('#notification-health');panel.replaceChildren();
 const health=await client.rpc('pc360_notify_admin_health');if(viewRevision!==revision||!isOperator)return;
 panel.append(make('p','Staging notifications are restricted to the approved test recipient.'));
 if(health.error){panel.append(make('p','Queue status unavailable.'));return;}
 for(const r of health.data||[])panel.append(make('p',r.kind+' — '+r.state.replaceAll('_',' ')+': '+r.total));
 if(!health.data?.length)panel.append(make('p','No queued notification records.'));
 panel.append(make('small','Provider acceptance does not prove inbox delivery.'));
}""")
    assert "banoyvyvkbnpbkwktoyo" not in source, "Production database reference in staging artifact"
    assert "href=\"/?" not in source and "'/?" not in source, "Unmapped root navigation"
    DEST.parent.mkdir(parents=True, exist_ok=True)
    DEST.write_text(source)
    print(f"Built {DEST.relative_to(ROOT)} ({len(source.encode())} bytes)")


if __name__ == "__main__":
    build()
