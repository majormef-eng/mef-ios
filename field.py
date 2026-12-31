"""Makes Sources/Field.metal and the test page build/mock/field.html out of field.glsl."""
import re, pathlib
here = pathlib.Path(__file__).parent
body = (here / 'field.glsl').read_text('utf8')
metal = '''// Made by field.py out of field.glsl: change it there.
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
''' + re.sub(r'OUT (vec\d|float) ', r'thread \1& ', re.sub(r'(?m)^(float h1|vec3 white|P \w+\(|vec3 place|void light)', r'static \1', body)) + '''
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
'''
(here / 'Sources/Field.metal').write_text(metal, 'utf8', newline='\n')

glsl = '''#version 300 es
precision highp float; precision highp int;
uniform float uTime,uBass,uKick,uPlay,uBlend,uSnow,uHero; uniform vec2 uSize; uniform int uFrom,uTo; uniform vec3 uBrand;
out vec4 vInk;
#define ARG
#define PASS
#define PI 3.14159265
#define OUT out
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
''' + body + '''
void main(){ vec2 at; float px; vec4 ink; light(gl_VertexID,at,px,ink); gl_Position=vec4(at,0.,1.); gl_PointSize=max(px,1.7); vInk=ink; vInk.a=ink.a>1.01?1.:min(1.,3./gl_PointSize); }'''
page = '''<!doctype html><meta charset=utf8><title>field</title><style>body{margin:0;background:#222;display:flex;gap:8px;flex-wrap:wrap;font-family:"Segoe UI Variable Display","Segoe UI"}canvas{display:block}div{position:relative}b{position:absolute;left:20px;bottom:96px;color:#fff;font:800 40px "Segoe UI Variable Display";letter-spacing:-1.4px}i{position:absolute;left:0;right:0;bottom:0;height:45%;background:linear-gradient(#0000,#000)}</style><body><script>
const VS=`@@`, FS=`#version 300 es
precision highp float; in vec4 vInk; out vec4 o; void main(){ float d=length(gl_PointCoord*2.-1.); float k=1.-smoothstep(1.-vInk.a,1.,d); o=vec4(vInk.rgb*k,1.); }`;
const q=new URLSearchParams(location.search), n=(k,v)=>+(q.get(k)??v), W=n('w',393), H=n('h',470), D=n('d',2), hero=n('hero',1);
for(const m of (q.get('m')||'1,3,4,0,5').split(',').map(Number)){
 const box=document.createElement('div'), c=document.createElement('canvas'); c.width=W*D;c.height=H*D;c.style.width=W+'px';c.style.height=H+'px';box.append(c);document.body.append(box);
 if(hero) box.insertAdjacentHTML('beforeend','<i></i><b>Моя волна</b>');
 const g=c.getContext('webgl2',{preserveDrawingBuffer:true});
 const s=(t,x)=>{const h=g.createShader(t);g.shaderSource(h,x);g.compileShader(h);if(!g.getShaderParameter(h,g.COMPILE_STATUS))document.body.append(Object.assign(document.createElement('pre'),{textContent:g.getShaderInfoLog(h),style:'color:red'}));return h};
 const p=g.createProgram();g.attachShader(p,s(g.VERTEX_SHADER,VS));g.attachShader(p,s(g.FRAGMENT_SHADER,FS));g.linkProgram(p);g.useProgram(p);
 const f=(k,v)=>g.uniform1f(g.getUniformLocation(p,k),v), u=k=>g.getUniformLocation(p,k);
 g.viewport(0,0,c.width,c.height);g.clearColor(0,0,0,1);g.clear(g.COLOR_BUFFER_BIT);g.enable(g.BLEND);g.blendFunc(g.ONE,g.ONE);
 f('uTime',n('t',6));f('uBass',n('bass',.2));f('uKick',0);f('uPlay',1);f('uBlend',n('b',1));f('uSnow',n('snow',0));f('uHero',hero);g.uniform2f(u('uSize'),c.width,c.height);
 g.uniform1i(u('uFrom'),n('from',1));g.uniform1i(u('uTo'),m);g.uniform3f(u('uBrand'),1,.62,.81);g.drawArrays(g.POINTS,0,16000+(n('snow',0)?260:0));
}
</script>'''.replace('@@', glsl)
(here / 'build/mock').mkdir(parents=True, exist_ok=True)
(here / 'build/mock/field.html').write_text(page, 'utf8')

# Android: the same lights and the same ocean in GLSL
gl = glsl.split('void main(){')[0]
main = 'void main(){' + glsl.split('void main(){')[1]
ocean = metal[metal.index('static float swell'):metal.index('fragment float4 oceanFragment')] + 'void main() {' + metal[metal.index('// on a whole tall page') - 3:]
ocean = re.sub(r'\bu\.(\w)(\w*)', lambda m: 'u' + m.group(1).upper() + m.group(2), ocean).replace('static ', '').replace('uBrand.rgb', 'uBrand').replace('in.uv', 'vUv')
ocean = re.sub(r'return float4\((.*)\);\n}\s*$', r'o=float4(\1);\n}', ocean.strip()).replace('float2', 'vec2').replace('float3', 'vec3').replace('float4', 'vec4')
kt = 'package com.example.linerandroid\n\n/** Made by ios/field.py out of ios/field.glsl: change it there. */\ninternal object FieldShader {\n    const val LIGHTS = """' + (gl + main).replace('$', '${"$"}') + '"""\n    const val POINT = """#version 300 es\nprecision highp float; in vec4 vInk; out vec4 o;\nvoid main(){ float d=length(gl_PointCoord*2.-1.); float k=1.-smoothstep(1.-vInk.a,1.,d); o=vec4(vInk.rgb*k,1.); }"""\n    const val WHOLE = """#version 300 es\nout vec2 vUv;\nvoid main(){ vec2 p=vec2((gl_VertexID&1)==1?1.:-1.,(gl_VertexID&2)==2?1.:-1.); vUv=p; gl_Position=vec4(p,0.,1.); }"""\n    const val OCEAN = """#version 300 es\nprecision highp float; precision highp int;\nin vec2 vUv; out vec4 o;\nuniform float uTime,uBass,uSea; uniform vec2 uSize; uniform vec3 uBrand;\n' + ocean + '"""\n}\n'
(here / '../android/app/src/main/java/com/example/linerandroid/FieldShader.kt').write_text(kt, 'utf8', newline='\n')

# Windows: the ocean in SkSL
sk = ocean.replace('vec2', 'float2').replace('vec3', 'float3').replace('vec4', 'float4').replace('void main() {', 'half4 main(float2 xy) {\n  float2 vUv=float2(xy.x/uSize.x*2.0-1.0,1.0-xy.y/uSize.y*2.0);')
sk = re.sub(r'o=float4\(c/\(1\.0\+c\*0\.25\)\*uSea,1\.0\);', 'return half4(half3(c/(1.0+c*0.25)*uSea),1.0);', sk)
(here / '../windows/src/main/resources/ocean.sksl').write_text('// Made by ios/field.py out of ios/field.glsl: change it there.\nuniform float uTime;\nuniform float uBass;\nuniform float uSea;\nuniform float2 uSize;\nuniform float3 uBrand;\n' + sk, 'utf8', newline='\n')

# Windows: the same lights and the same ocean in HLSL
hl = re.sub(r'rot\(([^()]*)\)\*(\w+\.\w+)', r'mul(rot(\1),\2)', body)
hl = re.sub(r'\bline\b', 'lne', hl)
# a wide window has its own places: the figure stands on the right
hl = re.sub(r'(?m)^vec3 place\(int m\).*$', 'vec3 place(int m){ if(m>=6)return vec3(.43,-.04,1.05); if(m==1)return vec3(.42,-.03,1.05); if(m==3)return vec3(.36,-.05,1.0); if(m==4)return vec3(.46,-.06,.84); if(m==5)return vec3(.46,-.09,.90); if(m==0)return vec3(.40,-.06,1.); return vec3(0.,0.,1.); }', hl)
# its points are larger than those of a phone: the lights are a little wider and brighter
hl = hl.replace('w.z*1.1*3.4/z', 'w.z*1.42*3.4/z').replace('a.col*clamp(a.a,0.,1.4)', 'a.col*clamp(a.a*1.3,0.,1.5)')
hl = re.sub(r'\b(vec[234])\(([\d.]+)\)', r'((\1)\2)', hl)
hl = re.sub(r'(?<!struct )\bP o;', 'P o=(P)0;', hl)
sea = ocean.replace('void main() {', 'float4 wholePixel(float4 pos:SV_Position, float2 vUv:TEXCOORD0):SV_Target {').replace('o=vec4(', 'return vec4(')
sea = re.sub(r'\b(vec[234])\(([\d.]+)\)', r'((\1)\2)', sea)
hlsl = '''// Made by ios/field.py out of ios/field.glsl: change it there.
cbuffer Frame : register(b0) { float uTime,uBass,uKick,uPlay,uBlend,uSnow,uHero,uSea; float2 uSize; int uFrom,uTo; float3 uBrand; float uPad; };
#define ARG
#define PASS
#define PI 3.14159265
#define OUT out
#define vec2 float2
#define vec3 float3
#define vec4 float4
#define mix lerp
#define fract frac
#define floatBitsToUint asuint
float mod(float a,float b){ return a-b*floor(a/b); }
float2x2 rot(float a){ float c=cos(a),s=sin(a); return float2x2(c,-s,s,c); }
''' + hl + '''
struct Dot { float4 pos:SV_Position; float2 at:TEXCOORD0; nointerpolation float4 ink:COLOR0; };
Dot lightVertex(uint v:SV_VertexID, uint i:SV_InstanceID) {
  float2 at; float px; float4 ink; light(int(i)+int(uPad),at,px,ink); px=max(px,1.7);
  float2 c=float2((v&1)?1.:-1.,(v&2)?1.:-1.); Dot o; o.at=c; o.ink=ink; o.ink.a=ink.a>1.01?1.:min(1.,3./px);
  o.pos=float4(at+c*px/uSize,0.,1.); if(ink.r+ink.g+ink.b<.004) o.pos=float4(2.,2.,0.,1.); return o;
}
float4 lightPixel(Dot i):SV_Target { float d=length(i.at); float k=1.-smoothstep(1.-i.ink.a,1.,d); return float4(i.ink.rgb*k,1.); }
void wholeVertex(uint i:SV_VertexID, out float4 pos:SV_Position, out float2 uv:TEXCOORD0) { uv=float2((i&1)?1.:-1.,(i&2)?1.:-1.); pos=float4(uv,0.,1.); }
''' + sea + '\n'
(here / '../windows-rust/src/field.hlsl').write_text(hlsl, 'utf8', newline='\n')
