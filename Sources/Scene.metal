// The living colours behind the player. Close to the cover they stand still and go on from its edge; the further below,
// the wider they drift.
#include <metal_stdlib>
using namespace metal;

struct Quad { float4 pos [[position]]; float2 uv; };
vertex Quad quadVertex(uint i [[vertex_id]]) {
  float2 p=float2((i&1)?1.0:-1.0,(i&2)?1.0:-1.0);
  return { float4(p,0.0,1.0), float2(p.x*0.5+0.5,0.5-p.y*0.5) };
}
constexpr sampler lin(filter::linear, address::mirrored_repeat);
struct SilkUniforms { float2 size; float clock; float blend; };
// a cubic reading of the small picture: a linear one would show its points
static float3 even(texture2d<float> t, float2 uv) {
  float2 n=float2(t.get_width(),t.get_height()), p=uv*n, c=floor(p-0.5)+0.5, f=p-c, g=1.0-f;
  float2 a=g*g*g/6.0, b=(4.0+f*f*(3.0*f-6.0))/6.0, d=(4.0+g*g*(3.0*g-6.0))/6.0, e=f*f*f/6.0;
  float2 s0=a+b, s1=d+e, q0=(c-1.0+b/s0)/n, q1=(c+1.0+e/s1)/n;
  return (t.sample(lin,q0).rgb*s0.x+t.sample(lin,float2(q1.x,q0.y)).rgb*s1.x)*s0.y
        +(t.sample(lin,float2(q0.x,q1.y)).rgb*s0.x+t.sample(lin,q1).rgb*s1.x)*s1.y;
}
fragment float4 silkFragment(Quad in [[stage_in]], constant SilkUniforms& u [[buffer(0)]], texture2d<float> old [[texture(0)]], texture2d<float> cover [[texture(1)]]) {
  float t=u.clock;
  // in covers: Melted.screen
  float2 span=float2(0.9346,2.0275), q=in.uv*span+float2(0.0327,-0.1215);
  float k=smoothstep(0.0,0.75,q.y-1.0);
  float2 w=float2(sin(q.y*2.1+t*0.71)+0.5*sin(q.y*3.7-t*0.49+1.7),cos(q.x*2.3-t*0.57)+0.5*cos(q.x*3.1+t*0.63+0.4));
  float2 at=in.uv+w*(0.012+0.26*k)/span;
  float3 c=mix(even(old,at),even(cover,at),u.blend);
  float grain=fract(sin(dot(in.pos.xy,float2(12.9898,78.233)))*43758.5453)-0.5;
  return float4(c+grain/200.0,1.0);
}
