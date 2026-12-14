#!/usr/bin/env python3
"""Create reproducible, fictional staging upload fixtures. No network or credentials."""
import hashlib
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
from reportlab.pdfgen import canvas

OUT = Path('/workspace/shared/pc360-engineer-fixtures')
OUT.mkdir(parents=True, exist_ok=True)
ORG = 'c63ff671-6d99-4822-a98d-f6eda1bb0010'
USER = '960f86a5-ad6c-4153-b336-650ee00480ec'
PROPERTY = 'ccc5fdf4-78b8-47dc-b614-4f101c90dc64'
JOB = 'fb86a894-246d-4638-9554-7b92a8a13b54'
TITLE = 'STAGING ONLY - byte upload service record'

font_path = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
def font(size):
    try:
        return ImageFont.truetype(font_path, size)
    except OSError:
        return ImageFont.load_default()

for label, color, name in (
    ('BEFORE WORK', '#b45309', 'before-test.jpg'),
    ('AFTER WORK', '#047857', 'after-test.jpg'),
):
    image = Image.new('RGB', (960, 640), '#f8fafc')
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 0, 960, 150), fill=color)
    draw.text((48, 35), label, fill='white', font=font(52))
    draw.text((48, 190), 'STAGING ONLY / SYNTHETIC TEST', fill='#111827', font=font(36))
    draw.text((48, 255), 'Engineer private-photo byte transport check', fill='#334155', font=font(28))
    draw.line((100, 390, 400, 390, 400, 490, 820, 490), fill=color, width=24)
    draw.ellipse((365, 360, 435, 430), fill='#cbd5e1', outline=color, width=8)
    draw.text((48, 550), 'No real property, person or service visit is depicted.', fill='#334155', font=font(25))
    image.save(OUT / name, format='JPEG', quality=88, optimize=False, progressive=False)

pdf_path = OUT / 'service-record-test.pdf'
c = canvas.Canvas(str(pdf_path), pagesize=(612, 396), invariant=1, pageCompression=1)
c.setTitle(TITLE)
c.setAuthor('Property Care 360 staging acceptance')
c.setFillColorRGB(0.07, 0.15, 0.25)
c.setFont('Helvetica-Bold', 22)
c.drawString(38, 344, 'STAGING ONLY - SYNTHETIC TEST')
c.setFont('Helvetica-Bold', 15)
c.drawString(38, 304, 'Engineer PDF byte transport fixture')
c.setFont('Helvetica', 11)
for y, line in zip(range(265, 120, -25), (
    'This fictional document tests private upload, download and SHA-256 verification.',
    'It is not a safety certificate, inspection result or evidence of work carried out.',
    'No customer, engineer visit or real property details are included.',
    'Test job: ' + JOB,
    'Inspection category: other; next due date: not recorded.',
    'Delete this test document through Storage API/UI after acceptance.',
)):
    c.drawString(38, y, line)
c.showPage()
c.save()

files = {}
for name, mime in (('before-test.jpg', 'image/jpeg'), ('after-test.jpg', 'image/jpeg'),
                   ('service-record-test.pdf', 'application/pdf')):
    data = (OUT / name).read_bytes()
    files[name] = {'mime_type': mime, 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
digest = files['service-record-test.pdf']['sha256']
payload = json.dumps([USER, JOB, 'other', TITLE, None, None, digest], separators=(',', ':'))
h = hashlib.sha256(payload.encode()).hexdigest()
request = f'{h[:8]}-{h[8:12]}-8{h[13:16]}-{(int(h[16], 16) & 3) | 8:x}{h[17:20]}-{h[20:32]}'
manifest = {
    'project': 'enswcgozxupywqxpvits',
    'ui_url': 'https://propertycare360-business-testing.onrender.com/business-preview/engineer-pilot/',
    'org_id': ORG, 'engineer_user_id': USER, 'property_id': PROPERTY, 'job_id': JOB,
    'certificate_title': TITLE, 'certificate_kind': 'other', 'due_date': None, 'evidence_note': None,
    'expected_certificate_id': request,
    'photo_bucket': 'pc360-commercial-photos',
    'photo_paths': [JOB + '/before.jpg', JOB + '/after.jpg'],
    'certificate_bucket': 'pc360-business-certificates',
    'certificate_path': ORG + '/' + request + '.pdf',
    'files': files,
    'photo_note': 'The UI decodes and re-encodes photographs; stored photo bytes need not match source-file hashes.',
}
(OUT / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
print(json.dumps(manifest, indent=2))
