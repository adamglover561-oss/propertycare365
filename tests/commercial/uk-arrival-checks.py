"""Run from repo root with Python Playwright and Chromium. No real network calls."""
import re, os, shutil
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

html = Path('public/commercial-production-admin/index.html').read_text()
guest = next(s for s in re.findall(r'<script[^>]*>([\s\S]*?)</script>', html) if 'window.mountCommercialGuests=' in s)
bootstrap = """
({uk,retained})=>{
 const date=minutes=>new Date(Date.now()+minutes*60000).toISOString();
 const properties=[{id:'a',name:'Lodge 7'},{id:'b',name:'Lodge 9'}];
 const rows=['Shower leaking','Broken lamp','Window handle'].map((issue,i)=>({
   issue,site:'Coast Park',unit:i===2?'Lodge 9':'Lodge 7',id:String(i),ref:'REF00'+i,property:i===2?'b':'a',
   state:i===0?'internal':'new',created:date(-10),impact:i?'routine':'active_leak',
   arrival:i===2?date(300):null,handover:i?null:{version:1,confirmed:date(-4),duty:'maintenance',due:date(20)}
 }));
 window.calls=[];window.rows=rows;
 const call=async(name,{op,b})=>{
   window.calls.push({name,op,b});
   if(window.failure){throw Error('Already handled')}
   if(op==='count')return 2;
   if(op==='summary')return {open:3,urgent:1};
   if(op==='inbox')return structuredClone(rows.filter(r=>['internal','new'].includes(r.state)===b.open).slice(b.offset,b.offset+50));
   const r=rows.find(row=>row.id===b.id);
   if(op==='arrival'){
    for(const same of rows.filter(t=>t.property===r.property)){same.arrival=b.at?b.at+'Z':null;same.revision='edited'}
    return {saved:true};
   }
   if(op==='confirm_repair'){
    r.checked=date(0);r.state='resolved';r.checkedByMe=true;
    return {checked:r.checked,state:r.state,arrival:r.arrival,remaining:rows.filter(t=>t.property===r.property&&t.state!=='resolved').length};
   }
   if(op==='sites')return [];
   throw Error('Unexpected action: '+op)
 };
 const ctx={org:'org',user:'manager',revision:1,manager:true,visible:true,software:uk,reportsOnly:retained,cornwall:!uk,name:'Coast Park',properties};
 window.panel=window.mountCommercialGuests({getContext:()=>ctx,call,refresh:()=>{},goToJob:()=>{}});
 window.panel.activate();
}
"""
with sync_playwright() as pw:
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM_PATH') or shutil.which('chromium'))
    for width,uk,retained in [(390,True,False),(320,True,False),(1280,True,False),(390,False,False),(390,True,True)]:
        page=browser.new_page(viewport={'width':width,'height':844},timezone_id='America/New_York')
        errors=[]
        page.on('pageerror',lambda e:errors.append(str(e)))
        page.set_default_timeout(2500)
        page.route('**/*',lambda r:r.abort())
        page.set_content('<button id="guest-open" hidden>Guest reports &amp; QR codes<span id="guest-unread"></span></button>')
        page.add_script_tag(content=guest)
        page.evaluate(bootstrap,dict(uk=uk,retained=retained))
        pick=page.locator
        def click(k):pick('[data-go="'+k+'"]').click()
        def fits():
            assert pick('.gmodal').evaluate('x=>x.scrollWidth<=x.clientWidth+1')
        expect(pick('#guest-open')).to_contain_text('3 open · 1 urgent' if uk else '2 new')
        pick('#guest-open').click()
        if not uk:
            expect(pick('.g-unit')).to_have_count(0)
            click('row0')
            expect(pick('[data-go="forwarded"]')).to_be_visible()
            expect(pick('[data-go="repair"]')).to_have_count(0)
            assert all(c['name']=='pc360_guest_manager' for c in page.evaluate('calls'))
        elif retained:
            expect(pick('.g-arrive')).to_have_count(0)
            click('row0')
            for k in ('repair','choose-duty','dismissed','resolved','internal'):
                expect(pick('[data-go="'+k+'"]')).to_have_count(0)
        else:
            expect(pick('#g-tally')).to_have_text('3 open · 2 properties')
            expect(pick('.g-unit')).to_have_count(2)
            expect(pick('.g-unit').first).to_contain_text('2 open')
            fits()
            if os.getenv('PREVIEW'):page.screenshot(path=f'/tmp/uk{width}.png')
            click('urgent')
            expect(pick('.g-unit')).to_have_count(1)
            expect(pick('.g-unit')).to_contain_text('1 of 2 open')
            click('all')
            pick('#g-shift-search').fill('Window')
            click('row0')
            expect(pick('.greport')).to_contain_text('Window handle')
            click('open')
            click('time0')
            fits()
            pick('#g-next').fill('2030-01-10T15:00')
            click('save-time')
            expect(pick('.g-unit').first).to_contain_text('15:00 UK')
            click('time0')
            expect(pick('#g-next')).to_have_value('2030-01-10T15:00')
            click('open')
            click('row0')
            expect(pick('.gpanel')).to_contain_text('Handover accepted')
            expect(pick('.g-proof')).to_have_count(0)
            click('repair')
            click('cancel')
            assert not any(c['op']=='confirm_repair' for c in page.evaluate('calls'))
            click('repair')
            fits()
            page.evaluate('window.failure=true')
            click('verified')
            expect(pick('.gnotice')).to_contain_text('changed')
            expect(pick('.g-proof')).to_have_count(0)
            page.evaluate('window.failure=false')
            click('open')
            click('row0')
            click('repair')
            click('verified')
            expect(pick('.gpanel')).to_contain_text('1 more open')
            expect(pick('.g-proof')).to_contain_text('Before arrival')
            assert page.evaluate('calls.at(-1)')=={'name':'pc360_uk_repairs','op':'confirm_repair','b':{'id':'0','previous':'internal','revision':'edited','version':1,'verified':True}}
            click('history')
            expect(pick('.g-proof')).to_contain_text('Repair checked by you')
            click('open')
            expect(pick('#g-tally')).to_have_text('2 open · 2 properties')
            expect(pick('#g-results')).to_contain_text('Broken lamp')
            page.evaluate("""()=>{rows.push(...Array.from({length:55},(_,i)=>({...rows[1],id:'extra'+i,issue:'<img src=x> '+i})));}""")
            click('reload')
            expect(pick('#g-tally')).to_contain_text('57 open')
            expect(pick('#g-results img')).to_have_count(0)
            click('more')
            expect(pick('.g-repair')).to_have_count(57)
            click('codes')
            expect(pick('[data-go=create]')).to_be_visible()
        page.evaluate('panel.reset()')
        expect(pick('dialog')).to_have_count(0)
        assert not errors, errors
        page.close()
        print('PASS',width,'UK' if uk else 'Cornwall','history only' if retained else 'active')
    browser.close()
