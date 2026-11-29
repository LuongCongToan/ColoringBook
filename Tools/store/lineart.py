import sys,subprocess,json,base64,io,os,re
from PIL import Image
src,out,style=sys.argv[1],sys.argv[2],sys.argv[3]
CARTOON="""Kids' coloring book page: black outlines on white, nothing filled in.
Draw only the people from this photo in a cute, friendly cartoon style, cut out on a plain white background with no furniture, pillows, bed, hammock or walls.
Keep the same people, their poses, hairstyles, face shapes, smiles and accessories exactly as in the photo, and each person's age and gender. Do not add anything that is not in the photo.
Simple cartoon faces like a children's picture book: small dot pupils, nose as one small curved line.
Clothes are blank: plain shapes with no words, no logos, no printed pictures and no patterns.
Hair is an empty outline with a few strand lines. Phone screens are blank. Smooth, even black outlines. No signature, no text."""
CHIBI="""Chibi coloring page for kids. Black outlines on a white page, every area empty white.
Only the people, no background at all.
Turn each person in this photo into a chibi: huge round head, tiny body two heads tall, big round eyes with small black pupils, simple happy face.
Same people, same order, same hair and the same accessories they have in the photo, nothing added.
Plain blank clothes: no text, no logos, no pictures, no patterns. Blank phone screen. No signature, no text."""
im=Image.open(src).convert('L').convert('RGB')
w,h=(768,1024) if im.height>=im.width else (1024,768)
im=im.resize((w,h))
tmp=out+'.in.jpg'; im.save(tmp,quality=90)
tok=re.search(r'oauth_token *= *"([^"]+)"',open(os.path.expanduser('~/Library/Preferences/.wrangler/config/default.toml')).read()).group(1)
url="https://api.cloudflare.com/client/v4/accounts/"+os.environ["CF_ACCOUNT"]+"/ai/run/@cf/black-forest-labs/flux-2-klein-4b"
r=subprocess.run(['curl','-s','-X','POST',url,'-H','Authorization: Bearer '+tok,'-F','input_image_0=@'+tmp,
   '--form-string','prompt='+(CARTOON if style=='cartoon' else CHIBI),'--form-string',f'width={w}','--form-string',f'height={h}'],capture_output=True)
os.remove(tmp)
d=json.loads(r.stdout or b'{}'); img=(d.get('result') or {}).get('image')
if not img: print('fail',out,str(d)[:200]); sys.exit(1)
g=Image.open(io.BytesIO(base64.b64decode(img))).convert('L')
# grey to white: keep < 70, white > 140, linear between (brief 4.1)
g=g.point(lambda v: v if v<70 else (255 if v>140 else int(70+(v-70)*(255-70)/70)))
g.save(out); print('ok',out)
