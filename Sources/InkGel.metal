#include "InkGelLight.h"

// The person's live ink as adaptive ice (docs/live-ink-gel-2026-10-12.md): one soft rod lit from the
// top left. Over dark content it is luminous ice, a white core falling to a cool blue. Over light
// content a deep blue sheath grows in from its edge, so it keeps its contrast on any window.
//
// A mark is drawn in two passes (docs/live-ink-one-material-2026-10-13.md). The field pass writes, for
// every pixel near the mark, its signed distance to the mark's edge: each segment of the line as a
// capsule, the arrowhead as a rounded triangle, and the depth test keeps the nearest, so the line, its
// joins and its head are one shape. The light pass lights that shape as one surface, and draws its
// glow and shadow from the same distance.

struct GelVertex {
    packed_float2 pos;  // px from the layer's top-left, y down
    packed_float2 a;    // a segment's start, px; unused for the head
    packed_float2 b;    // its end
    float ra, rb;       // its half width at each end, px
    float s;            // px along the line at its start
    float kind;         // 0 a segment, 1 the head, 2 a rounded box (a comment's pin, area or rim)
    // A rounded box's a is its centre and b its half size, px; ra its corners' radius, px; rb its tint
    // (`boxTint`); s a rod's half width along its edge, px, or for the box itself its dome's radius,
    // px, negated.
};

struct FieldVaryings {
    float4 position [[position]];
    float2 pixel;
    // The same at every vertex of a piece.
    float2 a [[flat]];
    float2 b [[flat]];
    float ra [[flat]];
    float rb [[flat]];
    float s [[flat]];
    float kind [[flat]];
};

struct FieldOut {
    // The signed distance to the edge in px and the half width there (a box's dome radius). Then for a
    // rounded box the shimmer's phase and its `fieldTint`; for live ink its length along the line in pt,
    // in two parts (`alongLine`).
    float4 field [[color(0)]];
    float depth [[depth(any)]];
};

vertex FieldVaryings gelFieldVertex(uint id [[vertex_id]], const device GelVertex *vertices [[buffer(0)]],
                                    constant GelUniforms &uni [[buffer(1)]]) {
    GelVertex v = vertices[id];
    FieldVaryings out;
    float2 shift = uni.offset.xy;
    float2 pos = float2(v.pos) - shift;
    out.position = float4(pos.x / uni.size.x * 2 - 1, 1 - pos.y / uni.size.y * 2, 0, 1);
    out.pixel = pos;
    // A rounded box's b is its half size, which no shift moves.
    bool box = v.kind > 1.5;
    out.a = float2(v.a) - shift; out.b = box ? float2(v.b) : float2(v.b) - shift;
    out.ra = v.ra; out.rb = v.rb; out.s = v.s; out.kind = v.kind;
    return out;
}

/// The signed distance from `p` to a convex polygon's edge, negative inside.
static float polygon(float2 p, constant GelUniforms &uni, float2 shift) {
    int count = int(uni.headShape.x);
    float2 first = uni.head[0].xy - shift;
    float d = dot(p - first, p - first);
    float inside = 1;
    for (int i = 0, j = count - 1; i < count; j = i, i++) {
        float2 vi = (i % 2 == 0 ? uni.head[i / 2].xy : uni.head[i / 2].zw) - shift;
        float2 vj = (j % 2 == 0 ? uni.head[j / 2].xy : uni.head[j / 2].zw) - shift;
        float2 e = vj - vi, w = p - vi;
        float2 q = w - e * clamp(dot(w, e) / max(dot(e, e), 1e-6), 0.0, 1.0);
        d = min(d, dot(q, q));
        bool3 c = bool3(p.y >= vi.y, p.y < vj.y, e.x * w.y > e.y * w.x);
        if (all(c) || all(!c)) inside = -inside;
    }
    return inside * sqrt(d);
}

fragment FieldOut gelField(FieldVaryings in [[stage_in]], constant GelUniforms &uni [[buffer(1)]]) {
    FieldOut out;
    if (in.kind > 1.5) {
        out.field = boxField(in.pixel, in.a, in.b, in.ra, in.rb, in.s, uni);
        out.depth = fieldDepth(out.field.x);
        return out;
    }
    float sd, r, s;
    if (in.kind < 0.5) {
        // A capsule whose half width runs from `ra` to `rb`.
        float2 ba = in.b - in.a;
        float t = clamp(dot(in.pixel - in.a, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
        r = mix(in.ra, in.rb, t);
        sd = length(in.pixel - in.a - ba * t) - r;
        s = in.s + t * length(ba);
    } else {
        // The head, its corners rounded, shrunk toward its middle while it comes in.
        sd = polygon(in.pixel, uni, uni.offset.xy) - uni.headShape.y + uni.headShape.z;
        r = uni.headMore.x;
        s = uni.headShape.w;
    }
    out.field = float4(sd, r, fmod(s / uni.scale, alongPart), -1 - s / uni.scale);
    out.depth = fieldDepth(sd);
    return out;
}

/// How the distance grows at `at`, from the field `span` px either side: a unit vector where one part
/// of the mark is nearest, and shorter across a line where two are equally near, so it blends between
/// their directions rather than pointing between them. A pixel past the field's reach reads as far
/// away; held near this one, it leaves the slope sound.
static float2 slope(texture2d<float, access::read> field, uint2 at, float sd, int span) {
    int2 most = int2(field.get_width() - 1, field.get_height() - 1);
    float limit = sd + 2.0 * float(span);
    float right = min(field.read(uint2(clamp(int2(at) + int2(span, 0), int2(0), most))).x, limit);
    float left = min(field.read(uint2(clamp(int2(at) - int2(span, 0), int2(0), most))).x, limit);
    float down = min(field.read(uint2(clamp(int2(at) + int2(0, span), int2(0), most))).x, limit);
    float up = min(field.read(uint2(clamp(int2(at) - int2(0, span), int2(0), most))).x, limit);
    return float2(right - left, down - up) / (2.0 * float(span));
}

// The light pass draws the field pass's triangles again, so it shades only the pixels near the mark.
// Where they overlap, each draws the same colour from the same field.
fragment float4 gelLight(FieldVaryings in [[stage_in]], texture2d<float, access::read> field [[texture(0)]],
                         constant GelUniforms &uni [[buffer(1)]], constant float4 *palette [[buffer(2)]]) {
    uint2 at = uint2(in.position.xy);
    float4 here = field.read(at);
    if (unlit(here.x, uni)) return float4(0);
    return lit(here, slope(field, at, here.x, 2), slope(field, at, here.x, 8), in.position.xy, uni, palette);
}
