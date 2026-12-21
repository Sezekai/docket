# Draws Docket's app icons: the same picture as LogoPainter.paintLogo in
# lib/ui/widgets.dart (a navy page with a folded corner and a checklist in
# ice blue). Run from the repo root: python3 tools/icon.py
import cairocffi as cairo, io, math
from PIL import Image
BG=(0x13,0x2e,0x5e); MK=(0xa9,0xc7,0xe8)
def mul(c,k,add=0): return tuple(max(0,min(1,v/255*k+add)) for v in c)
def draw(s, edge=.02, t=.75):
    surf=cairo.ImageSurface(cairo.FORMAT_ARGB32,s,s); c=cairo.Context(surf)
    m=tuple(v*0.9 for v in MK)
    def grad(a,b):
        g=cairo.LinearGradient(s*.1,s*.05,s*.9,s*.95); g.add_color_stop_rgb(0,*a); g.add_color_stop_rgb(1,*b); return g
    page=grad(mul(BG,.30),mul(BG,1.25)); ink=lambda: grad(mul(m,1.25,.08),mul(m,.52))
    r,f=.012,.22; x0,y0,x1,y1=.155,.02,.845,.98
    def page_path():
        c.new_path(); c.move_to(s*(x0+r),s*y0); c.line_to(s*(x1-f),s*y0); c.line_to(s*x1,s*(y0+f))
        c.line_to(s*x1,s*(y1-r)); c.arc(s*(x1-r),s*(y1-r),s*r,0,math.pi/2)
        c.line_to(s*(x0+r),s*y1); c.arc(s*(x0+r),s*(y1-r),s*r,math.pi/2,math.pi)
        c.line_to(s*x0,s*(y0+r)); c.arc(s*(x0+r),s*(y0+r),s*r,math.pi,1.5*math.pi); c.close_path()
    c.set_line_join(cairo.LINE_JOIN_ROUND)
    page_path(); c.set_source(page); c.fill()
    page_path(); c.set_source(ink()); c.set_line_width(s*edge); c.stroke()
    def fold():
        c.new_path(); c.move_to(s*(x1-f),s*y0); c.line_to(s*(x1-f),s*(y0+f)); c.line_to(s*x1,s*(y0+f)); c.close_path()
    fold(); c.set_source_rgba(*(tuple(v/255 for v in m)+(0.35,))); c.fill()
    fold(); c.set_source(ink()); c.set_line_width(s*edge*.6); c.stroke()
    def bar(xa,y,xb,h,src):
        h*=t; rr=s*min(h/2,r*.8+.004); X0,Y0,X1,Y1=s*xa,s*(y-h/2),s*xb,s*(y+h/2)
        c.new_path(); c.arc(X1-rr,Y0+rr,rr,-math.pi/2,0); c.arc(X1-rr,Y1-rr,rr,0,math.pi/2)
        c.arc(X0+rr,Y1-rr,rr,math.pi/2,math.pi); c.arc(X0+rr,Y0+rr,rr,math.pi,1.5*math.pi); c.close_path()
        c.set_source(src) if isinstance(src,cairo.Pattern) else c.set_source_rgba(*src); c.fill()
    faint=tuple(v/255 for v in m)+(0.55,)
    bar(.28,.18,.56,.05,ink())
    z=.95
    for i in range(3):
        y=.40+i*.20; x=.34
        c.set_source(ink())
        if i==0:
            c.new_path(); c.move_to(s*(x-.08*z),s*y); c.line_to(s*(x-.025*z),s*(y+.055*z)); c.line_to(s*(x+.075*z),s*(y-.055*z))
            c.set_line_width(s*.055*z*t); c.set_line_cap(cairo.LINE_CAP_ROUND); c.stroke()
        else:
            c.new_path(); c.arc(s*x,s*y,s*.05*z,0,2*math.pi); c.set_line_width(s*.028*z*t); c.stroke()
        bar(.47,y,.74,.055*z,ink() if i==0 else faint)
    buf=io.BytesIO(); surf.write_to_png(buf); buf.seek(0); return Image.open(buf).convert('RGBA')
def draw_padded(size, scale, **kw):
    inner = draw(round(size * scale), **kw)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(inner, ((size - inner.width) // 2, (size - inner.height) // 2), inner)
    return out


if __name__=='__main__':
    draw(1024).save('assets/icon.png')
    sizes=[16,20,24,32,40,48,64,128,256]
    imgs=[draw(n) for n in sizes]
    imgs[-1].save('windows/runner/resources/app_icon.ico',sizes=[(n,n) for n in sizes],append_images=imgs[:-1])
    tray=[draw(n) for n in [16,24,32,48,64]]
    tray[-1].save('assets/tray.ico',sizes=[(n,n) for n in [16,24,32,48,64]],append_images=tray[:-1])
    for k,v in {'mdpi':48,'hdpi':72,'xhdpi':96,'xxhdpi':144,'xxxhdpi':192}.items():
        # Phones clip icons to a rounded square, which cut the page's corners: the page is drawn
        # smaller there, so it sits inside the rounded corners.
        draw_padded(v, 0.84).save(f'android/app/src/main/res/mipmap-{k}/ic_launcher.png')  # Android 7 and older
    # Android 8+: an adaptive icon. Launchers show only the middle 72 of its 108 dp and cut that to
    # their own shape. The page fills 62% of the layer (about 90% of what shows), which fits inside
    # Honor's rounded square; a perfectly round shape would cut its corners. Phones also show the icon
    # very small (folder previews), so its border and lines are drawn thicker than on the PC.
    # The background layer is transparent: no square.
    for k, v in {'mdpi':108,'hdpi':162,'xhdpi':216,'xxhdpi':324,'xxxhdpi':432}.items():
        draw_padded(v, 0.62, edge=.045, t=1.15).save(f'android/app/src/main/res/mipmap-{k}/ic_launcher_foreground.png')
    draw(256).save('/tmp/icon_preview.png')

# The phone's notification icon: the same page as a white outline (Android
# shows notification icons as one-colour silhouettes).
def draw_stat(s):
    surf=cairo.ImageSurface(cairo.FORMAT_ARGB32,s,s); c=cairo.Context(surf); c.set_source_rgb(1,1,1)
    c.set_line_join(cairo.LINE_JOIN_ROUND); c.set_line_cap(cairo.LINE_CAP_ROUND)
    w=s*.075; x0,y0,x1,y1,f=.2,.06,.8,.94,.2
    c.move_to(s*x0,s*y0); c.line_to(s*(x1-f),s*y0); c.line_to(s*x1,s*(y0+f)); c.line_to(s*x1,s*y1); c.line_to(s*x0,s*y1); c.close_path()
    c.set_line_width(w); c.stroke()
    c.move_to(s*(x1-f),s*y0); c.line_to(s*(x1-f),s*(y0+f)); c.line_to(s*x1,s*(y0+f)); c.set_line_width(w*.7); c.stroke()
    c.set_line_width(w)
    c.move_to(s*.32,s*.46); c.line_to(s*.39,s*.53); c.line_to(s*.5,s*.4); c.stroke()
    c.move_to(s*.33,s*.72); c.line_to(s*.67,s*.72); c.stroke()
    c.move_to(s*.33,s*.26); c.line_to(s*.5,s*.26); c.stroke()
    buf=io.BytesIO(); surf.write_to_png(buf); buf.seek(0); return Image.open(buf).convert('RGBA')
if __name__=='__main__':
    draw_stat(36).save('android/app/src/main/res/drawable-hdpi/ic_stat_docket.png')
