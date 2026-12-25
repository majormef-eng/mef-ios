// Made from the android shaders (EyeView.kt, Onboarding.kt): the same picture on every phone.
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static float glmod(float a, float b) { return a - b * floor(a / b); }

struct Wave {
float2 uRes; float uTime; float2 uGaze; float uOpen; float uBass; float uPlaying; float3 uBrand; int uMode;
float fade(float a, float b, float x){ return 1.0-smoothstep(a,b,x); }
float hash(float2 p){ return fract(sin(dot(p,float2(127.1,311.7)))*43758.5453); }

// 0: the eye
float eyeField(float2 p, float2 iris, float open){
  float lid=0.50*(1.0-pow(abs(p.x)/1.02,2.2));
  float inside=fade(-0.03,0.02,abs(p.y)-lid*open);
  float rim=fade(0.0,0.06,abs(abs(p.y)-lid*open))*step(abs(p.x),1.0);
  float r=length(p-iris);
  float irisR=0.36;
  float pupilR=0.12+0.06*uBass;
  float ring=0.5+0.5*sin(atan2(p.y-iris.y,p.x-iris.x)*14.0+uTime*0.6);
  float irisInk=mix(0.55,0.95,ring)*fade(irisR-0.03,irisR,r);
  float pupil=fade(pupilR,pupilR+0.02,r);
  float white=0.34+0.08*sin(p.x*9.0+uTime*1.1)*cos(p.y*7.0-uTime*0.8);
  float eye=mix(white,irisInk,fade(irisR-0.02,irisR+0.02,r));
  eye=mix(eye,0.10,pupil);
  float glint=fade(0.0,0.07,length(p-iris-float2(-0.11,0.10)));
  eye=max(eye,glint);
  float d=length(p*float2(0.85,1.25));
  float aura=0.30*exp(-d*1.6)*(0.55+0.45*sin(d*18.0-uTime*(1.6+uPlaying*2.0)));
  return max(max(eye*inside,rim*0.85),aura*(1.0-inside));
}

// 3: a spiral galaxy that spins up with the music
float vortexField(float2 p){
  float r=length(p);
  float a=atan2(p.y,p.x);
  float arms=0.5+0.5*cos(3.0*(a-r*3.6)+uTime*(0.8+uPlaying*1.4));
  arms=arms*arms*arms;
  float disc=exp(-r*1.05)*fade(0.2,1.45,r);
  float core=exp(-r*r*14.0)*(0.9+uBass*0.4);
  float dust=0.12*fade(0.0,1.4,r);
  return clamp(arms*disc*1.25+core+dust,0.0,1.0);
}

// 4: a heart that beats
float heartField(float2 p){
  float beat=1.0+0.07*(0.5+0.5*sin(uTime*7.0))*uPlaying+uBass*0.16;
  float2 q=p/(0.62*beat);
  q.y+=0.18;
  float x=q.x, y=q.y;
  float a=x*x+y*y-1.0;
  float f=a*a*a-x*x*y*y*y;
  float inside=fade(-0.03,0.03,f);
  float shade=0.6+0.4*(0.5+0.5*sin(p.x*6.0+p.y*4.0+uTime*1.6));
  float d=length(p);
  float rings=0.26*exp(-d*1.3)*(0.5+0.5*sin(d*16.0-uTime*(1.4+uPlaying*2.4)));
  return max(inside*shade,rings*(1.0-inside));
}

// 1: a planet of dots, turning, lit from the top left
float planetField(float2 c){
  float3 ro=float3(0.0,0.0,-2.7);
  float3 rd=normalize(float3(c,1.9));
  float R=0.8+uBass*0.07;
  float b=dot(ro,rd);
  float cc=dot(ro,ro)-R*R;
  float h=b*b-cc;
  float d=length(c);
  if(h<0.0){
    float halo=exp(-max(d-0.58,0.0)*3.5)*step(0.52,d);
    return 0.24*halo*(0.5+0.5*sin(d*18.0-uTime*(1.5+uPlaying*2.0)));
  }
  float t=-b-sqrt(h);
  float3 n=normalize(ro+rd*t);
  float ang=uTime*(0.3+uPlaying*0.25)+uGaze.x*0.4;
  float cs=cos(ang), sn=sin(ang);
  float3 q=float3(cs*n.x+sn*n.z,n.y,-sn*n.x+cs*n.z);
  float tl=0.38;
  q=float3(q.x,q.y*cos(tl)-q.z*sin(tl),q.y*sin(tl)+q.z*cos(tl));
  float lon=atan2(q.z,q.x);
  float lat=asin(clamp(q.y,-1.0,1.0));
  float land=0.5+0.5*sin(lon*3.0+sin(lat*4.0)*1.6)*cos(lat*5.0+cos(lon*2.0));
  land=smoothstep(0.35,0.65,land);
  float light=clamp(dot(n,normalize(float3(-0.55,0.6,-0.6))),0.0,1.0);
  light=light*light;
  float rim=pow(1.0-abs(dot(n,rd)),2.5);
  return clamp(0.04+light*(0.2+0.8*land)+rim*0.6,0.0,1.0);
}

// 2: an ocean of lights. Every row of dots lies on the water: it is lifted by the waves, comes toward
// you and grows smaller and denser up to the horizon.
float swell(float x, float z){
  return 0.5*sin(x*1.7+uTime*0.9+z*0.6)+0.3*sin(z*2.3-x*0.8+uTime*1.35)+0.2*sin(x*3.9-z*1.6-uTime*1.9);
}
float4 ocean(float2 uv){
  float px=2.25/uRes.y, horizon=0.36, f=1.5, r=1.078;
  float amp=0.15+0.10*uBass;
  float y=uv.y-horizon;
  float3 light=mix(uBrand,float3(1.0),0.3);
  // the glow behind the edge of the water, and its path on the waves
  float glow=exp(-abs(y)*(y>0.0?3.4:8.0))*exp(-uv.x*uv.x*0.9)*(0.30+0.22*uBass);
  float3 c=uBrand*glow+light*exp(-abs(y)*46.0)*exp(-uv.x*uv.x*1.5)*0.34;
  if(y>0.03){
    float2 g=uv*17.0, cell=floor(g);
    float s=hash(cell);
    float2 at=float2(hash(cell+7.0),hash(cell+13.0))*0.6+0.2;
    c+=light*step(0.93,s)*(1.0-smoothstep(0.0,0.09,length(fract(g)-at)))*(0.3+0.5*(0.5+0.5*sin(uTime*1.7+s*90.0)));
  }
  if(y<0.22){
    float shift=uTime*(0.55+0.5*uPlaying), lr=log(r);
    float row=floor(log(f/max(-y,0.05))/lr+shift+0.5);
    for(int k=-5;k<=5;k++){
      float i=row+float(k);
      float z=exp((i-shift)*lr);
      if(z<0.62 || z>24.0) continue;
      float dx=0.085, half_=glmod(i,2.0)*0.5;
      float x=(floor(uv.x*z/f/dx+half_)+0.5-half_)*dx;
      float h=swell(x,z+uTime*0.25);
      float2 q=float2(x*f/z,horizon+(h*amp-1.0)*f/z);
      float crest=clamp(h*0.62+0.5,0.0,1.0); crest*=crest;
      float gap=dx*f/z, rad=gap*(0.11+0.17*crest);
      float seen=min(1.0,rad/(0.55*px));
      float d=length(uv-q), edge=max(rad,0.55*px);
      float ink=(1.0-smoothstep(edge-0.4*px,edge+0.6*px,d))*seen+0.32*crest*exp(-d*d/(gap*gap*0.10));
      float far=exp(-z*0.10)*(1.0-smoothstep(13.0,24.0,z))*smoothstep(0.62,0.85,z);
      c+=mix(uBrand,float3(1.0),0.65*crest)*ink*far*(0.20+0.95*crest);
    }
  }
  c=c/(1.0+c*0.25);
  return float4(c,clamp(max(c.r,max(c.g,c.b)),0.0,1.0));
}

// Polar coordinates fold the gold band into eight identical jewelled points.
float2 crown(float3 p) {
  float a=atan2(p.z,p.x)+0.8*sin(uTime*0.78);
  float r=length(p.xz);
  float arc=glmod(a+0.392699,0.785398)-0.392699;
  float2 q=r*float2(cos(arc),sin(arc));
  float top=0.08+0.46*pow(max(0.,1.-abs(arc)*2.54648),2.);
  float shell=max(abs(r-0.625-0.21*p.y)-0.038,max(p.y-top,-0.42-p.y));
  float rim=min(length(float2(r-0.55,p.y+0.4))-0.053,length(float2(r-0.589,p.y+0.235))-0.031);
  float ball=length(float3(q.x-0.736,q.y,p.y-0.54))-0.063;
  float gem=length(float3(q.x-0.641,q.y,p.y+0.052)*float3(1.,1.,0.79))-0.097;
  float metal=min(min(shell,rim),ball);
  return float2(min(metal,gem),step(gem,metal));
}
float4 royal(float2 uv) {
  float3 ro=float3(0.,0.86,3.2);
  float3 rd=normalize(float3(uv.x,uv.y-0.87,-3.2));
  float t=2.1;
  float3 p;
  float2 m;
  for(int i=0;i<72;i++) {
    p=ro+t*rd;
    m=crown(p);
    if(m.x<0.002 || t>4.6) break;
    t+=m.x*0.52;
  }
  if(t>4.6 || m.x>0.006) return float4(0.);
  float2 e=float2(0.002,0.);
  float3 n=normalize(float3(crown(p+e.xyy).x-crown(p-e.xyy).x,
    crown(p+e.yxy).x-crown(p-e.yxy).x,crown(p+e.yyx).x-crown(p-e.yyx).x));
  float3 refl=reflect(rd,n);
  float strip=pow(max(0.,cos(8.*refl.x+3.*refl.y)),10.);
  float light=max(0.,dot(n,normalize(float3(-0.5,0.8,0.7))));
  float3 base=mix(float3(1.,0.58,0.12),float3(0.86,0.026,0.22),m.y);
  float3 c=base*(0.29+light+strip*0.65)+float3(1.,0.92,0.7)*pow(strip,3.)*0.7;
  return float4(c,1.);
}

// Intersect the camera ray with each tier of the conifer, then shade its radial branches.
float4 firTree(float2 uv) {
  float2 p=uv*1.04;
  float3 rgb=float3(0.);
  float alpha=0.;
  float angle=uTime*0.21;
  float drift=0.012*sin(uTime*1.4);
  p.x-=drift*p.y;
  float snow=length((p-float2(0.,-0.88))*float2(1.,6.8));
  if(snow<0.83) {
    rgb=mix(float3(0.39,0.56,0.75),float3(0.97,1.,1.),smoothstep(0.,0.8,snow));
    alpha=1.-smoothstep(0.67,0.83,snow);
  }
  if(abs(p.x)<0.085 && p.y>-.91 && p.y<-.58) {
    rgb=float3(.45,.22,.1)*(.8+2.*p.x); alpha=1.;
  }
  for(int i=0;i<8;i++){
    float k=float(i);
    float h=p.y+.76-k*.184;
    float radius=.74-k*.078;
    if(h<-.1 || h>.48 || abs(p.x)>radius+.08) continue;
    float r=max(.001,radius*(1.-h/.49));
    float a=asin(clamp(p.x/r,-1.,1.))+angle+k*1.73;
    float branch=.5+.5*cos(13.*a+2.*sin(4.*a)+h*4.);
    float needles=.5+.5*sin(103.*a+sin(h*84.)+3.*sin(29.*a));
    float lip=h+.06*branch+.02*needles;
    r+=.047*branch+.017*needles;
    if(lip<0. || abs(p.x)>r) continue;
    float z=sqrt(max(0.,r*r-p.x*p.x));
    float3 normal=normalize(float3(p.x, r*.56, z));
    float lit=max(0.,dot(normal,normalize(float3(-.6,.8,.42))));
    rgb=mix(float3(.013,.085,.09),float3(.05,.46,.30),lit*(.26+.6*branch+.14*needles));
    float frost=1.-smoothstep(.023,.06,abs(lip-.034)+.015*needles);
    rgb=mix(rgb,float3(.62,.81,.99)*(.68+.38*lit),frost);
    float garland=h-.067-.051*cos(a*3.);
    float2 lamp=float2((fract(a*1.95)-.5)*r*.52,garland);
    float dist=length(lamp);
    float3 glow=mix(float3(1.,.15,.15),float3(1.,.75,.24),step(0.,cos(6.*a)));
    rgb+=glow*(exp(-dist*34.)*(1.3+uBass)+.42*exp(-abs(garland)*250.));
    float bauble=length(float2((fract(a*.79+.3)-.5)*r*1.24,h-.133));
    if(bauble<.036) rgb=mix(glow,float3(1.,.96,.78),pow(1.-bauble/.036,3.));
    alpha=1.;
  }
  float2 star=p-float2(0.,.878);
  float ray=.089+.042*cos(5.*atan2(star.x,star.y));
  float shine=1.-smoothstep(ray,ray+.009,length(star));
  float halo=exp(-length(star)*12.);
  alpha=max(alpha,max(shine,halo));
  rgb=mix(rgb,float3(1.,.78,.26),shine)+float3(1.,.63,.16)*halo;
  return float4(rgb*alpha,alpha);
}

float4 run(float2 at){
  float2 uv=(at-0.5*uRes)/uRes.y*2.25;
  if(uMode==5 || uMode==6) {
    uv*=uRes.y/min(uRes.x,uRes.y);
    return uMode==5?firTree(uv):royal(uv);
  }
  if(uMode==2) return ocean(uv);
  float ink;
  float2 local;
  if(uMode==1){
    // a true 3D scene: a halftone grid on the screen, each dot sampling the scene
    float density=20.0;
    float2 cell=floor(uv*density);
    local=fract(uv*density)-0.5;
    float2 c=(cell+0.5)/density;
    ink=planetField(c/1.12);
  } else {
    // the others live on a plane that turns in 3D toward where it looks
    float ax=uGaze.y*0.35, ay=-uGaze.x*0.45;
    float3 ro=float3(0.0,0.0,-2.4); float3 rd=normalize(float3(uv,2.4));
    float3x3 rx=float3x3(1.0,0.0,0.0, 0.0,cos(ax),-sin(ax), 0.0,sin(ax),cos(ax));
    float3x3 ry=float3x3(cos(ay),0.0,sin(ay), 0.0,1.0,0.0, -sin(ay),0.0,cos(ay));
    float3x3 R=ry*rx;
    float3 n=R*float3(0.0,0.0,-1.0);
    float t=-dot(ro,n)/dot(rd,n);
    float3 hit=ro+rd*t;
    float2 p=(transpose(R)*hit).xy;
    float density=24.0;
    float2 cell=floor(p*density);
    local=fract(p*density)-0.5;
    float2 c=(cell+0.5)/density;
    if(uMode==3) ink=vortexField(c);
    else if(uMode==4) ink=heartField(c);
    else ink=eyeField(c,uGaze*float2(0.42,0.20),uOpen);
    ink*=0.85+0.15*hash(cell+floor(uTime*0.5));
  }
  float rad=0.47*sqrt(clamp(ink,0.0,1.0));
  float spot=fade(rad-0.08,rad,length(local));
  float light=0.55+0.45*clamp(spot,0.0,1.0);
  float3 col=uBrand*light;
  float a=spot*smoothstep(0.0,0.06,ink);
  return float4(col*a,a);
}
};

[[ stitchable ]] half4 wave(float2 position, half4 color, float4 bounds, float time, float2 gaze, float open, float bass, float playing, half4 brand, float mode) {
    Wave w;
    w.uRes = bounds.zw; w.uTime = time; w.uGaze = gaze; w.uOpen = open; w.uBass = bass; w.uPlaying = playing;
    w.uBrand = float3(brand.rgb); w.uMode = int(mode);
    return half4(w.run(float2(position.x, bounds.w - position.y)));
}

struct Intro {
float2 res; float time; float page; float4 brand;
float hash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

float noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash(i);
    float b = hash(i + float2(1.0, 0.0));
    float c = hash(i + float2(0.0, 1.0));
    float d = hash(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 5; i++) { v += a * noise(p); p = p * 2.03 + float2(1.7, 9.2); a *= 0.5; }
    return v;
}

float3 tint(float k) {
    float3 violet = float3(0.48, 0.36, 1.0);
    float3 sky = float3(0.25, 0.8, 1.0);
    float s = 0.5 + 0.5 * sin(k);
    return mix(mix(brand.rgb, violet, float(s)), sky, float(0.25 * (0.5 + 0.5 * cos(k * 0.7))));
}

float3 lights(float2 uv, float t) {
    float3 col = float3(0.0);
    for (int i = 0; i < 7; i++) {
        float fi = float(i);
        float2 c = float2(sin(t * 0.31 + fi * 1.73) * 0.55, cos(t * 0.23 + fi * 2.31) * 0.75 - 0.2);
        float d = length(uv - c);
        col += tint(fi * 0.9 + t * 0.15) * float(0.03 / (d * d + 0.025));
    }
    return col * 0.32;
}

float3 waves(float2 uv, float t) {
    float2 c = float2(0.0, -0.25);
    float2 q = uv - c;
    float d = length(q);
    float wobble = fbm(q * 2.0 + t * 0.2) * 0.25;
    float rings = 0.5 + 0.5 * sin((d + wobble) * 22.0 - t * 2.6);
    rings = pow(rings, 6.0);
    float fade = exp(-d * 1.6);
    float core = 0.05 / (d * d + 0.04);
    return tint(d * 4.0 - t * 0.6) * float(rings * fade * 1.4) + brand.rgb * float(core * 0.35);
}

float3 lyricLines(float2 uv, float t) {
    float y = uv.y * 6.0 + 1.0;
    float row = floor(y);
    float f = fract(y);
    float bar = smoothstep(0.42, 0.30, abs(f - 0.5));
    float len = 0.35 + 0.6 * hash(float2(row, 3.0));
    float x = (uv.x + 1.0) * 0.5;
    float inside = step(0.06, x) * step(x, 0.06 + len);
    // words: gaps along the bar
    float wordGap = step(0.12, fract(x * (6.0 + 4.0 * hash(float2(row, 7.0))) + hash(float2(row, 1.0))));
    // the sung line moves down the screen; on it, light runs left to right
    float sung = fract(t * 0.18) * 6.0 - 2.0;
    float active = 1.0 - smoothstep(0.0, 1.2, abs(row - floor(sung)));
    float front = fract(sung);
    float lit = smoothstep(front * (len + 0.1), front * (len + 0.1) - 0.08, x - 0.06);
    float3 dim = float3(0.13, 0.12, 0.16);
    float3 on = mix(float3(1.0), brand.rgb, float(0.35));
    float3 col = mix(dim, on, float(lit * active));
    float glow = active * exp(-abs(x - 0.06 - front * (len + 0.1)) * 18.0) * bar;
    return col * float(bar * inside * wordGap) + brand.rgb * float(glow * 0.9) + lights(uv * 0.8, t) * 0.25;
}

float3 falling(float2 uv, float t) {
    float3 col = float3(0.0);
    float2 g = uv * float2(7.0, 7.0);
    float colId = floor(g.x);
    float speed = 0.4 + 0.6 * hash(float2(colId, 2.0));
    float y = g.y + t * speed * 2.0 + hash(float2(colId, 5.0)) * 10.0;
    float2 cell = float2(fract(g.x) - 0.5, fract(y) - 0.5);
    float id = hash(float2(colId, floor(y)));
    float d = length(cell * float2(1.0, 0.7));
    float note = smoothstep(0.22, 0.12, d) * step(0.55, id);
    float trail = smoothstep(0.08, 0.0, abs(cell.x)) * smoothstep(-0.5, 0.4, cell.y) * step(0.55, id) * 0.35;
    col += tint(colId + t * 0.3) * float(note + trail);
    // the shelf they land on
    float shelf = exp(-abs(uv.y - 0.85) * 30.0) * (0.6 + 0.4 * sin(uv.x * 20.0 + t * 3.0));
    return col + brand.rgb * float(shelf * 0.6) + lights(uv, t) * 0.2;
}

float3 flow(float2 uv, float t) {
    float beat = pow(0.5 + 0.5 * sin(t * 6.283 * 1.6), 8.0);
    float2 q = float2(fbm(uv * 1.5 + t * 0.12), fbm(uv * 1.5 - t * 0.1 + 4.0));
    float n = fbm(uv * 2.0 + q * 2.5 + t * 0.15);
    float3 col = tint(n * 6.0 + t * 0.5) * float(0.35 + 0.9 * n * n);
    float pulse = exp(-length(uv - float2(0.0, -0.2)) * (3.0 - beat * 1.2));
    return col + brand.rgb * float(pulse * (0.25 + beat * 0.5));
}

float3 aurora(float2 uv, float t) {
    float a = 0.0;
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float band = uv.y + 0.35 - 0.25 * fi + 0.18 * sin(uv.x * (2.0 + fi) + t * (0.4 + 0.15 * fi)) + 0.1 * fbm(uv * 3.0 + t * 0.1);
        a += exp(-band * band * 40.0) * (0.6 - fi * 0.12);
    }
    return tint(uv.x * 2.0 + t * 0.2) * float(a) + lights(uv, t) * 0.3;
}

float3 scene(float m, float2 uv, float t) {
    if (m < 0.5) return lights(uv, t);
    if (m < 1.5) return waves(uv, t);
    if (m < 2.5) return lyricLines(uv, t);
    if (m < 3.5) return falling(uv, t);
    if (m < 4.5) return flow(uv, t);
    return aurora(uv, t);
}

float4 run(float2 fragCoord) {
    float2 uv = (fragCoord - 0.5 * res) / res.x * 2.0;
    uv.y -= 0.35;
    float m = clamp(page, 0.0, 5.0);
    float a = floor(m);
    float k = smoothstep(0.0, 1.0, m - a);
    // the outgoing scene swirls away while the next one comes in
    float2 swirl = uv * (1.0 + k * 0.25);
    float3 col = mix(scene(a, swirl, time), scene(min(a + 1.0, 5.0), uv * (1.25 - k * 0.25), time), float(k));
    col = col / (1.0 + col);           // soft highlights
    col = pow(col, float3(0.9));
    float vignette = 1.0 - 0.55 * dot(uv * float2(0.7, 0.45), uv * float2(0.7, 0.45));
    float grain = (hash(fragCoord + fract(time) * 100.0) - 0.5) * 0.035;
    return float4(col * float(vignette) + float(grain), 1.0);
}

};

[[ stitchable ]] half4 intro(float2 position, half4 color, float4 bounds, float time, float page, half4 brand) {
    Intro s;
    s.res = bounds.zw; s.time = time; s.page = page; s.brand = float4(brand);
    return half4(s.run(position));
}
