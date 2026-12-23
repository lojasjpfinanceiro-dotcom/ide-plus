#!/usr/bin/env python3
"""Generate IDE+ icons based on the existing I+ favicon, without external fonts."""
import json
import struct
import zlib
from pathlib import Path
import argparse

ROOT=Path(__file__).resolve().parent
NAVY=(19,41,75)
GOLD=(217,164,65)

def pixel(x,y,rounded):
    if rounded:
        r=.22
        dx=max(r-x,0,x-(1-r))
        dy=max(r-y,0,y-(1-r))
        if dx*dx+dy*dy>r*r:
            return (0,0,0,0)
    # Gold I+ from the original IDE+ favicon. Generous safe area for maskable icons.
    inside_i=(.29<=x<=.40 and .32<=y<=.68)
    inside_plus=(.48<=x<=.76 and .455<=y<=.545) or (.575<=x<=.665 and .36<=y<=.64)
    return (*(GOLD if inside_i or inside_plus else NAVY),255)

def png(path,size,rounded=False,opaque=False):
    # Four samples per pixel for clean antialiasing at small icon sizes.
    def chunk(kind,data):
        return struct.pack(">I",len(data))+kind+data+struct.pack(">I",zlib.crc32(kind+data)&0xffffffff)
    lines=[]
    for j in range(size):
        row=bytearray([0])
        for i in range(size):
            samples=[pixel((i+a)/size,(j+b)/size,rounded) for a,b in ((.25,.25),(.75,.25),(.25,.75),(.75,.75))]
            if opaque:
                row.extend(round(sum(p[k] for p in samples)/4) for k in range(3))
            else:
                alpha=sum(p[3] for p in samples)
                row.extend(round(sum(p[k]*p[3] for p in samples)/alpha) if alpha else 0 for k in range(3))
                row.append(round(alpha/4))
        lines.append(row)
    raw=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack(">IIBBBBB",size,size,8,2 if opaque else 6,0,0,0))+chunk(b'IDAT',zlib.compress(b''.join(lines),9))+chunk(b'IEND',b'')
    path.parent.mkdir(parents=True,exist_ok=True)
    path.write_bytes(raw)

def android():
    base=ROOT/'android/app/src/main/res'
    for density,size in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
        folder=base/f'mipmap-{density}'
        png(folder/'ic_launcher.png',size)
        if (folder/'ic_launcher_round.png').exists():
            png(folder/'ic_launcher_round.png',size,rounded=True)
    print('IDE+ Android icons generated.')

def ios():
    folder=ROOT/'ios/Runner/Assets.xcassets/AppIcon.appiconset'
    contents=json.loads((folder/'Contents.json').read_text())
    for item in contents['images']:
        filename=item.get('filename')
        if not filename:
            continue
        size=round(float(item['size'].split('x')[0])*float(item.get('scale','1x').rstrip('x')))
        png(folder/filename,size,opaque=True)
    print('IDE+ iOS icons generated without alpha.')

def web():
    folder=ROOT/'web'
    png(folder/'favicon.png',32,rounded=True)
    for size in (192,512):
        png(folder/'icons'/f'Icon-{size}.png',size,rounded=True)
        png(folder/'icons'/f'Icon-maskable-{size}.png',size)
    manifest=folder/'manifest.json'
    data=json.loads(manifest.read_text())
    data.update(name='IDE+ - Fazendo discípulos em todo lugar',short_name='IDE+',
                description='Evangelismo, discipulado e acompanhamento de pessoas.',
                theme_color='#13294B',background_color='#F4F6FA',start_url='/',scope='/',id='/')
    manifest.write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
    index=folder/'index.html'
    html=index.read_text().replace('<title>ide_plus_flutter</title>','<title>IDE+ · Fazendo discípulos em todo lugar</title>').replace('content="ide_plus_flutter"','content="IDE+"').replace('A new Flutter project.','Evangelismo, discipulado e acompanhamento de pessoas.')
    index.write_text(html)
    print('IDE+ Web icons and manifest generated.')

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('platform',choices=['android','ios','web'])
    {'android':android,'ios':ios,'web':web}[parser.parse_args().platform]()
