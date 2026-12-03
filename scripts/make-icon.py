# Zeichnet das App-Icon: python3 scripts/make-icon.py Familientisch/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
from PIL import Image, ImageDraw
import sys
S=1024
img=Image.new("RGB",(S,S))
d=ImageDraw.Draw(img)
top=(240,140,70); bot=(214,92,46)
for y in range(S):
    t=y/S
    d.line([(0,y),(S,y)],fill=tuple(int(top[i]*(1-t)+bot[i]*t) for i in range(3)))
cx,cy=S//2,S//2+20
# plate
d.ellipse([cx-300,cy-300,cx+300,cy+300],fill=(255,248,240))
d.ellipse([cx-215,cy-215,cx+215,cy+215],outline=(240,200,170),width=14)
# fork (left)
fx=cx-400
w=(255,255,255)
d.rounded_rectangle([fx-18,cy-60,fx+18,cy+330],radius=18,fill=w)
for dx in (-48,0,48):
    d.rounded_rectangle([fx+dx-11,cy-330,fx+dx+11,cy-120],radius=11,fill=w)
d.rounded_rectangle([fx-60,cy-150,fx+60,cy-50],radius=40,fill=w)
# knife (right)
kx=cx+400
d.rounded_rectangle([kx-18,cy+0,kx+18,cy+330],radius=18,fill=w)
d.pieslice([kx-70,cy-340,kx+40,cy+40],270,90,fill=w)
d.rectangle([kx-20,cy-150,kx+5,cy+20],fill=w)
# three dots on plate = family
for i,dx in enumerate((-110,0,110)):
    r=58 if i==1 else 48
    yy=cy-30 if i==1 else cy-10
    d.ellipse([cx+dx-r,yy-r,cx+dx+r,yy+r],fill=(222,115,51))
    d.rounded_rectangle([cx+dx-r-12,yy+r+14,cx+dx+r+12,yy+r+110],radius=50,fill=(222,115,51))
img.save(sys.argv[1])
