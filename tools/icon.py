# Draws Docket's app icons: the same picture as LogoPainter.paintLogo in
# lib/ui/widgets.dart (a rose gold stack of paper seen from above, the top sheet
# ticked, on a plum rounded square). Run from the repo root: python3 tools/icon.py
import cairocffi as cairo, io, math
from PIL import Image
BG=(0x37,0x16,0x33); PAPER=(0xe3,0xab,0x9c)
def mul(k): return tuple(min(1,v/255*k) for v in BG)
def sheet(k): return tuple(a*(1-k)+b/255*k for a,b in zip(mul(1.1),PAPER))
def canvas(s):
    surf=cairo.ImageSurface(cairo.FORMAT_ARGB32,s,s); return surf,cairo.Context(surf)
def image(surf):
    buf=io.BytesIO(); surf.write_to_png(buf); buf.seek(0); return Image.open(buf).convert('RGBA')
def fill_square(c):
    g=cairo.LinearGradient(10,0,90,100); g.add_color_stop_rgb(0,*mul(.42)); g.add_color_stop_rgb(1,*mul(1.25))
    c.set_source(g); c.fill()
def diamond(c,cy):
    c.new_path(); c.move_to(50,cy-19); c.line_to(86,cy); c.line_to(50,cy+19); c.line_to(14,cy); c.close_path()
def stack(c,bold):
    c.set_line_join(cairo.LINE_JOIN_ROUND); c.set_line_cap(cairo.LINE_CAP_ROUND)
    for cy,col in ((63,sheet(.36)),(53.5,mul(.75)),(50,sheet(.62)),(40.5,mul(.75)),(37,sheet(1))):
        diamond(c,cy); c.set_source_rgb(*col); c.fill_preserve(); c.set_line_width(4); c.stroke()
    c.new_path(); c.move_to(35,37); c.line_to(46,43); c.line_to(64,29)
    c.set_source_rgb(*mul(.5)); c.set_line_width(9 if bold else 7.5); c.stroke()
def draw(s):
    surf,c=canvas(s); c.scale(s/100,s/100); r=24
    c.new_path(); c.arc(100-r,r,r,-math.pi/2,0); c.arc(100-r,100-r,r,0,math.pi/2); c.arc(r,100-r,r,math.pi/2,math.pi); c.arc(r,r,r,math.pi,1.5*math.pi); c.close_path()
    fill_square(c); stack(c,s<=32); return image(surf)
# Android 8+ adaptive icon, in two layers of 108 dp. Launchers show the middle 72 and cut it to
# their own shape, so the plum fills the whole background layer and the stack sits in the middle.
def adaptive(s,front):
    surf,c=canvas(s); c.scale(s/108,s/108); c.translate(18,18); c.scale(.72,.72)
    if front: stack(c,True)
    else: c.rectangle(-30,-30,160,160); fill_square(c)
    return image(surf)
# The notification icon: Android shows only its shape, in one colour.
def draw_stat(s):
    surf,c=canvas(s); c.scale(s/100,s/100); c.translate(0,3); c.set_source_rgb(1,1,1)
    c.set_line_join(cairo.LINE_JOIN_ROUND); c.set_line_cap(cairo.LINE_CAP_ROUND)
    c.new_path(); c.move_to(50,5); c.line_to(95,30); c.line_to(50,55); c.line_to(5,30); c.close_path(); c.fill()
    c.set_line_width(9)
    for y in (50,69): c.new_path(); c.move_to(8,y); c.line_to(50,y+22); c.line_to(92,y); c.stroke()
    c.set_operator(cairo.OPERATOR_CLEAR); c.new_path(); c.move_to(33,30); c.line_to(46,38); c.line_to(66,21); c.set_line_width(9); c.stroke()
    return image(surf)
if __name__=='__main__':
    draw(1024).save('assets/icon.png')
    sizes=[16,20,24,32,40,48,64,128,256]
    imgs=[draw(n) for n in sizes]
    imgs[-1].save('windows/runner/resources/app_icon.ico',sizes=[(n,n) for n in sizes],append_images=imgs[:-1])
    tray=[draw(n) for n in [16,24,32,48,64]]
    tray[-1].save('assets/tray.ico',sizes=[(n,n) for n in [16,24,32,48,64]],append_images=tray[:-1])
    res='android/app/src/main/res/'
    for k,m in {'mdpi':1,'hdpi':1.5,'xhdpi':2,'xxhdpi':3,'xxxhdpi':4}.items():
        draw_stat(int(24*m)).save(res+f'drawable-{k}/ic_stat_docket.png')
        draw(int(48*m)).save(res+f'mipmap-{k}/ic_launcher.png')  # Android 7 and older
        adaptive(int(108*m),True).save(res+f'mipmap-{k}/ic_launcher_foreground.png')
        adaptive(int(108*m),False).convert('RGB').save(res+f'mipmap-{k}/ic_launcher_background.png')
