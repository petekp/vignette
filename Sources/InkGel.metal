#include "InkGelLight.h"

// The person's live ink: one soft rod, lit as a pin's gel is (`lit` in InkGelLight.h).
//
// A mark is drawn in two passes. The field pass writes, for
// every pixel near the mark, its signed distance to the mark's edge: each segment of the line as a
// capsule, the arrowhead as a rounded triangle, and the depth test keeps the nearest, so the line, its
// joins and its head are one shape. The light pass lights that shape as one surface, and draws its
// shadow from the same distance.

struct GelVertex {
    packed_float2 pos;  // px from the layer's top-left, y down
    packed_float2 a;    // a segment's start, px; unused for the head
    packed_float2 b;    // its end
    float ra, rb;       // its half width at each end, px
    float kind;         // 0 a segment, 1 the head
};

struct FieldVaryings {
    float4 position [[position]];
    float2 pixel;
    // The same at every vertex of a piece.
    float2 a [[flat]];
    float2 b [[flat]];
    float ra [[flat]];
    float rb [[flat]];
    float kind [[flat]];
};

struct FieldOut {
    float2 field [[color(0)]];  // the signed distance to the edge and the half width there, px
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
    out.a = float2(v.a) - shift; out.b = float2(v.b) - shift;
    out.ra = v.ra; out.rb = v.rb; out.kind = v.kind;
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

/// The field's depth, nearer the deeper inside a part a pixel is.
static float fieldDepth(float sd) { return clamp((sd + 1024) / 4096, 0.0, 1.0); }

fragment FieldOut gelField(FieldVaryings in [[stage_in]], constant GelUniforms &uni [[buffer(1)]]) {
    FieldOut out;
    float sd, r;
    if (in.kind < 0.5) {
        // A capsule whose half width runs from `ra` to `rb`.
        float2 ba = in.b - in.a;
        float t = clamp(dot(in.pixel - in.a, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
        r = mix(in.ra, in.rb, t);
        sd = length(in.pixel - in.a - ba * t) - r;
    } else {
        // The head, its corners rounded, shrunk toward its middle while it comes in.
        sd = polygon(in.pixel, uni, uni.offset.xy) - uni.headShape.y + uni.headShape.z;
        r = uni.headMore.x;
    }
    out.field = float2(sd, r);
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
                         constant GelUniforms &uni [[buffer(1)]], constant GelLook &look [[buffer(4)]]) {
    uint2 place = uint2(in.position.xy);
    float2 here = field.read(place).xy;
    float radius = max(here.y, 0.5), out = max(1 + here.x / radius, 0.0);
    Surface at;
    at.swell = 1 - out * out;
    at.grows = -2 * out / radius * slope(field, place, here.x, 2);
    at.radius = radius;
    at.depth = -here.x;
    at.middle = uni.offset.zw;
    at.hue = uni.light.rgb;
    at.deepHue = uni.deep.rgb;
    at.turns = uni.deep.a;
    at.ground = uni.headMore.y;
    at.runs = 0;
    at.leans = float2(0);
    return lit(at, in.position.xy, uni, look);
}
