// The living colours behind the player: the cover, melted, drifts like ink in water.
#include <metal_stdlib>
using namespace metal;

struct Quad { float4 pos [[position]]; float2 uv; };
vertex Quad quadVertex(uint i [[vertex_id]]) {
  float2 p=float2((i&1)?1.0:-1.0,(i&2)?1.0:-1.0);
  return { float4(p,0.0,1.0), float2(p.x*0.5+0.5,0.5-p.y*0.5) };
}
constexpr sampler lin(filter::linear, address::mirrored_repeat);
struct SilkUniforms { float2 size; float clock; float blend; };
static float2 turn(float2 p, float a){ float c=cos(a), s=sin(a); return float2(c*p.x-s*p.y,s*p.x+c*p.y); }
fragment float4 silkFragment(Quad in [[stage_in]], constant SilkUniforms& u [[buffer(0)]], texture2d<float> old [[texture(0)]], texture2d<float> cover [[texture(1)]]) {
  float t=u.clock;
  float2 p=(in.uv-0.5)*float2(1.0,u.size.y/u.size.x);
  // two slow, wide bends: no folds, no shine, only one colour flowing into the next
  p+=0.23*float2(sin(p.y*1.7+t*0.71),cos(p.x*1.9-t*0.57));
  p+=0.12*float2(sin(p.y*3.1-t*0.49+1.7),cos(p.x*2.7+t*0.63+0.4));
  float2 a=0.5+turn(p*0.40,t*0.21), b=0.5+turn(p*0.27+float2(0.17,-0.11),-t*0.15+2.1);
  float3 x=mix(old.sample(lin,a).rgb,cover.sample(lin,a).rgb,u.blend), y=mix(old.sample(lin,b).rgb,cover.sample(lin,b).rgb,u.blend);
  float k=smoothstep(0.2,0.8,0.5+0.5*sin(p.x*2.2-p.y*1.3+t*0.4));
  float3 c=mix(x,y,k*0.6);
  // white words are read on it: brighter above, calmer below
  c*=0.98-0.36*in.uv.y;
  float grain=fract(sin(dot(in.pos.xy,float2(12.9898,78.233)))*43758.5453)-0.5;
  return float4(c+grain/180.0,1.0);
}
