"""Run against local site files, intercepting all network traffic."""
import json,os
from urllib.parse import urlparse,parse_qs
from playwright.sync_api import sync_playwright
from pathlib import Path
root=Path(os.environ.get('SITE_ROOT',Path(__file__).resolve().parents[1]/'public/commercial-website'))
host='https://commercial.propertycare360.co.uk'
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH','/usr/bin/chromium'),args=['--no-sandbox'])
 for width in (320,390,1280):
  page=b.new_page(viewport=dict(width=width,height=865))
  page.set_default_timeout(2600)
  errors=[]; sent=[]
  def route(r):
   u=urlparse(r.request.url)
   if u.netloc==urlparse(host).netloc:
    path=root/(u.path.strip('/') or 'index.html')
    if path.is_file():return r.fulfill(path=path)
   if u.path.endswith('/rpc/pc360_portfolio_enquiry'):
    assert r.request.method=='POST'
    sent.append(r.request.post_data_json)
    return r.fulfill(status=503 if len(sent)==1 else 200,json=False if len(sent)==1 else True,headers={'access-control-allow-origin':'*'})
   r.abort()
  page.route('**/*',route)
  page.on('pageerror',lambda e:errors.append(str(e)))
  def fits():
   assert page.evaluate('document.documentElement.scrollWidth<=innerWidth'),page.url
  def open_path(path):
   page.goto(host+path)
  open_path('/?ref=tiktok')
  assert 'ref=tiktok' in page.locator('[data-portfolio]').first.get_attribute('href')
  page.locator('[data-portfolio]').first.click()
  assert page.locator('#product').input_value()==''
  fits()
  open_path('/pricing.html?ref=youtube')
  page.locator('#show-bulk').click()
  page.locator('#bulk-count').fill('1500')
  link=page.locator('[data-portfolio]').first
  assert all(t in link.get_attribute('href') for t in ['plan=cornwall','units=1500','ref=youtube'])
  link.click()
  assert page.locator('#product').input_value()=='cornwall'
  open_path('/software.html?ref=youtube&units=1001#price')
  loc=page.locator
  assert 'units=1001' in loc('#continue').get_attribute('href')
  for count,cost in [(1,'£14.99'),(25,'£29.00'),(50,'£49.00'),(100,'£79.00')]:
   loc('#units').fill(str(count))
   assert loc('#monthly').inner_text()==cost
   assert 'checkout=1' in loc('#continue').get_attribute('href')
  for bad in ['','0','-12','1.5','1e5','0100']:
   loc('#units').fill(bad)
   assert not loc('#continue').get_attribute('href')
  for number in ['101','1000','1500']:
   loc('#units').fill(number)
   assert 'large-portfolios' in loc('#continue').get_attribute('href') and loc('#quote-actions').is_hidden()
   fits()
  loc('#continue').click()
  assert loc('#properties').input_value()=='1500' and loc('#product').input_value()=='uk'
  fits()
  for k,v in [('sites','1501'),('business','Test Park'),('contact','Test'),('email','test@example.invalid')]:
   loc('#'+k).fill(v)
  loc('#send').click()
  assert not sent
  loc('#sites').fill('2')
  loc('#send').click()
  loc('#status').filter(has_text='retry').wait_for()
  loc('#send').click()
  loc('#heading').filter(has_text='received').wait_for()
  assert sent[0]==sent[1] and sent[0]['p_source']=='youtube' and sent[0]['p_properties']==1500
  assert not errors,errors
  print('PASS',width,'routes, tier boundaries, tailored quote, validation, retry, confirmation')
  if os.getenv('SHOT'):page.screenshot(path=f'enquiry-{width}.png')
  page.close()
 b.close()
