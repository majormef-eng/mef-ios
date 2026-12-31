// Made by field.py out of field.glsl: change it there.
#include <metal_stdlib>
using namespace metal;
struct FieldUniforms { float4 brand; float2 size; float time, bass, kick, play, blend, snow, hero, sea; int from, to; };
#define ARG , constant FieldUniforms& un
#define PASS , un
#define OUT thread
#define uTime un.time
#define uBass un.bass
#define uKick un.kick
#define uPlay un.play
#define uBlend un.blend
#define uSnow un.snow
#define uHero un.hero
#define uSize un.size
#define uFrom un.from
#define uTo un.to
#define uBrand un.brand.rgb
#define PI 3.14159265
#define vec2 float2
#define vec3 float3
#define vec4 float4
#define floatBitsToUint(x) as_type<uint>(x)
#define mat2 float2x2
static float mod(float a,float b){ return a-b*floor(a/b); }
static float2x2 rot(float a){ float c=cos(a),s=sin(a); return float2x2(float2(c,s),float2(-s,c)); }
// One matter: sixteen thousand lights that gather into a planet, a galaxy, a heart, an eye or a tree and fly from one
// into another. The same text runs on the iPhone (field.py makes Field.metal out of it), on Android and in the test page.
static float h1(float n){uint x=floatBitsToUint(n)*0x9E3779B9u;x^=x>>16;x*=0x85EBCA6Bu;x^=x>>13;x*=0xC2B2AE35u;x^=x>>16;return float(x>>8)/16777216.;}
struct P{vec3 at;vec3 col;float size;float a;};
static vec3 white(float k ARG){return mix(uBrand,vec3(1.),k);}
static P planet(int i ARG){
  float f=float(i)+.5; P o;
  if(i<10400){
    float y=1.-2.*f/10400.; float r=sqrt(1.-y*y), t=f*2.39996323;
    vec3 n=vec3(cos(t)*r,y,sin(t)*r); vec3 q=n; q.xz=rot(uTime*.16)*q.xz;
    float land=smoothstep(-.1,.35,sin(n.x*3.1+n.y*2.)*cos(n.z*2.7-n.y*3.3)+.5*sin(n.y*7.+n.x*4.));
    q.yz=rot(.38)*q.yz;
    float light=clamp(dot(q,normalize(vec3(-.6,.55,.55))),0.,1.);
    float rim=pow(1.-abs(q.z),3.);
    o.at=q*(1.+uBass*.05+land*.018); o.a=smoothstep(-.12,.02,q.z)*(.10+light*(.45+.95*land)+rim*.45*(.25+light)); o.size=.60+.55*light*land; o.col=white(.45*light*light*light PASS);
  } else {
    float k=(f-10400.)/5600.; float s=h1(f), a=f*2.39996323+uTime*(.22/(1.+k));
    float r=1.30+.52*k; float gap=1.-.85*smoothstep(.05,.0,abs(k-.56));
    vec3 q=vec3(cos(a)*r,(s-.5)*.012,sin(a)*r); q.xy=rot(.34)*q.xy; q.yz=rot(.30)*q.yz;
    float hid=1.-step(length(q.xy),1.02)*step(q.z,0.);
    float shade=mix(.25,1.,smoothstep(-.2,.6,dot(normalize(q.xy+1e-4),vec2(-.7,.5))+.6));
    o.at=q; o.a=(.5+.7*s)*gap*hid*shade*(.72+.28*sin(k*60.)); o.size=.5+.34*s; o.col=white(.12 PASS);
  }
  o.at*=.70; return o;
}
static P heart(int i ARG){
  P o; float row=floor(float(i)/160.), col=float(i)-row*160.; float th=(row+.5)/100.*PI, u=(col+.5*mod(row,2.))/160.*2.*PI;
  // the outline of a heart inflated to both sides, covered with even rows of lights
  float su=sin(u), x=16.*su*su*su, y=13.*cos(u)-5.*cos(2.*u)-2.*cos(3.*u)-cos(4.*u)+2.5;
  float k=pow(sin(th),.62), z=cos(th)*7.4;
  vec3 q=vec3(x*k,y*k,z)/16.5;
  float beat=uPlay*.035*pow(.5+.5*sin(uTime*7.),6.)+.09*uKick+uBass*.06;
  vec3 n=normalize(vec3(x/17.*sin(th),y/15.*sin(th),cos(th)*1.25)); q*=1.+beat;
  float a=.5*sin(uTime*.5)-.15; q.xz=rot(a)*q.xz; n.xz=rot(a)*n.xz; q.yz=rot(-.12)*q.yz; n.yz=rot(-.12)*n.yz;
  float light=clamp(dot(n,normalize(vec3(-.4,.6,.7)))*.85+.15,0.,1.); float rim=pow(clamp(1.-abs(n.z),0.,1.),2.2);
  float gloss=pow(clamp(dot(n,normalize(vec3(-.3,.42,.85))),0.,1.),22.);
  o.at=q*.80+vec3(0.,-.02,0.); o.a=(.16+1.05*light*light+.6*rim+.9*gloss)*smoothstep(-.12,.10,n.z)*(.35+.65*smoothstep(.0,.35,k)); o.size=.5+.5*light+.4*gloss; o.col=white(.75*gloss+.12*light PASS); return o;
}
static P galaxy(int i ARG){
  float f=float(i)+.5; P o; float s=h1(f), s2=h1(f+20001.), s3=h1(f+40003.);
  float r=pow(s,1.55)*1.75; float arm=floor(s2*3.)*2.*PI/3.; float spread=(s3+h1(f+2.2)+h1(f+4.4)-1.5)*(.55+.25*r);
  float a=arm+log(r+.16)*2.7+spread*.8-uTime*.22;
  float bulge=exp(-r*r*16.);
  vec3 q=vec3(cos(a)*r,(h1(f+6.6)-.5)*(.05+.34*bulge),sin(a)*r); q*=1.+uBass*.05;
  q.yz=rot(1.02)*q.yz; q.xy=rot(-.28)*q.xy;
  float core=exp(-r*3.4);
  o.at=q*1.02; o.a=(.30+.45*core+1.1*exp(-abs(spread)*4.)*exp(-r*.75)); o.a*=.7+.3*sin(uTime*1.3+s*90.); o.size=.58+.3*core+(h1(f+60011.)>.992?1.2:0.); o.col=mix(white(.05 PASS),vec3(1.,.93,.86),clamp(core*1.25,0.,1.)); return o;
}
static P eye(int i ARG){
  float f=float(i)+.5; P o; vec2 look=vec2(sin(uTime*.63)*.16+.05*sin(uTime*1.7),cos(uTime*.8)*.05);
  float blink=smoothstep(0.,.13,abs(mod(uTime,5.8)-2.));
  float pupil=.155+.05*uBass+.03*uKick;
  vec2 q; float lid;
  if(i<11200){
    // fibres of the iris
    float fib=floor(f/56.); float ang=fib/200.*2.*PI; float k=(f-fib*56.)/56.; float r=mix(pupil,.50,pow(k,.8));
    ang+=.05*sin(k*5.+fib*.7+uTime*.4)*k;
    q=vec2(cos(ang),sin(ang))*r; float ring=smoothstep(.84,1.,k); float ripple=.55+.45*sin(fib*2.7+k*5.-uTime*.6);
    o.a=(.35+1.05*ripple*(1.-ring*.7))*(.6+.8*exp(-abs(k-.24)*7.)); o.col=white(.55*exp(-abs(k-.2)*6.) PASS); o.size=.66;
    float glint=smoothstep(.12,.02,length(q-vec2(-.17,.19))); o.a+=glint; o.col=mix(o.col,vec3(1.),glint); q+=look;
    o.at.z=.06;
  } else {
    // lids: two calm arcs made of many fine lines
    float k=(f-11200.)/4800.; float line=floor((f-11200.)/300.); float x=(mod(f-11200.,300.)+.0)/300.*2.-1.; float up=line<9.?1.:-1.; if(up<0.)line-=9.;
    float open=(up>0.?.56:.44)*blink+.015; float w=1.12+line*.035;
    float y=up*(open+line*(up>0.?.045:.03))*pow(max(0.,1.-x*x),.78)*(1.)+.05*x*x;
    q=vec2(x*w,y-.02); o.a=(.85*exp(-line*.42))*(.35+.65*(1.-x*x))*1.3; o.col=white(.4*exp(-line*.4) PASS); o.size=.66; o.at.z=0.;
  }
  if(i<11200){ float x=clamp(q.x/1.12,-1.,1.); float top=.56*blink*pow(max(0.,1.-x*x),.78)+.05*x*x-.02, bot=-.44*blink*pow(max(0.,1.-x*x),.78)+.05*x*x-.02; o.a*=smoothstep(0.,.03,top-q.y)*smoothstep(0.,.03,q.y-bot); }
  o.at.xy=q*1.08; return o;
}
static P tree(int i ARG){
  float f=float(i)+.5; P o; float s=h1(f), s2=h1(f+5.1), s3=h1(f+8.8); float spin=uTime*.22; vec3 q;
  float top=1.0, low=-.92;
  if(i<9800){
    // boughs: each tier hangs in an arc, needles are fine lights
    float tier=floor(pow(s,.62)*11.); float R=.10+.62*(tier+.6)/11.; float y0=mix(top-.12,low+.16,(tier+.4)/11.);
    float a=s2*2.*PI; float k=sqrt(s3); float lobe=.86+.14*cos(a*(7.+tier)+tier*1.7);
    float r=R*k*lobe; float droop=.19*k*k*(.6+.4*R/.7); q=vec3(cos(a+spin)*r,y0-droop+(h1(f+2.)-.5)*.035,sin(a+spin)*r);
    float tip=smoothstep(.55,1.,k); float front=smoothstep(-.5,.45,q.z/max(R,.05));
    o.a=(.24+1.05*tip*tip)*(.14+.86*front); o.size=.62+.34*tip; o.col=white(.45*tip*front*tip PASS);
  } else if(i<14200){
    // the garland: one thread of warm light wound from the star to the ground, running down with the music
    float k=(f-9800.)/4400.; float a=k*2.*PI*7.5; float R=.05+.665*pow(k,.92); float bulb=step(.90,fract(f/22.));
    float jit=bulb>0.?0.:(s-.5)*.018;
    q=vec3(cos(a+spin)*(R+jit),mix(top-.10,low+.06,k)-.03+.02*sin(a*6.)+jit,sin(a+spin)*(R+jit));
    float run=pow(.5+.5*sin(k*46.-uTime*2.6),4.); float front=smoothstep(-.35,.3,q.z);
    o.a=(bulb>0.?(.65+.6*run+.5*uKick):.30+.25*run)*(.07+.93*front); o.size=bulb>0.?1.7+.8*run+uKick:.6; o.col=bulb>0.?mix(vec3(1.,.80,.52),vec3(1.),.35*run):vec3(1.,.78,.55);
  } else if(i<14700){
    // the star: a small burst of thin rays
    float ray=floor(s*8.); float a=ray*PI/4.; float len=(mod(ray,2.)<.5?.17:.085)*(1.+.12*sin(uTime*2.)+.3*uKick); float k=pow(s2,1.7);
    q=vec3(cos(a)*k*len,top+sin(a)*k*len,0.); o.a=1.15*(1.-k)+.12; o.size=.55+1.1*(1.-k); o.col=mix(vec3(1.,.82,.55),vec3(1.),1.-k);
  } else {
    // light lying on the snow
    float r=pow(s,.6)*1.15; float a=s2*2.*PI+spin*.3; q=vec3(cos(a)*r,low-.03,sin(a)*r); o.a=.7*exp(-r*2.)+.10*exp(-r); o.size=.6; o.col=mix(vec3(1.,.85,.66),white(.5 PASS),clamp(r,0.,1.));
  }
  q.yz=rot(.13)*q.yz; o.at=q*.92+vec3(0.,-.02,0.); return o;
}
// 2: the lights the ocean is made of, on their way from it and back into it
static P sea(int i ARG){
  P o; float row=floor(float(i)/160.), col=float(i)-row*160.; float z=.7+row*.075, x=(col-79.5+.5*mod(row,2.))*.085;
  float h=.5*sin(x*1.7+uTime*.9+z*.6)+.3*sin(z*2.3-x*.8+uTime*1.35);
  o.at=vec3(x*1.5/z,(h*.15-1.)*1.5/z+.25,0.); o.a=.55*exp(-z*.10)*(.3+.7*clamp(h*.62+.5,0.,1.)); o.size=.9/z+.35; o.col=white(.2 PASS); return o;
}
// A trefoil, an undulating flower and a double spiral. Cross sections turn
// with the tangent to the spine. Derivatives and normals stay in object space.
static P sculpture(int m,int i ARG){
  P o;
  float row=floor(float(i)/40.), col=mod(float(i),40.);
  float a=(row+.15*mod(col,2.))*2.*PI/400., b=col*2.*PI/40.;
  float r=.426+.183*cos(3.*a), dr=-.549*sin(3.*a), t=2.*a, dt=2.;
  float z=.242*sin(3.*a), dz=.726*cos(3.*a), width=.114+.009*sin(6.*a-uTime*1.5);
  if(m==7){
    float sweep=5.*a+uTime*.31;
    t=a; dt=1.; r=.482+.168*cos(sweep); dr=-.84*sin(sweep);
    z=.154*sin(sweep); dz=.77*cos(sweep); width=.141+.046*cos(sweep);
  }
  if(m==8){
    float helix=3.*a+uTime*.52;
    r=.526+.141*cos(helix); dr=-.423*sin(helix); t=2.*a; dt=2.;
    z=.203*sin(helix); dz=.609*cos(helix); width=.067;
  }
  vec3 ray=vec3(cos(t),sin(t),0.), axis=vec3(-sin(t),cos(t),0.);
  vec3 centre=ray*r+vec3(0.,0.,z);
  vec3 tangent=normalize(dr*ray+r*dt*axis+vec3(0.,0.,dz));
  vec3 up=normalize(cross(tangent,ray)), sideAxis=cross(up,tangent);
  vec3 n=sideAxis*cos(b)+up*sin(b);
  vec3 q=centre+n*width*(1.+.18*uKick+.27*uBass);
  float turn=.215*uTime, pitch=.32+.23*sin(.47*uTime);
  q.yz=rot(pitch)*q.yz; n.yz=rot(pitch)*n.yz;
  q.xy=rot(turn)*q.xy; n.xy=rot(turn)*n.xy;
  vec3 lamp=normalize(vec3(-.55,.67,.79));
  float lit=max(0.,dot(n,lamp)), facing=smoothstep(-.12,.45,n.z);
  float gleam=pow(max(0.,dot(n,normalize(lamp+vec3(0.,0.,1.)))),18.);
  float stripe=pow(.5+.5*cos(5.*a-2.3*uTime),12.);
  o.at=q*(1.05+.07*uBass);
  o.size=1.17+.55*lit+.28*stripe;
  o.a=(.05+.95*facing)*(.32+.41*lit+.61*gleam+.23*stripe)*(.85+.42*q.z);
  o.col=white(.04+.18*lit+.68*gleam PASS);
  return o;
}
static P make(int m,int i ARG){ if(m>=6)return sculpture(m,i PASS); if(m==1)return planet(i PASS); if(m==2)return sea(i PASS); if(m==3)return galaxy(i PASS); if(m==4)return heart(i PASS); if(m==5)return tree(i PASS); return eye(i PASS); }
// where a figure stands above the title of the home page: below the signs at the top, never under them
static vec3 place(int m){ if(m>=6)return vec3(0.,.01,.96); if(m==1)return vec3(.32,.05,1.04); if(m==3)return vec3(.14,.03,1.08); if(m==4)return vec3(0.,0.,.78); if(m==5)return vec3(.46,-.08,.80); if(m==0)return vec3(0.,0.,.90); return vec3(0.,0.,1.); }
// one light: its place on the screen, its size in pixels, its colour. After the figure come the flakes.
static void light(int i ARG,thread vec2& at,thread float& px,thread vec4& ink){
  float unit=uSize.y/440.*2.;
  if(i>=16000){
    // three depths of snow: a fine crisp haze far away, clear flakes, and a few large soft ones in front of the eye
    float f=float(i), kind=h1(f), s=h1(f+301.), k=h1(f+607.), fine=min(uSize.y,uSize.x*1.2)/220.;
    bool front=kind>.945, mid=kind>.55&&!front;
    float deep=front?1.:mid?.45+.35*s:.12+.25*s;
    float y=fract(k-uTime*(.035+.085*deep)), way=uTime*(.25+.5*h1(f+911.))+f;
    float x=fract(h1(f+1201.)+.012*uTime*(.4+deep))*2.-1.;
    at=vec2(x*1.08+(.02+.05*deep)*sin(way)+.012*sin(way*2.7),y*2.3-1.15);
    px=fine*(front?3.6+3.2*s:mid?1.05+.8*s:.5+.4*s);
    float a=front?.07+.06*s:mid?.72+.25*s:.30+.32*s;
    ink=vec4(vec3(.96,.98,1.)*a*smoothstep(-1.05,-.35,at.y)*uSnow,front?2.:1.); return;
  }
  P a=make(uTo,i PASS); vec3 w=mix(vec3(0.,0.,1.),place(uTo),uHero);
  if(uTo==2) a.a*=1.-smoothstep(.55,1.,uBlend);
  if(uBlend<1.){
    P b=make(uFrom,i PASS); vec3 v=mix(vec3(0.,0.,1.),place(uFrom),uHero);
    if(uFrom==2) b.a*=smoothstep(0.,.25,uBlend);
    float d=h1(float(i)+.7)*.35, k=smoothstep(d,d+.65,uBlend); vec3 way=(vec3(h1(float(i)),h1(float(i)+90001.),h1(float(i)+170003.))-.5)*1.1*sin(k*PI);
    a.at=mix(b.at,a.at,k)+way; a.col=mix(b.col,a.col,k); a.size=mix(b.size,a.size,k); a.a=mix(b.a,a.a,k); w=mix(v,w,k);
  }
  if(uBrand.x<0.){
    float phase=uBrand.x< -1.5?uTime*.82:3.25*a.at.x+1.83*a.at.y+.66*a.at.z;
    vec3 hue=.64+.36*cos(vec3(phase,phase-2.094,phase+2.094));
    a.col=mix(hue,vec3(1.),.145*smoothstep(.38,1.,a.col.y));
  }
  float z=3.4-a.at.z; vec2 p=a.at.xy*3.4/z;
  float side=min(uSize.x,uSize.y)/uSize.y; vec2 q=vec2(p.x*uSize.y/uSize.x,p.y);
  // the figure keeps its size on a tall and on a wide place alike
  at=(q*.92*side)*w.z+vec2(w.x,w.y); if(uTo==2&&uBlend>=1.) a.a=0.;
  px=unit*a.size*side*w.z*1.1*3.4/z; float full=max(px,1.7); a.a*=min(1.,px/1.7); px=full; ink=vec4(a.col*clamp(a.a,0.,1.4),1.);
}

struct Light { float4 pos [[position]]; float size [[point_size]]; float4 ink; float px; };
vertex Light fieldVertex(uint id [[vertex_id]], constant FieldUniforms& u [[buffer(0)]]) {
  float2 at; float px; float4 ink;
  light(int(id),u,at,px,ink);
  return { float4(at,0.0,1.0), max(px,1.7), ink, px };
}
fragment float4 fieldFragment(Light in [[stage_in]], float2 at [[point_coord]]) {
  float d=length(at*2.0-1.0), edge=min(1.0,3.0*in.ink.a/max(in.size,1.0));
  if(in.ink.a>1.01) edge=1.0;
  float k=1.0-smoothstep(1.0-edge,1.0,d);
  return float4(in.ink.rgb*k,1.0);
}

struct Whole { float4 pos [[position]]; float2 uv; };
vertex Whole wholeVertex(uint i [[vertex_id]]) {
  float2 p=float2((i&1)?1.0:-1.0,(i&2)?1.0:-1.0);
  return { float4(p,0.0,1.0), p };
}
// The ocean of lights. Every row of dots lies on the water: it is lifted by the waves, comes toward
// you and grows smaller and denser up to the horizon.
static float swell(float x, float z, float t){ return 0.5*sin(x*1.7+t*0.9+z*0.6)+0.3*sin(z*2.3-x*0.8+t*1.35)+0.2*sin(x*3.9-z*1.6-t*1.9); }
static float speck(float2 p){ return fract(sin(dot(p,float2(127.1,311.7)))*43758.5453); }
fragment float4 oceanFragment(Whole in [[stage_in]], constant FieldUniforms& u [[buffer(0)]]) {
  // on a whole tall page the water keeps the size it has behind the title and simply goes on below it
  float whole=u.size.y>u.size.x*1.6?1.0:0.0, ref=mix(u.size.y,u.size.x*1.25,whole);
  float2 uv=float2(in.uv.x*u.size.x/ref*1.125,1.125-(1.0-in.uv.y)*0.5*u.size.y/ref*2.25);
  float px=2.25/ref, horizon=0.25, f=1.5, r=1.078;
  float amp=0.15+0.10*u.bass, y=uv.y-horizon;
  float3 brand=u.brand.rgb;
  if(brand.x<0.0){
    float p=brand.x< -1.5?u.time*.82:uv.x*2.83+uv.y*1.39;
    brand=.64+.36*cos(float3(p,p-2.094,p+2.094));
  }
  float3 light=mix(brand,float3(1.0),0.3);
  float glow=exp(-abs(y)*(y>0.0?3.4:8.0))*exp(-uv.x*uv.x*0.9)*(0.30+0.22*u.bass);
  float3 c=brand*glow+light*exp(-abs(y)*46.0)*exp(-uv.x*uv.x*1.5)*0.34;
  if(y>0.03){
    float2 g=uv*17.0, cell=floor(g); float s=speck(cell);
    float2 at=float2(speck(cell+7.0),speck(cell+13.0))*0.6+0.2;
    c+=light*step(0.93,s)*(1.0-smoothstep(0.0,0.09,length(fract(g)-at)))*(0.3+0.5*(0.5+0.5*sin(u.time*1.7+s*90.0)));
  }
  if(y<0.22){
    float shift=u.time*0.95, lr=log(r), row=floor(log(f/max(-y,0.05))/lr+shift+0.5);
    for(int k=-5;k<=5;k++){
      float i=row+float(k), z=exp((i-shift)*lr);
      if(z<0.62 || z>24.0) continue;
      float dx=0.085, half_=mod(i,2.0)*0.5, x=(floor(uv.x*z/f/dx+half_)+0.5-half_)*dx, h=swell(x,z+u.time*0.25,u.time);
      float2 q=float2(x*f/z,horizon+(h*amp-1.0)*f/z);
      float crest=clamp(h*0.62+0.5,0.0,1.0); crest*=crest;
      float gap=dx*f/z, rad=gap*(0.11+0.17*crest), seen=min(1.0,rad/(0.55*px)), d=length(uv-q), edge=max(rad,0.55*px);
      float ink=(1.0-smoothstep(edge-0.4*px,edge+0.6*px,d))*seen+0.32*crest*exp(-d*d/(gap*gap*0.10));
      float far=exp(-z*0.10)*(1.0-smoothstep(13.0,24.0,z))*smoothstep(0.62,mix(0.85,1.55,whole),z);
      c+=mix(brand,float3(1.0),0.65*crest)*ink*far*(0.20+0.95*crest);
    }
  }
  return float4(c/(1.0+c*0.25)*u.sea,1.0);
}
