import sys,glob,os
from PIL import Image
d=sys.argv[1]; f=[x for x in sorted(glob.glob(d+'/*.jpg')) if len(sys.argv)<3 or any(os.path.basename(x).startswith(p) for p in sys.argv[2:])]
for s in range(0,len(f),8):
    ims=[Image.open(x) for x in f[s:s+8]]; h=960; ims=[i.resize((int(i.width*h/i.height),h)) for i in ims]; w=ims[0].width
    o=Image.new('RGB',(w*4+30,h*(1+(len(ims)>4))+10),(60,60,60))
    for k,i in enumerate(ims): o.paste(i,((k%4)*(w+10),(k//4)*(h+10)))
    o.save(f'{d}/sheet{s//8}.png')
