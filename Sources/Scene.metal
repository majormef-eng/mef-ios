// The 3D scene of the Android app (FxScene.kt): a planet of points that breathes with the music,
// a ring of bars, dust, waves on every kick, and a bloom over it all.
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
  float4x4 proj; float4x4 view;
  float4 tint; float4 brand; float4 tint2; float4 shockDir;
  float time, bass, mid, high, kick, scale, shell, shock, aspect, bloom, aberration, flash;
  float bands[32];
};
static float3 mod289(float3 x){return x-floor(x*(1.0/289.0))*289.0;}
static float4 mod289(float4 x){return x-floor(x*(1.0/289.0))*289.0;}
static float4 permute(float4 x){return mod289(((x*34.0)+1.0)*x);}
static float4 taylorInvSqrt(float4 r){return 1.79284291400159-0.85373472095314*r;}
static float snoise(float3 v){
  const float2 C=float2(1.0/6.0,1.0/3.0); const float4 D=float4(0.0,0.5,1.0,2.0);
  float3 i=floor(v+dot(v,C.yyy)); float3 x0=v-i+dot(i,C.xxx);
  float3 g=step(x0.yzx,x0.xyz); float3 l=1.0-g; float3 i1=min(g.xyz,l.zxy); float3 i2=max(g.xyz,l.zxy);
  float3 x1=x0-i1+C.xxx; float3 x2=x0-i2+C.yyy; float3 x3=x0-D.yyy;
  i=mod289(i);
  float4 p=permute(permute(permute(i.z+float4(0.0,i1.z,i2.z,1.0))+i.y+float4(0.0,i1.y,i2.y,1.0))+i.x+float4(0.0,i1.x,i2.x,1.0));
  float n_=0.142857142857; float3 ns=n_*D.wyz-D.xzx;
  float4 j=p-49.0*floor(p*ns.z*ns.z); float4 x_=floor(j*ns.z); float4 y_=floor(j-7.0*x_);
  float4 x=x_*ns.x+ns.yyyy; float4 y=y_*ns.x+ns.yyyy; float4 h=1.0-abs(x)-abs(y);
  float4 b0=float4(x.xy,y.xy); float4 b1=float4(x.zw,y.zw);
  float4 s0=floor(b0)*2.0+1.0; float4 s1=floor(b1)*2.0+1.0; float4 sh=-step(h,float4(0.0));
  float4 a0=b0.xzyw+s0.xzyw*sh.xxyy; float4 a1=b1.xzyw+s1.xzyw*sh.zzww;
  float3 p0=float3(a0.xy,h.x); float3 p1=float3(a0.zw,h.y); float3 p2=float3(a1.xy,h.z); float3 p3=float3(a1.zw,h.w);
  float4 norm=taylorInvSqrt(float4(dot(p0,p0),dot(p1,p1),dot(p2,p2),dot(p3,p3)));
  p0*=norm.x; p1*=norm.y; p2*=norm.z; p3*=norm.w;
  float4 m=max(0.6-float4(dot(x0,x0),dot(x1,x1),dot(x2,x2),dot(x3,x3)),0.0); m=m*m;
  return 42.0*dot(m*m,float4(dot(p0,x0),dot(p1,x1),dot(p2,x2),dot(p3,x3)));
}
static float fall(float a, float b, float x){ return 1.0-smoothstep(a,b,x); }

struct Quad { float4 pos [[position]]; float2 uv; };
vertex Quad quadVertex(uint i [[vertex_id]]) {
  float2 p=float2((i&1)?1.0:-1.0,(i&2)?1.0:-1.0);
  return { float4(p,0.0,1.0), float2(p.x*0.5+0.5,0.5-p.y*0.5) };
}
fragment float4 backFragment(Quad in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
  float2 p=float2(in.uv.x,1.0-in.uv.y)-float2(0.5,0.62); p.x*=u.aspect;
  float d=length(p);
  float3 base=mix(float3(0.082,0.055,0.102)*0.7, u.tint.rgb*0.5, fall(0.0,1.0,d)*0.85);
  float ring=0.0;
  for(int i=0;i<3;i++){
    float r=fract(u.time*0.25+float(i)/3.0)*1.4;
    ring+=fall(0.0,0.025,abs(d-r))*(1.0-r/1.4)*(0.1+u.kick*0.6);
  }
  float3 glow=u.brand.rgb*(0.06+u.bass*0.2)*fall(0.0,0.8,d);
  return float4(base+glow+u.brand.rgb*ring*0.4,1.0);
}

struct Dot { float4 pos [[position]]; float size [[point_size]]; float glow; float blend; float depth; };
vertex Dot cloudVertex(uint i [[vertex_id]], const device packed_float4* points [[buffer(1)]], constant Uniforms& u [[buffer(0)]]) {
  float4 raw=float4(points[i]); float3 p=raw.xyz; float seed=raw.w;
  float band=u.bands[min(31,int(fmod(seed*97.0,32.0)))];
  float n=snoise(p*1.7+float3(0.0,u.time*0.22,u.time*0.05));
  float ang=acos(clamp(dot(p,u.shockDir.xyz),-1.0,1.0));
  float front=ang-u.shock*3.4;
  float wave=exp(-front*front*9.0)*(1.0-u.shock);
  float r=u.shell*(1.0+n*(0.10+0.45*u.bass)+band*0.24*seed+u.kick*0.16+wave*0.38);
  float a=(1.2+u.bass*3.0)*p.y*p.y*sign(p.y)+u.time*(0.2+u.mid*0.45);
  float c=cos(a), s=sin(a);
  p=float3(c*p.x-s*p.z,p.y,s*p.x+c*p.z)*r;
  float4 v=u.view*float4(p,1.0);
  Dot o;
  o.pos=u.proj*v;
  o.depth=clamp((-v.z-2.0)/4.5,0.0,1.0);
  o.size=clamp((1.5+3.8*u.bass*seed+2.4*band+u.high+wave*3.0)*u.scale*(3.6/max(-v.z,0.5)),1.0,40.0);
  o.glow=0.30+0.70*(n*0.5+0.5)*(0.45+u.bass*0.9)+wave*0.9;
  o.blend=clamp(n*0.5+0.5+band*0.5,0.0,1.0);
  return o;
}
fragment float4 dotFragment(Dot in [[stage_in]], float2 at [[point_coord]], constant Uniforms& u [[buffer(0)]]) {
  float2 q=at*2.0-1.0; float d=dot(q,q);
  if(d>1.0) discard_fragment();
  float soft=exp(-d*3.0);
  return float4(mix(u.brand.rgb,u.tint2.rgb,in.blend*0.7)*in.glow*soft*(1.0-in.depth*0.6),soft);
}

struct Bar { float4 pos [[position]]; float h; float t; };
vertex Bar barVertex(uint i [[vertex_id]], constant Uniforms& u [[buffer(0)]]) {
  int bar=int(i)/6, k=int(i)-bar*6;
  float ang=float(bar)/64.0*6.2831853+u.time*0.12;
  float h=u.bands[bar<32?bar:63-bar];
  float cx=(k==1||k==2||k==4)?1.0:0.0, cy=(k==2||k==4||k==5)?1.0:0.0;
  float radius=1.8+u.bass*0.18, y=-0.05+cy*(0.05+h);
  float a=ang+(cx-0.5)*0.045;
  float3 p=float3(cos(a)*radius,y,sin(a)*radius);
  float t=0.32; p=float3(p.x,p.y*cos(t)-p.z*sin(t),p.y*sin(t)+p.z*cos(t));
  return { u.proj*u.view*float4(p,1.0), h, cy };
}
fragment float4 barFragment(Bar in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
  float a=(0.25+in.h*0.75)*(1.0-in.t*0.3);
  return float4(mix(u.tint2.rgb,u.brand.rgb,in.t)*a,a);
}

constexpr sampler lin(filter::linear, address::clamp_to_edge);
fragment float4 brightFragment(Quad in [[stage_in]], texture2d<float> tex [[texture(0)]]) {
  float2 t=1.0/float2(tex.get_width(),tex.get_height());
  float3 c=(tex.sample(lin,in.uv+t*float2(-1,-1)).rgb+tex.sample(lin,in.uv+t*float2(1,-1)).rgb
           +tex.sample(lin,in.uv+t*float2(-1,1)).rgb+tex.sample(lin,in.uv+t*float2(1,1)).rgb)*0.25;
  return float4(c*smoothstep(0.12,0.55,max(c.r,max(c.g,c.b))),1.0);
}
fragment float4 blurFragment(Quad in [[stage_in]], texture2d<float> tex [[texture(0)]], constant float2& dir [[buffer(1)]]) {
  float3 c=tex.sample(lin,in.uv).rgb*0.2270270;
  c+=(tex.sample(lin,in.uv+dir*1.3846154).rgb+tex.sample(lin,in.uv-dir*1.3846154).rgb)*0.3162162;
  c+=(tex.sample(lin,in.uv+dir*3.2307692).rgb+tex.sample(lin,in.uv-dir*3.2307692).rgb)*0.0702703;
  return float4(c,1.0);
}
fragment float4 finalFragment(Quad in [[stage_in]], texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]], constant Uniforms& u [[buffer(0)]]) {
  float2 d=in.uv-0.5, off=d*u.aberration;
  float3 c=float3(scene.sample(lin,in.uv+off).r,scene.sample(lin,in.uv).g,scene.sample(lin,in.uv-off).b)
          +bloom.sample(lin,in.uv).rgb*u.bloom+u.brand.rgb*u.flash*0.06;
  c=c/(1.0+c*0.28);
  return float4(c*(0.5+0.5*fall(0.35,0.95,length(d*float2(1.0,1.25)))),1.0);
}

// ---------- silk behind the player (AlbumWave.kt on Windows)
struct SilkUniforms { float2 size; float clock; float blend; };
static float2 silkBend(float2 p, float t) {
  p+=0.34*float2(sin(p.y*2.1+t*0.9),cos(p.x*1.9-t*0.7));
  p+=0.21*float2(sin(p.y*3.7-t*0.6+1.7),cos(p.x*3.1+t*0.8+0.4));
  p+=0.09*float2(sin(p.y*6.3+t*1.1),cos(p.x*5.7-t));
  return p;
}
static float silkFold(float2 p, float t) {
  float2 q=silkBend(p,t);
  return 0.5*sin(q.x*2.3+q.y*2.9+t*0.5)+0.3*sin(q.x*4.1-q.y*2.2-t*0.4);
}
fragment float4 silkFragment(Quad in [[stage_in]], constant SilkUniforms& u [[buffer(0)]], texture2d<float> old [[texture(0)]], texture2d<float> cover [[texture(1)]]) {
  float2 uv=in.uv;
  // a phone is tall: the folds keep the size they have across the screen
  float2 p=(uv-0.5)*float2(1.0,u.size.y/u.size.x)*1.25;
  float h=silkFold(p,u.clock);
  float2 d=float2(silkFold(p+float2(0.02,0.0),u.clock)-h,silkFold(p+float2(0.0,0.02),u.clock)-h)/0.02;
  float3 n=normalize(float3(-0.34*d,1.0));
  float2 at=silkBend(p*0.62,u.clock*0.8)*0.62+0.10*n.xy;
  at=clamp(0.5+0.47*sin(at*2.35),0.02,0.98);
  float3 rgb=mix(old.sample(lin,at).rgb,cover.sample(lin,at).rgb,smoothstep(0.0,1.0,u.blend));
  float3 sun=normalize(float3(-0.45,-0.6,0.9));
  float light=0.60+0.40*dot(n,sun);
  float sheen=pow(max(0.0,dot(n,normalize(sun+float3(0.0,0.0,1.0)))),26.0);
  rgb=rgb*light+rgb*sheen*0.13;
  float2 v=uv-0.5;
  rgb*=0.92-0.42*dot(v,v);
  float grain=fract(sin(dot(in.pos.xy,float2(12.9898,78.233)))*43758.5453)-0.5;
  return float4(rgb+grain/200.0,1.0);
}
