/// The two things drawn: flat rectangles (with or without a word in them) and commit blocks.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Frame { float2 size; float2 shift; float clock; float total; float line; float fade; float lift; float wave; float swell; float pad; };
struct Flat { float4 rect; float4 colour; };
struct FlatOut { float4 at [[position]]; float2 uv; float4 colour; };

vertex FlatOut flatV(uint v [[vertex_id]], uint i [[instance_id]], constant Flat* f [[buffer(0)]], constant Frame& k [[buffer(1)]]) {
    float2 c = float2(v & 1, v >> 1), p = f[i].rect.xy + c * f[i].rect.zw;
    FlatOut o; o.at = float4(p.x / k.size.x * 2 - 1, 1 - p.y / k.size.y * 2, 0, 1); o.uv = c; o.colour = f[i].colour; return o;
}
fragment float4 flatF(FlatOut in [[stage_in]], constant Frame& k [[buffer(1)]]) { return float4(in.colour.rgb * k.fade, 1) * in.colour.a; }
fragment float4 wordF(FlatOut in [[stage_in]], constant Frame& k [[buffer(1)]], texture2d<float> t [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_zero);
    return float4(in.colour.rgb * k.fade, 1) * in.colour.a * t.sample(s, in.uv).r;
}

// One commit. at: corner and side in pixels, cell size. look: depth at rest, replay time it lands, model, live landing time (or -1).
struct Block { float4 at; float4 look; };
struct BlockOut { float4 pos [[position]]; float2 p; float s [[flat]]; float d [[flat]]; float mark [[flat]]; float line [[flat]]; };

vertex BlockOut blockV(uint v [[vertex_id]], uint i [[instance_id]], constant Block* b [[buffer(0)]], constant Frame& k [[buffer(1)]]) {
    Block q = b[i]; BlockOut o; float cell = q.at.w, s = q.at.z, live = step(0.0, q.look.w);
    float age = live > 0 ? k.total - q.look.w : k.clock - q.look.y;
    float pop = clamp(1 - age / (live > 0 ? 1.6 : 0.45), 0.0, 1.0) * (live > 0 ? 1.0 : k.lift);
    float d = q.look.x + cell * (live > 0 ? 5.0 : 2.2) * pop * pop;
    // A slow swell crosses the finished wall from corner to corner.
    float away = (q.at.x + q.at.y * 0.8 - k.wave) / (k.size.x * 0.06 + k.size.y * 0.04);
    d += min(cell * 0.75, k.swell) * exp(-away * away) * step(0.0, k.wave + 1e5);
    o.line = cell < 1 ? k.line : min(k.line, max(1.0, round(cell * 0.055))); o.s = s; o.d = d;
    o.mark = pop > 0.35 ? 0.0 : q.look.z;
    float2 lo = float2(-2, -d - 2), hi = float2(s + d + 2, s + 2), c = float2(v & 1, v >> 1);
    o.p = mix(lo, hi, c);
    float2 at = q.at.xy + k.shift + o.p + fmod(o.line, 2.0) * 0.5;
    if (age < 0) at = float2(-10);
    o.pos = float4(at.x / k.size.x * 2 - 1, 1 - at.y / k.size.y * 2, 0, 1); return o;
}
static float seg(float2 p, float2 a, float2 b) { float2 u = p - a, w = b - a; return length(u - w * clamp(dot(u, w) / max(dot(w, w), 1e-6), 0.0, 1.0)); }

fragment float4 blockF(BlockOut in [[stage_in]], constant Frame& k [[buffer(1)]]) {
    float2 p = in.p; float s = in.s, d = in.d, near = 1e9;
    float2 t = float2(d, -d);
    // Inside the block's silhouette when the front square passes over this pixel somewhere on its way out.
    float lo = max(max(p.x - s, -p.y), 0.0), hi = min(min(p.x, s - p.y), d);
    float solid = lo <= hi ? 1.0 : 0.0;
    float2 q = p - t, m = abs(q - s * 0.5) - s * 0.5;
    near = abs(max(m.x, m.y)); if (max(m.x, m.y) > 0) near = length(max(m, 0.0));
    if (d > 0.5) {
        near = min(near, seg(p, float2(0), t));
        near = min(near, seg(p, float2(0), float2(0, s)));
        near = min(near, seg(p, float2(0, s), float2(s, s)));
        near = min(near, seg(p, float2(0, s), t + float2(0, s)));
        near = min(near, seg(p, float2(s, s), t + float2(s, s)));
    }
    float white = clamp(in.line * 0.5 + 0.5 - near, 0.0, 1.0);
    float front = clamp(0.5 - max(m.x, m.y), 0.0, 1.0), fill = 0;
    if (in.mark < 0.5) fill = 1;
    else if (in.mark < 1.5) fill = clamp((q.x + q.y - s) * 0.7071 + 0.5, 0.0, 1.0);
    else if (in.mark < 2.5) { float2 e = abs(q - s * 0.5) - s * 0.2; fill = clamp(0.5 - max(e.x, e.y), 0.0, 1.0); }
    white = max(white, front * fill);
    float a = max(solid, white);
    return float4(float3(white * k.fade), a);
}
"""
