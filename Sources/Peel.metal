#include <metal_stdlib>
using namespace metal;

// A deleted card's picture as a sheet that peels off its slot and leaves (PeelRenderer.swift).
// Lengths are in points, y down, z toward the viewer.

constant int spotCount = 48;

struct PeelUniforms {
    float3x3 turn;      // the sheet's turn about its centre, identity while any of it is stuck
    float3 place;       // the sheet's centre, from the card's own centre
    float3 curl;        // curvature before curlStart, between curlStart and curlEnd, and past curlEnd
    float4 tile;        // the shadow's texture on the screen: x, y, width, height
    float4 slot;        // the shadow's place in the texture all share: x, y, width, height, each up to 1
    float4 fade;        // where the column's top fade starts and ends, and its bottom one, down the screen
    float2 line;        // the way the sheet peels, from the stuck side to the lifted side
    float2 middle;      // the bend at the sheet's centre
    float2 origin;      // the card's centre on the screen
    float2 viewOrigin;  // the drawn area
    float2 view;
    float2 size;        // the card
    float curlStart;
    float curlEnd;
    float scale;
    float dim;
    float shadowSoft;   // the resting card's shadow
    float shadowDrop;
    float shadowWeight;
    float spread;       // the blur's step over the shadow's texture, in points
    float touching;     // 1 while the curl can shade the card under it
    float loose;        // how much of the sheet is unstuck
    float texel;        // half a texel of the shadow, along each side of its place up to 1
    float rim;          // how far the resting card's border reaches past its edge
    float rimWeight;
};

struct PeelVertex {
    packed_float2 at;   // from the card's centre
    packed_float2 out;  // which way is off the card, on its cut edge
    float back;         // 1 on the sheet's back
};

// One arc of curvature k and length m from the angle a: how far along, how high, and the angle at its end.
static float3 arc(float m, float a, float k) {
    float h = 0.5 * k * m;
    float chord = m * (abs(h) < 1.0e-3 ? 1.0 - h * h / 6.0 : sin(h) / h);
    return float3(chord * cos(a + h), chord * sin(a + h), a + 2.0 * h);
}

static float3 bend(float s, constant PeelUniforms &u) {
    if (s <= u.curlStart) return arc(s - u.curlStart, 0.0, u.curl.x);
    float3 p = arc(min(s, u.curlEnd) - u.curlStart, 0.0, u.curl.y);
    if (s <= u.curlEnd) return p;
    float3 q = arc(s - u.curlEnd, p.z, u.curl.z);
    return float3(p.xy + q.xy, q.z);
}

struct Placed {
    float3 at;
    float3 normal;
    float angle;
};

static Placed place(float2 p, constant PeelUniforms &u) {
    float2 across = float2(-u.line.y, u.line.x);
    float3 g = bend(dot(p, u.line), u);
    Placed placed;
    placed.angle = g.z;
    placed.normal = u.turn * float3(-sin(g.z) * u.line, cos(g.z));
    float3 local = float3(u.line * (g.x - u.middle.x) + across * dot(p, across), g.y - u.middle.y);
    placed.at = (u.place + u.turn * local) * u.scale;
    return placed;
}

// How much of the column shows at `y`: it fades out past both ends of the part in view.
static float shown(float y, constant PeelUniforms &u) {
    return saturate((y - u.fade.x) / (u.fade.y - u.fade.x)) * saturate((u.fade.w - y) / (u.fade.w - u.fade.z));
}

// MARK: The sheet

struct SheetFragment {
    float4 position [[position]];
    float3 normal;
    float3 out;
    float2 uv;
    float2 screen;
    float height;
    float angle;
};

constant float thickness = 0.9;
constant float focal = 1100.0;
constant float backOpacity = 0.86;
constant float backPicture = 0.09;  // how much of the sheet's own picture shows on its back

static SheetFragment sheetPoint(float2 at, float2 out, float down, constant PeelUniforms &u) {
    Placed p = place(at, u);
    float3 w = p.at - p.normal * down;
    float near = focal / (focal - w.z);
    float2 centre = u.place.xy * u.scale;
    float2 screen = u.origin + centre + (w.xy - centre) * near;
    float2 across = float2(-u.line.y, u.line.x);
    SheetFragment f;
    f.out = u.turn * float3(u.line * cos(p.angle) * dot(out, u.line) + across * dot(out, across), sin(p.angle) * dot(out, u.line));
    f.normal = p.normal;
    f.uv = at / u.size + 0.5;
    f.screen = screen;
    f.height = w.z;
    f.angle = p.angle;
    float2 t = (screen - u.viewOrigin) / u.view;
    f.position = float4(t.x * 2.0 - 1.0, 1.0 - t.y * 2.0, 0.5 - w.z / 3000.0, 1.0);
    return f;
}

vertex SheetFragment peelFrontVertex(uint id [[vertex_id]], const device PeelVertex *points [[buffer(0)]],
                                     constant PeelUniforms &u [[buffer(1)]]) {
    return sheetPoint(points[id].at, float2(0.0), 0.0, u);
}

vertex SheetFragment peelBackVertex(uint id [[vertex_id]], const device PeelVertex *points [[buffer(0)]],
                                    constant PeelUniforms &u [[buffer(1)]]) {
    return sheetPoint(points[id].at, float2(0.0), thickness, u);
}

vertex SheetFragment peelEdgeVertex(uint id [[vertex_id]], const device PeelVertex *points [[buffer(0)]],
                                    constant PeelUniforms &u [[buffer(1)]]) {
    PeelVertex p = points[id];
    return sheetPoint(p.at, p.out, thickness * p.back, u);
}

// A line just inside the back's edge, so the back's outline reads against the paper under it.
vertex SheetFragment peelLineVertex(uint id [[vertex_id]], const device PeelVertex *points [[buffer(0)]],
                                    constant PeelUniforms &u [[buffer(1)]]) {
    PeelVertex p = points[id];
    return sheetPoint(float2(p.at) - float2(p.out) * 0.6 * p.back, p.out, thickness + 0.25, u);
}

// The half of the resting card's border that lies outside its edge.
vertex SheetFragment peelRimVertex(uint id [[vertex_id]], const device PeelVertex *points [[buffer(0)]],
                                   constant PeelUniforms &u [[buffer(1)]]) {
    PeelVertex p = points[id];
    return sheetPoint(float2(p.at) + float2(p.out) * u.rim * p.back, p.out, 0.0, u);
}

constant float3 light = float3(-0.262, -0.541, 0.799);
constant float3 halfway = float3(-0.138, -0.285, 0.9485);

// The sheet's blurred shadows at `t`, across and down its own place in the shared texture.
static float2 shadowAt(texture2d<float> shadow, float2 t, constant PeelUniforms &u) {
    constexpr sampler soft(filter::linear, address::clamp_to_edge);
    return shadow.sample(soft, u.slot.xy + clamp(t, u.texel, 1.0 - u.texel) * u.slot.zw, level(0)).rg;
}

// The part still stuck fades with the column. What has lifted is in front of it.
static float4 sheetColour(float3 c, SheetFragment f, constant PeelUniforms &u) {
    float column = shown(u.origin.y + (f.uv.y - 0.5) * u.size.y * u.scale, u);
    return float4(c, 1.0) * mix(column, 1.0, saturate(f.height / 24.0));
}

// A highlight that is nothing on a flat sheet, so the sheet matches its card before it lifts.
static float gloss(float3 n, float power) {
    float level = pow(halfway.z, power);
    return max(pow(max(dot(n, halfway), 0.0), power) - level, 0.0) / (1.0 - level);
}

fragment float4 peelFrontFragment(SheetFragment f [[stage_in]], constant PeelUniforms &u [[buffer(1)]],
                                  texture2d<float> picture [[texture(0)]], texture2d<float> shadow [[texture(1)]]) {
    constexpr sampler sharp(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(8));
    float3 n = normalize(f.normal);
    float k = max(dot(n, light), 0.0) / light.z;
    float3 c = picture.sample(sharp, f.uv).rgb * (1.0 - u.dim) * (0.66 + 0.34 * min(k, 1.06));
    c += gloss(n, 140.0) * 0.30 * (1.0 - 0.86 * c);
    float2 t = (f.screen - u.tile.xy) / u.tile.zw;
    if (u.touching > 0.0 && f.height < 14.0 && all(t >= 0.0) && all(t <= 1.0)) {
        c *= 1.0 - min(shadowAt(shadow, t, u).g * (1.0 - smoothstep(0.0, 14.0, f.height)), 0.72);
    }
    return sheetColour(c, f, u);
}

fragment float4 peelBackFragment(SheetFragment f [[stage_in]], constant PeelUniforms &u [[buffer(1)]],
                                 texture2d<float> picture [[texture(0)]]) {
    constexpr sampler sharp(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(8));
    float3 n = -normalize(f.normal);
    float k = max(dot(n, light), 0.0) / light.z;
    // Thin backing: the picture shows through it, and so does what is under the sheet. Its light follows
    // the curl all the way round, dimmer down in the fold.
    float3 paper = mix(float3(0.965, 0.955, 0.935), picture.sample(sharp, f.uv).rgb, backPicture);
    float lit = clamp(k / 1.2, 0.0, 1.0);
    float3 c = paper * (0.40 + 0.60 * pow(lit, 4.0)) * mix(0.66, 1.0, smoothstep(1.45, 2.5, f.angle));
    c += gloss(n, 60.0) * 0.30 * (1.0 - 0.86 * c);
    return sheetColour(c, f, u) * backOpacity;
}

fragment float4 peelEdgeFragment(SheetFragment f [[stage_in]], constant PeelUniforms &u [[buffer(1)]]) {
    float k = max(dot(normalize(f.out), light), 0.0);
    return sheetColour(float3(0.97, 0.965, 0.955) * (0.62 + 0.38 * k), f, u);
}

fragment float4 peelLineFragment(SheetFragment f [[stage_in]], constant PeelUniforms &u [[buffer(1)]]) {
    return sheetColour(float3(0.0), f, u) * 0.17;
}

// It goes as the edge lifts, so a sheet in the air ends at its paper.
fragment float4 peelRimFragment(SheetFragment f [[stage_in]], constant PeelUniforms &u [[buffer(1)]]) {
    return sheetColour(float3(1.0), f, u) * u.rimWeight * (1.0 - smoothstep(0.0, 6.0, f.height));
}

// MARK: Its shadow

// The sheet's outline as seen from many points of one soft light, added up in a texture. It is crisp
// where the sheet touches and spreads by itself where the sheet stands off. Red is the shadow on what
// is under the sheet, green the curl's shadow on the part still stuck.
struct ShadeFragment {
    float4 position [[position]];
    float weight;
};

static ShadeFragment shadePoint(float2 at, float2 fall, float soft, float weight, float2 spot, uint light, float2 screen,
                                constant PeelUniforms &u) {
    float2 t = (screen + at + fall + spot * soft - u.tile.xy) / u.tile.zw;
    ShadeFragment f;
    f.weight = weight;
    f.position = float4(t.x * 2.0 - 1.0, 1.0 - t.y * 2.0, 1.0 - (float(light) + 0.5) / float(spotCount), 1.0);
    return f;
}

vertex ShadeFragment peelShadeVertex(uint id [[vertex_id]], uint light [[instance_id]],
                                     const device PeelVertex *points [[buffer(0)]], constant PeelUniforms &u [[buffer(1)]],
                                     constant float2 *spots [[buffer(2)]]) {
    float3 w = place(points[id].at, u).at;
    float z = max(w.z, 0.0);
    return shadePoint(w.xy, float2(0.0, u.shadowDrop) * u.scale + float2(0.10, 0.38) * z, u.shadowSoft * u.scale + 0.17 * z,
                      u.shadowWeight / (1.0 + z / 46.0), spots[light], light, u.origin, u);
}

vertex ShadeFragment peelFlapVertex(uint id [[vertex_id]], uint light [[instance_id]],
                                    const device PeelVertex *points [[buffer(0)]], constant PeelUniforms &u [[buffer(1)]],
                                    constant float2 *spots [[buffer(2)]]) {
    float3 w = place(points[id].at, u).at;
    float z = max(w.z, 0.0);
    return shadePoint(w.xy, float2(0.10, 0.34) * z, 1.2 + 0.20 * z, smoothstep(0.6, 5.0, z) * 0.62 / (1.0 + z / 120.0),
                      spots[light], light, u.origin, u);
}

fragment float4 peelShadeFragment(ShadeFragment f [[stage_in]]) {
    return float4(f.weight / float(spotCount), 0.0, 0.0, 0.0);
}

fragment float4 peelFlapFragment(ShadeFragment f [[stage_in]]) {
    if (f.weight <= 0.0) discard_fragment();
    return float4(0.0, f.weight / float(spotCount), 0.0, 0.0);
}

struct BlurFragment {
    float4 position [[position]];
    float2 t;
};

vertex BlurFragment peelBlurVertex(uint id [[vertex_id]], constant PeelUniforms &u [[buffer(1)]]) {
    BlurFragment f;
    f.t = float2(id & 1, id >> 1);
    float2 t = u.slot.xy + f.t * u.slot.zw;
    f.position = float4(t.x * 2.0 - 1.0, 1.0 - t.y * 2.0, 0.0, 1.0);
    return f;
}

constant float blurWeights[4] = {1.0, 0.726149, 0.278037, 0.056135};

// Half of the blur, across or down. The two shadows have a step of their own.
fragment float4 peelBlurFragment(BlurFragment f [[stage_in]], constant PeelUniforms &u [[buffer(1)]], constant float2 &along [[buffer(2)]],
                                 texture2d<float> shadow [[texture(1)]]) {
    float2 a = 0.0;
    float sum = 0.0;
    for (int i = -3; i <= 3; i++) {
        float w = blurWeights[abs(i)];
        a.r += shadowAt(shadow, f.t + along * float(i) * u.spread / u.tile.zw, u).r * w;
        if (u.touching > 0.0) a.g += shadowAt(shadow, f.t + along * float(i) * 1.5 / u.tile.zw, u).g * w;
        sum += w;
    }
    return float4(a / sum, 0.0, 0.0);
}

struct CastFragment {
    float4 position [[position]];
    float2 t;
    float y;
};

vertex CastFragment peelCastVertex(uint id [[vertex_id]], constant PeelUniforms &u [[buffer(1)]]) {
    CastFragment f;
    f.t = float2(id & 1, id >> 1);
    f.y = u.tile.y + f.t.y * u.tile.w;
    float2 t = (u.tile.xy + f.t * u.tile.zw - u.viewOrigin) / u.view;
    f.position = float4(t.x * 2.0 - 1.0, 1.0 - t.y * 2.0, 0.0, 1.0);
    return f;
}

fragment float4 peelCastFragment(CastFragment f [[stage_in]], constant PeelUniforms &u [[buffer(1)]],
                                 texture2d<float> shadow [[texture(1)]]) {
    float a = shadowAt(shadow, f.t, u).r;
    // A little noise, so a wide soft shadow has no bands.
    float grain = fract(52.9829189 * fract(dot(f.position.xy, float2(0.06711056, 0.00583715)))) - 0.5;
    a *= mix(shown(f.y, u), 1.0, u.loose);
    return float4(0.0, 0.0, 0.0, max(0.0, a + grain * smoothstep(0.0, 0.01, a) / 255.0));
}
