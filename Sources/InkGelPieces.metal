#include "InkGlass.h"

// A pin's gel in one pass (`PinGelPieces`). The distance to a rounded box's edge is worked out where a pixel is
// lit, so no texture keeps it. Only the pieces of the layer the light reaches are drawn, packed into a sheet.

// A rounded box's tint (`GelBox.tint`), a whole number: its square corner plus 1 (0 for none) in bits 0-2, its colour's
// place in the palette in bits 3-5, and what it lies on (`Surface.ground`), 0 to 63, in bits 6-11.
struct BoxTint {
    int sharp;
    int colour;
    float ground;
};

static BoxTint boxTint(float tint) {
    int code = int(tint + 0.5);
    return BoxTint{(code & 7) - 1, (code >> 3) & 7, float((code >> 6) & 63) / 63};
}

/// A rounded box round `centre`, its half size `extent`, its corners `radius` round but the one its tint names, which is
/// `sharpRadius` round. With `rod` above 0 it is a rod along the box's edge, that many px either side of it. Its light reaches
/// `outer` but not `hole`, each its left, top, right and bottom, px. The hole of a box with none is empty.
struct GelBox {
    packed_float2 centre;
    packed_float2 extent;
    float radius, tint, rod, sharpRadius;
    float4 outer;
    float4 hole;
    /// x: how far the surfaces reach for each other where the box melts into the boxes before it, px. y: how square its
    /// square corners are (`bodySwell`), 0 to 1. z: above 0 in a gel whose boxes melt together, which all have the first one's
    /// look.
    packed_float3 melt;
    /// Above 0 for one flat colour with no light (`GlassState`).
    float plain;
    /// A pin on its way is a drop and no box: the hull of a circle `radius` round at `centre` and one `sharpRadius` round,
    /// `extent` from it, in a space that `stretch` takes a pixel's place into: xx, xy and yy of a symmetric matrix that
    /// keeps the area. w is above 0 for a drop.
    float4 stretch;
    /// How much light it gives off, how full of it the glass is, how far it has gone out, and how far its rim waits for the
    /// light that goes round it.
    float4 state;
    /// How far it is resolved, how high it is, pt (`PinHeight`), and above 0 for one that another layer draws under this one.
    float4 more;
};

struct PieceVertex {
    float2 pos;    // px from the sheet's top-left, y down
    float2 shift;  // what takes a place on the sheet to its place on the layer, px
    uint2 near;    // the first and the number of the boxes whose light reaches the piece
};

struct PieceVaryings {
    float4 position [[position]];
    float2 shift [[flat]];
    uint2 near [[flat]];
};

vertex PieceVaryings gelPieceVertex(uint id [[vertex_id]], const device PieceVertex *vertices [[buffer(0)]],
                                    constant float2 &sheet [[buffer(1)]]) {
    PieceVertex v = vertices[id];
    return PieceVaryings{float4(v.pos.x / sheet.x * 2 - 1, 1 - v.pos.y / sheet.y * 2, 0, 1), v.shift, v.near};
}

static bool within(float2 p, float4 box) { return p.x >= box.x && p.y >= box.y && p.x < box.z && p.y < box.w; }

/// The swell of a body at `p` from its corner's middle, in shares of its radius, and how it grows: a disc's is 1 - r², a square
/// corner's the product (1 - x²)(1 - y²), `square` of the way to it. The two meet with no step in slope or curvature, so the
/// body has no crease. `to` is the way its square corner points, or,
/// where all corners are alike, the way the one nearest `p` does.
static float3 swelling(float2 p, float2 to, float square) {
    const float ease = 0.35;
    float2 t = max(p * to, 0.0), k = min(t, 1.0), rest = 1 - k * k;
    float xy = k.x * k.y, over = max(xy + ease * rest.x * rest.y, 1e-5), top = xy * xy * xy;
    float2 grows = (3 * xy * xy * k.yx * over - top * (k.yx - 2 * ease * k * rest.yx)) / (over * over) * step(t, float2(1));
    return float3(1 - dot(p, p) + square * top / over, -2 * p + square * grows * to);
}

/// The way `corner` points, y down.
static float2 pointing(int corner) { return float2(corner == 1 || corner == 2 ? 1 : -1, corner >= 2 ? 1 : -1); }

/// How far in from the edge a place is, px, from its swell and how that grows.
static float depthOf(float3 swell, float radius) {
    float out = sqrt(max(1 - swell.x, 1e-4));
    return radius * (1 - out) / clamp(length(swell.yz) * radius / (2 * out), 0.2, 2.0);
}

/// The swell of a rounded box, 0 at its edge, and how it grows a px.
static float3 bodySwell(float2 pixel, GelBox box) {
    int sharp = boxTint(box.tint).sharp;
    float radius = box.radius;
    float2 at = pixel - float2(box.centre), p = max(abs(at) - (float2(box.extent) - radius), 0.0) / radius * sign(at);
    float2 to = sharp < 0 ? sign(at) : pointing(sharp);
    float3 swell = swelling(p, to, box.melt.y);
    swell.yz /= radius;
    // Past the edge the corner's own rounding gives the distance, so a shadow follows it.
    if (sharp >= 0 && swell.x < 0 && min(p.x * to.x, p.y * to.y) > 0) {
        float2 past = max(p * to * radius - (radius - box.sharpRadius), 0.0);
        float far = length(past), out = 1 + max(far - box.sharpRadius, 0.0) / radius;
        if (far > 0) swell = mix(swell, float3(1 - out * out, -2 * out * past / far * to / radius), smoothstep(0.0, 0.05, -swell.x));
    }
    return swell;
}

/// The swell of a rod along a rounded box's edge, 1 along its middle, and how it grows a px. Inside a square corner the two
/// sides' light meets along a soft line.
static float3 rodSwell(float2 pixel, GelBox box) {
    int sharp = boxTint(box.tint).sharp;
    float2 at = pixel - float2(box.centre), ways = sign(at);
    bool isSharp = sharp >= 0 && all(ways == pointing(sharp));
    float radius = isSharp ? box.sharpRadius : box.radius, x;
    float2 corner = abs(at) - float2(box.extent) + radius, grows;
    if (corner.x > 0 && corner.y > 0) {
        x = length(corner) - radius;
        grows = normalize(corner) * ways;
    } else {
        float reach = max(-max(corner.x, corner.y) + radius - box.rod, 0.0) * 2 + 0.001;
        float near = max(reach - abs(corner.x - corner.y), 0.0) / reach, share = near * near * 0.5;
        x = max(corner.x, corner.y) + near * near * near * reach / 6 - radius;
        grows = (corner.x > corner.y ? float2(1 - share, share) : float2(share, 1 - share)) * ways;
    }
    return float3(1 - x * x / (box.rod * box.rod), -2 * x / (box.rod * box.rod) * grows);
}

/// The distance to the edge that a body `radius` round has where its swell is `swell`, px, below 0 inside it.
static float distanceAt(float swell, float radius) { return (sqrt(max(1 - swell, 0.0)) - 1) * radius; }

/// The distance to a drop's edge at `p`, px. Its stretch bends the distance, which its slope corrects.
static float dropAt(float2 p, GelBox box) {
    float2 at = p - float2(box.centre), q = float2(dot(box.stretch.xy, at), dot(box.stretch.yz, at)), tail = float2(box.extent);
    float far = length(tail), narrows = box.radius - box.sharpRadius, d, radius = box.radius, low = 1, corner = 0, asBody = 0;
    float2 grows, along = tail / max(far, 0.001);
    if (far <= narrows + 0.001) {
        d = length(q) - box.radius;
        grows = q / max(length(q), 0.001);
    } else {
        float2 across = float2(-along.y, along.x), on = float2(dot(across, q), dot(along, q));
        float b = narrows / far, a = sqrt(max(1 - b * b, 0.0)), k = a * on.y - b * abs(on.x);
        float2 round = k > a * far ? on - float2(0, far) : on, flat = float2(on.x < 0 ? -a : a, b);
        bool isFlat = k >= 0 && k <= a * far;
        d = isFlat ? dot(on, flat) - box.radius : length(round) - (k < 0 ? box.radius : box.sharpRadius);
        float2 out = isFlat ? flat : round / max(length(round), 0.001);
        grows = across * out.x + along * out.y;
        // It runs out thin toward its tip, with no step where that begins or along its middle.
        float toTip = clamp(on.y, 0.0, far), sides = smoothstep(0.0, 1.0, k / max(a * on.y, 0.001));
        radius = box.radius - b * toTip * sides;
        low = 1 - b * toTip * sides * smoothstep(0.0, 0.4, toTip / far) / box.radius;
        // A pin at rest is a drop whose sides stand square to each other. A shorter tail makes it a rounder body.
        corner = 1 - smoothstep(M_SQRT1_2_F, 1.0, b);
        asBody = smoothstep(0.42, 0.66, b);
    }
    // The stretch has no one slope in the drop's middle, where it matters least.
    float share = clamp(1 + d / radius, 0.0, 1.0);
    float slope = max(length(float2(dot(box.stretch.xy, grows), dot(box.stretch.yz, grows))), 0.2);
    d /= mix(1.0, slope, smoothstep(0.0, 0.6, share));
    if (d >= 0) return d;
    float out = max(1 + d / radius, 0.0), swell = (1 - out * out) * low;
    if (asBody > 0) {
        // Its inside is then a body's, so a pin looks the same as it leaves and as it lands. Where only one of the two reaches,
        // it keeps its own.
        float2 p = float2(dot(q, along + float2(-along.y, along.x)), dot(q, along - float2(-along.y, along.x))) * M_SQRT1_2_F / box.radius;
        float body = swelling(p, float2(1), box.melt.y * corner).x;
        swell = mix(swell, body, asBody * smoothstep(0.0, 0.25, min(body, swell)));
    }
    return distanceAt(swell, box.radius);
}

/// The distance to the edge of `box` at `p`, px, in a gel whose boxes melt together.
static float meltingAt(float2 p, GelBox box) {
    return box.stretch.w > 0 ? dropAt(p, box) : distanceAt(bodySwell(p, box).x, box.radius);
}

/// A place on the one surface that boxes melt into.
struct Melted {
    float d;       // the distance to the surface, px
    float radius;  // from its middle to its edge there, px
    float shared;  // how much of the place belongs to more than one box
    float2 middle; // of the box it belongs to, blended between two
};

static Melted melted(float2 p, const device GelBox *boxes, uint count) {
    float d = meltingAt(p, boxes[0]), radius = boxes[0].radius, shared = 0;
    float2 middle = float2(boxes[0].centre);
    for (uint i = 1; i < count; i++) {
        GelBox box = boxes[i];
        float next = meltingAt(p, box);
        float reach = max(box.melt.x, 0.01), near = max(reach - abs(d - next), 0.0) / reach;
        float own = smoothstep(-reach, reach, d - next);
        radius = mix(radius, box.radius, own);
        middle = mix(middle, float2(box.centre), own);
        d = min(d, next) - near * near * reach / 4;
        shared = max(shared, near);
    }
    return Melted{d, radius, shared, middle};
}

/// The swell of the surface at `at`.
static float swellOf(Melted at) {
    float out = max(1 + at.d / at.radius, 0.0);
    return 1 - out * out;
}

/// How far the edge is from a place where surfaces melt together. `d` grows too slowly there and bends, so it is read
/// as a curve and not a line, from `d` 2 px round the place and the sum of two `corners` 2 px across.
static float straightened(float d, float4 near, float corners, float grows, float shared) {
    float xx = (near.x + near.y - 2 * d) / 4, yy = (near.z + near.w - 2 * d) / 4;
    float xy = (corners + 2 * d - near.x - near.y - near.z - near.w) / 8;
    float middle = (xx + yy) / 2, most = length(float2((xx - yy) / 2, xy));
    // The way to the nearest edge is the one along which it bends toward it. Far inside, a round pin's own middle bends too.
    float bends = d > 0 ? max(most - middle, 0.0) : max(middle + most, 0.0) * (1 - smoothstep(6.0, 14.0, -d));
    float line = mix(1.0, clamp(grows, 0.05, 1.0), shared), far = abs(d);
    return sign(d) * 2 * far / (line + sqrt(line * line + 2 * bends * shared * max(1 - grows * grows, 0.0) * far));
}

static Surface tinted(GelBox box, constant float4 *palette) {
    BoxTint tint = boxTint(box.tint);
    float4 deep = palette[tint.colour * 2 + 1];
    Surface at;
    at.middle = float2(box.centre);
    at.hue = palette[tint.colour * 2].rgb;
    at.deepHue = deep.rgb;
    at.turns = deep.a;
    at.ground = tint.ground;
    return at;
}

/// The surface of the one body `boxes` melt into.
static Surface meltedSurface(float2 pixel, const device GelBox *boxes, uint count, constant float4 *palette) {
    Melted here = melted(pixel, boxes, count);
    Melted right = melted(pixel + float2(2, 0), boxes, count), left = melted(pixel - float2(2, 0), boxes, count);
    Melted down = melted(pixel + float2(0, 2), boxes, count), up = melted(pixel - float2(0, 2), boxes, count);
    float corners = melted(pixel + 2, boxes, count).d + melted(pixel - 2, boxes, count).d;
    float grows = length(float2(right.d - left.d, down.d - up.d)) / 4;
    Surface at = tinted(boxes[0], palette);
    at.swell = swellOf(here);
    at.grows = float2(swellOf(right) - swellOf(left), swellOf(down) - swellOf(up)) / 4;
    at.radius = here.radius;
    // Away from a join a drop's depth is a body's, so its edge stays as it is while a pin leaves and lands.
    float joined = -straightened(here.d, float4(right.d, left.d, down.d, up.d), corners, grows, here.shared);
    at.depth = mix(depthOf(float3(at.swell, at.grows), at.radius), joined, smoothstep(0.0, 0.3, here.shared));
    at.middle = here.middle;
    return at;
}

/// The surface of `box` alone.
static Surface surface(float2 pixel, GelBox box, constant float4 *palette) {
    Surface at = tinted(box, palette);
    float3 swell = box.rod > 0 ? rodSwell(pixel, box) : bodySwell(pixel, box);
    at.swell = swell.x;
    at.grows = swell.yz;
    at.radius = box.rod > 0 ? box.rod : box.radius;
    at.depth = depthOf(swell, at.radius);
    return at;
}

static GlassState stateOf(GelBox box) {
    return GlassState{box.state.x, box.state.y, box.state.z, box.more.x, box.state.w, box.more.y, box.rod > 0, box.plain > 0};
}

/// How far inside `box` or its rod `p` is, px, for its shadow, whose tip is `rounder` px rounder.
static float insideAt(float2 p, GelBox box, float rounder) {
    if (box.rod > 0) return box.rod * (1 - sqrt(max(1 - rodSwell(p, box).x, 0.0)));
    float2 at = p - float2(box.centre);
    int sharp = boxTint(box.tint).sharp;
    bool isSharp = sharp < 0 || all(sign(at) == pointing(sharp));
    float radius = isSharp ? min(box.sharpRadius + rounder, box.radius) : box.radius;
    float2 corner = abs(at) - float2(box.extent) + radius;
    return radius - length(max(corner, 0.0)) - min(max(corner.x, corner.y), 0.0);
}

/// The same for a drop. Its tail ends sooner, so its sides stay where they are.
static float insideDrop(float2 p, GelBox box, float rounder) {
    float end = min(box.sharpRadius + rounder, box.radius);
    box.extent = float2(box.extent) * (box.radius - end) / max(box.radius - box.sharpRadius, 0.001);
    box.sharpRadius = end;
    return -dropAt(p, box);
}

/// The same for the one body `boxes` melt into.
static float insideMelted(float2 p, const device GelBox *boxes, uint count, float rounder) {
    float inside = 0;
    for (uint i = 0; i < count; i++) {
        GelBox box = boxes[i];
        float next = box.stretch.w > 0 ? insideDrop(p, box, rounder) : insideAt(p, box, rounder);
        float reach = max(box.melt.x, 0.01), near = max(reach - abs(inside - next), 0.0) / reach;
        inside = i == 0 ? next : max(inside, next) + near * near * reach / 4;
    }
    return inside;
}

/// Whether a place shows none of its marker's shadow: the glass hides it, or it casts none.
static bool hidesShadow(Surface at, GlassState is, constant GlassLook &look) {
    return is.isPlain || look.onlyLight > 0 || (!is.isRod && at.depth > 1);
}

/// `box` at `pixel`, with `back` bent through it.
static float4 laid(float2 pixel, GelBox box, float4 back, constant float4 *palette, constant GelUniforms &uni, constant GlassLook &look) {
    Surface at = surface(pixel, box, palette);
    GlassState is = stateOf(box);
    float held = hidesShadow(at, is, look) ? -1e6
        : insideAt(pixel + shadowWay(at, is, pixel, uni, look), box, 1.6 * shadowWidth(is, look) * look.point);
    return glass(at, is, held, pixel, back, uni, look);
}

fragment float4 gelPieceLight(PieceVaryings in [[stage_in]], constant GelUniforms &uni [[buffer(1)]],
                              constant float4 *palette [[buffer(2)]], const device GelBox *all [[buffer(3)]],
                              constant GlassLook &look [[buffer(4)]], constant GlassBackdrop &back [[buffer(5)]],
                              texture2d<float> picture [[texture(0)]], texture2d<float> marks [[texture(1)]]) {
    const device GelBox *boxes = all + in.near.x;
    uint count = in.near.y;
    float2 pixel = in.position.xy + in.shift;
    if (count == 0) return float4(0);
    if (boxes[0].melt.z > 0 || boxes[0].stretch.w > 0) {
        Surface at = meltedSurface(pixel, boxes, count, palette);
        GlassState is = stateOf(boxes[0]);
        float held = hidesShadow(at, is, look) ? -1e6
            : insideMelted(pixel + shadowWay(at, is, pixel, uni, look), boxes, count, 1.6 * shadowWidth(is, look) * look.point);
        float4 bent = float4(0);
        if (back.share > 0 && at.depth > -1) bent = float4(pictureAt(bentTo(at, is, pixel, back.bend, look), back, look, picture, marks), back.share);
        return glass(at, is, held, pixel, bent, uni, look);
    }
    // Each box lies over those before it, and so does the light it throws.
    float4 seen = float4(0);
    for (uint i = 0; i < count; i++) {
        GelBox box = boxes[i];
        if (box.more.z > 0 || !within(pixel, box.outer) || within(pixel, box.hole)) continue;
        float4 bent = float4(0);
        if (back.share > 0 && box.plain <= 0) {
            Surface at = surface(pixel, box, palette);
            GlassState is = stateOf(box);
            if (depthIn(at, is, look) * look.point > -1) {
                float3 from = bentTo(at, is, pixel, back.bend, look);
                float3 page = encoded(pictureAt(from, back, look, picture, marks));
                // The markers and the outlines under it, as clear glass.
                for (uint j = 0; j < i; j++) {
                    GelBox under = boxes[j];
                    if (!within(from.xy, under.outer) || within(from.xy, under.hole)) continue;
                    float4 lies = laid(from.xy, under, float4(0), palette, uni, look);
                    page = lies.rgb + page * (1 - lies.a);
                }
                bent = float4(decoded(page), back.share);
            }
        }
        float4 over = laid(pixel, box, bent, palette, uni, look);
        seen = over + seen * (1 - over.a);
    }
    return seen;
}
