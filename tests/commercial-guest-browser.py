"""Offline two-sided regression. Use a checked-out portal, plus guest/index.html from the
Commercial website branch as argv[1]. Requires Playwright, Pillow, PyMuPDF and zxing-cpp.
All requests are intercepted, including those to Supabase. Uses fictional records only.
"""
from pathlib import Path
import os, sys, io, base64, uuid
from playwright.sync_api import sync_playwright, expect
from PIL import Image
import fitz
import zxingcpp

main = Path(__file__).resolve().parents[1] / 'public/commercial-production-admin/index.html'
guest = Path(sys.argv[1]).read_text()
portal_url = 'https://propertycare360-commercial.onrender.com/?customer=1'
guest_url = 'https://commercial.propertycare360.co.uk/guest/'
token = str(uuid.uuid4())
fixture = """
const sample=Array.from({length:200},(_,i)=>({id:'p'+(i+1),name:'Caravan '+(i+1),property_type:'caravan'}));
sample.push({id:'private',name:'Private staff building',property_type:'commercial'});
verifiedUserId='test'; currentProperties=sample; members=[{org_id:'qa',role:'manager'}];
$('#org').append(new Option('Private manager account','qa'));
$('#account').hidden=false; $('#owner-portfolio').hidden=false; $('#login').hidden=true;
$('#customer-greeting').textContent='Private dashboard notice';
client={rpc:async(n,{op,b})=>{
 if(n!=='pc360_guest_manager')throw Error(n);
 window.ops.push(op);
 if(op==='count')return {data:window.reports.length};
 if(op==='inbox')return {data:window.reports};
 if(op==='sites')return {data:window.sites};
 if(op==='save'){
  window.sites=[{...b,id:'site',version:1,token:window.testToken,active:true,mine:true,ready:true}];
  return {data:'site'};
 }
 if(op==='photo')return {data:window.picture};
 if(op==='internal'||op==='forwarded'){
  if(b.previous!==window.reports[0].state)throw Error('Incorrect expected state');
  window.reports[0].state=op;
  return {data:{state:op,job:op==='forwarded'?'job-id':null}};
 }
 throw Error(op);
}};
window.ops=[];window.reports=[];window.sites=[];
guestInbox.activate();
"""
portal = main.read_text().replace('await initialisePortal();', fixture)
def check_width(page):
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth+1')
    assert page.locator('.gmodal').evaluate_all('els=>els.every(el=>el.scrollWidth<=el.clientWidth+1)')

def decode(image):
    codes=zxingcpp.read_barcodes(image)
    assert len(codes)==1, len(codes)
    return codes[0].text

def one(browser,engine,width):
    errors,unexpected,posted,units=[],[],[],[]
    ctx=browser.new_context(viewport={'width':width,'height':844},is_mobile=width<760,
                            has_touch=width<760,service_workers='block')
    def route(r):
        url=r.request.url
        if url.startswith(('blob:', 'data:')): return r.continue_()
        if url==portal_url:
            r.fulfill(body=portal,content_type='text/html')
        elif url==guest_url:
            r.fulfill(body=guest,content_type='text/html')
        elif url.endswith(('/rpc/pc360_guest_directory','/functions/v1/pc360-commercial-guest')):
            headers={'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'apikey,content-type',
                     'Access-Control-Allow-Methods':'POST,OPTIONS'}
            if r.request.method=='OPTIONS':
                return r.fulfill(status=204,headers=headers)
            body=r.request.post_data_json
            assert body['t']==token
            if url.endswith('directory'):
                return r.fulfill(json={'name':'Fictional Park','units':units},headers=headers)
            posted.append(body)
            if len(posted)==1:
                return r.fulfill(status=503,json={'message':'retry'},headers=headers)
            r.fulfill(json={'ref':'1234ABCD'},headers=headers)
        else:
            unexpected.append(url)
            r.abort()
    ctx.route('**/*',route)
    ctx.set_default_timeout(4500)
    def page():
        p=ctx.new_page()
        p.on('pageerror', lambda e:errors.append(str(e)))
        return p
    manager=page()
    manager.add_init_script("window.testToken='"+token+"'")
    manager.goto(portal_url)
    manager.locator('#guest-open').click()
    def press(key):
        manager.locator('[data-go="'+key+'"]').first.click()
    press('codes')
    press('create')
    manager.locator('#gsite').fill('Fictional Park')
    press('auto')
    expect(manager.locator('[data-n] input:checked')).to_have_count(200)
    manager.locator('.gcheck input').check()
    manager.locator('dialog button[type=submit]').click()
    img=manager.locator('.gposter img')
    img.wait_for()
    check_width(manager)
    for u in manager.evaluate('sites[0].units'):
        units.append({'name':u['name'],'id':str(uuid.uuid4())})
    assert len(units)==200 and all('Private' not in u['name'] for u in units)
    link=decode(Image.open(io.BytesIO(base64.b64decode(img.get_attribute('src').split(',')[1]))))
    assert link==guest_url+'#'+token, link
    manager.emulate_media(media='print')
    expect(manager.locator('main')).to_be_hidden()
    expect(manager.locator('.gtabs')).to_be_hidden()
    expect(manager.locator('.gposter img')).to_be_visible()
    expect(manager.locator('[data-go=edit]')).to_be_hidden()
    if engine=='chromium':
        pdf=fitz.open(stream=manager.pdf(format='A4'),filetype='pdf')
        text=''.join(p.get_text() for p in pdf)
        assert 'Fictional Park' in text and 'Scan to report an issue' in text
        assert 'verified account' not in text and 'https://' not in text and 'Sign in' not in text
        pix=pdf[0].get_pixmap(matrix=fitz.Matrix(2,2))
        printed=Image.frombytes('RGB',(pix.width,pix.height),pix.samples)
        assert len(pdf)==1 and 'Private' not in text and 'Edit ' not in text and 'Choose your location' in text
        assert decode(printed)==link
    manager.emulate_media(media='screen')
    expect(manager.locator('main')).to_be_visible()
    visitor=page()
    visitor.goto(link)
    visitor.locator('#gplace').fill('12')
    first=visitor.locator('#glocations button').first
    expect(first).to_have_text('Caravan 12')
    first.click()
    visitor.locator('[data-kind=heating_hot_water]').click()
    expect(visitor.locator('.gwarning')).to_be_visible()
    visitor.locator('#gissue').fill('No hot water in the shower')
    pic=io.BytesIO()
    Image.new('RGB',(1280,720),(0,126,115)).save(pic,'PNG')
    visitor.locator('input[type=file]').set_input_files({'name':'test.png','mimeType':'image/png','buffer':pic.getvalue()})
    visitor.locator('#gattachment img').wait_for()
    check_width(visitor)
    visitor.locator('button[type=submit]').click()
    visitor.get_by_text('Try again',exact=True).click()
    visitor.get_by_text('Sent to your host',exact=True).wait_for()
    assert len(posted)==2 and posted[0]==posted[1]
    body=posted[0]
    assert next(x['name'] for x in units if x['id']==body['u'])=='Caravan 12'
    compressed=Image.open(io.BytesIO(base64.b64decode(body['jpeg'])))
    assert compressed.format=='JPEG' and max(compressed.size)<=1100
    manager.evaluate("""body=>{window.picture=body.jpeg; window.reports=[{
      ref:'1234ABCD',id:'test',property:'p12',unit:'Caravan 12',state:'new',picture:true,
      issue:body.description,impact:body.kind,created:new Date().toISOString(),site:'Fictional Park'
    }]}""",body)
    press('open')
    press('row0')
    manager.locator('#gimage img').wait_for()
    manager.emulate_media(media='print')
    expect(manager.locator('main')).to_be_hidden()
    expect(manager.locator('#gimage img')).to_be_hidden()
    manager.emulate_media(media='screen')
    press('internal')
    manager.get_by_text('Kept in house',exact=True).wait_for()
    manager.get_by_text('Back to inbox',exact=True).click()
    press('row0')
    press('forwarded')
    press('no')
    assert 'forwarded' not in manager.evaluate('ops')
    press('forwarded')
    press('yes')
    manager.get_by_text('Sent to PC360',exact=True).wait_for()
    assert manager.evaluate('ops').count('forwarded')==1
    check_width(manager)
    assert not errors and not unexpected,(errors,unexpected)
    ctx.close()
    print('PASS',engine,width,'200 units, QR, guest, photo, lost response, internal, cancel, forward',flush=True)

with sync_playwright() as pw:
    for engine in os.environ.get('ENGINES','webkit chromium').split():
        target=getattr(pw,engine)
        b=target.launch(executable_path=os.environ.get(engine.upper()+'_PATH',target.executable_path))
        for width in [390,320,1280]:
            one(b,engine,width)
        b.close()
