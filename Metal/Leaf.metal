#include <metal_stdlib>
using namespace metal;
struct Tile { float4 rect, uv, color; };
struct Out { float4 position [[position]]; float2 uv; float4 tint; };

vertex Out textVertex(uint v [[vertex_id]], uint i [[instance_id]],
                      device const Tile *tiles [[buffer(0)]], constant float2 &size [[buffer(1)]]) {
    const float2 corner = float2(v & 1, v >> 1);
    Tile t = tiles[i];
    float2 xy = (t.rect.xy + corner*t.rect.zw) / size;
    Out result;
    result.position = float4(xy * float2(2,-2) + float2(-1,1), 0, 1);
    result.uv = t.uv.xy + corner*t.uv.zw;
    result.tint = t.color;
    return result;
}

fragment half4 textFragment(Out in [[stage_in]], texture2d<half> atlas [[texture(0)]]) {
    constexpr sampler pixel(coord::pixel, filter::nearest, address::clamp_to_edge);
    half4 texel = atlas.sample(pixel, in.uv);
    half4 tint = half4(in.tint);
    return texel * half4(tint.rgb * tint.a, tint.a);
}
