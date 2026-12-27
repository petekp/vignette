#include "InkGelLight.h"

// A pin's gel in one pass (`PinGelPieces`). The distance to a rounded box's edge is worked out where a pixel is
// lit, so no texture keeps it. Only the pieces of the layer the light reaches are drawn, packed into a sheet.

// A rounded box's tint (`GelBox.tint`), a whole number: its square corner plus 1 (0 for none) in
// bits 0-2, its colour's place in the light pass's palette in bits 3-5, how deep its edge is, 0 to 63,
// in bits 6-11, bit 12 set when it has no border, and how solid it is, 0 to 63, in bits 13-18. `boxField` hands
// it to `lit` as 1, plus 1 for a box rather than a rod, plus the palette place times 2, plus the depth times 16,
// plus 1024 for no border, plus how solid it is times 2048.
struct BoxTint {
    int sharp;
    int colour;
    int depth;
    bool borderless;
    int solid;
};

static BoxTint boxTint(float rb) {
    int code = int(rb + 0.5);
    return BoxTint{(code & 7) - 1, (code >> 3) & 7, (code >> 6) & 63, ((code >> 12) & 1) != 0, (code >> 13) & 63};
}

/// The signed distance from `p` to a box of half size `extent` round the origin, each corner rounded
/// by its own radius: top left, top right, bottom right, bottom left, with y down.
static float roundedBox(float2 p, float2 extent, float4 radii) {
    float r = p.x > 0 ? (p.y > 0 ? radii.z : radii.y) : (p.y > 0 ? radii.w : radii.x);
    float2 q = abs(p) - extent + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

/// The shimmer's wavelength, px.
static float shimmerPeriod(constant GelUniforms &uni) { return 2 * M_PI_F * max(uni.lightPlace.x, 1.0) * uni.scale; }

/// The signed distance from `pixel` to the edge of a rounded box round `centre`: its half size `extent`, its
/// corners `radius` round but the one `tintCode` names (`boxTint`), which is `sharpRadius` round. With `rod`
/// above 0, to the edge of a rod that many px either side of the box's.
static float boxDistance(float2 pixel, float2 centre, float2 extent, float radius, float sharpRadius, float tintCode, float rod) {
    int sharp = boxTint(tintCode).sharp;
    float4 radii = float4(radius);
    if (sharp >= 0) radii[sharp] = sharpRadius;
    float box = roundedBox(pixel - centre, extent, radii);
    return rod > 0 ? abs(box) - rod : box;
}

/// The field at `pixel` of the box or the rod `boxDistance` takes. A box is bevelled, and domed where -rod,
/// its dome's radius, is above 0.
static float4 boxField(float2 pixel, float2 centre, float2 extent, float radius, float sharpRadius, float tintCode, float rod,
                       constant GelUniforms &uni) {
    BoxTint tint = boxTint(tintCode);
    bool isRod = rod > 0;
    float fieldTint = 1 + (isRod ? 0 : 1) + tint.colour * 2 + tint.depth * 16 + (tint.borderless ? 1024 : 0) + tint.solid * 2048;
    return float4(boxDistance(pixel, centre, extent, radius, sharpRadius, tintCode, rod), isRod ? rod : -rod,
                  fmod(pixel.x + pixel.y + uni.offset.z + uni.offset.w, shimmerPeriod(uni)), fieldTint);
}

/// A rounded box as `boxField` takes it, and the pixels its light reaches: `outer` but not `hole`, each its
/// left, top, right and bottom, px. The hole of a box with none is empty.
struct GelBox {
    packed_float2 centre;
    packed_float2 extent;
    float radius, tint, rod, sharpRadius;
    float4 outer;
    float4 hole;
    /// x: how far the surfaces reach for each other where the box melts into the boxes before it, px. y: how far its
    /// highlight runs on along its sides (`lit`). z: above 0 in a gel whose boxes melt together, which all have the first one's look.
    float4 melt;
    /// A pin on its way is a drop and no box: the hull of a circle `radius` round at `centre` and one `sharpRadius` round,
    /// `extent` from it, in a space that `stretch` takes a pixel's place into: xx, xy and yy of a symmetric matrix that
    /// keeps the area. w is above 0 for a drop.
    float4 stretch;
    /// A band of light on its way over the shape: its direction by its strength, how far along that way it is from `centre`,
    /// px, and half its width.
    float4 ripple;
    /// xy: how far the shape leans, as the light sees it.
    float4 leans;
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

/// The signed distance from `p` to the edge of a drop. Its stretch bends the distance, which its slope corrects.
static float dropDistance(float2 p, GelBox box) {
    float2 at = p - float2(box.centre), q = float2(dot(box.stretch.xy, at), dot(box.stretch.yz, at)), tail = float2(box.extent);
    float far = length(tail), narrows = box.radius - box.sharpRadius, d;
    float2 grows;
    if (far <= narrows + 0.001) {
        d = length(q) - box.radius;
        grows = q / max(length(q), 0.001);
    } else {
        float2 along = tail / far, across = float2(-along.y, along.x);
        float2 on = float2(dot(across, q), dot(along, q));
        float b = narrows / far, a = sqrt(max(1 - b * b, 0.0)), k = a * on.y - b * abs(on.x);
        float2 round = k > a * far ? on - float2(0, far) : on, flat = float2(on.x < 0 ? -a : a, b);
        bool isFlat = k >= 0 && k <= a * far;
        d = isFlat ? dot(on, flat) - box.radius : length(round) - (k < 0 ? box.radius : box.sharpRadius);
        float2 out = isFlat ? flat : round / max(length(round), 0.001);
        grows = across * out.x + along * out.y;
    }
    return d / max(length(float2(dot(box.stretch.xy, grows), dot(box.stretch.yz, grows))), 0.2);
}

/// How far `box` leans at `pixel`, with the band of light on its way over it.
static float2 leaning(float2 pixel, GelBox box) {
    float strength = length(box.ripple.xy);
    if (strength <= 0) return box.leans.xy;
    float2 way = box.ripple.xy / strength;
    float x = (dot(pixel - float2(box.centre), way) - box.ripple.z) / max(box.ripple.w, 1.0);
    return box.leans.xy + box.ripple.xy * x * exp(-x * x);
}

/// The signed distance from `p` to the edge of `box`.
static float edgeDistance(float2 p, GelBox box) {
    if (box.stretch.w > 0) return dropDistance(p, box);
    return boxDistance(p, float2(box.centre), float2(box.extent), box.radius, box.sharpRadius, box.tint, box.rod);
}

/// The distances to `box` from `span` px right of, left of, below and above `pixel`.
static float4 around(float2 pixel, float span, GelBox box) {
    return float4(edgeDistance(pixel + float2(span, 0), box), edgeDistance(pixel - float2(span, 0), box),
                  edgeDistance(pixel + float2(0, span), box), edgeDistance(pixel - float2(0, span), box));
}

/// How the distance grows at a pixel, from the distances `span` px round it.
static float2 slope(float4 around, float span) { return float2(around.x - around.y, around.z - around.w) / (2.0 * span); }

/// A place on the one surface that boxes melt into.
struct Melted {
    float d;       // the distance to the surface, px
    float runs;    // how far its highlight runs on there
    float shared;  // how much of the place belongs to more than one box
    float crease;  // how near it is to a tight crease between two
    float rod;     // the `rod` of the box it belongs to, and how that leans, blended between two
    float2 leans;
};

static Melted melted(float2 p, const device GelBox *boxes, uint count) {
    float d = edgeDistance(p, boxes[0]), runs = boxes[0].melt.y, shared = 0, crease = 0, rod = boxes[0].rod;
    float2 leans = leaning(p, boxes[0]);
    for (uint i = 1; i < count; i++) {
        GelBox box = boxes[i];
        float next = edgeDistance(p, box), reach = max(box.melt.x, 0.01);
        float near = max(reach - abs(d - next), 0.0) / reach;
        crease = max(crease, (1 - smoothstep(0.0, 16.0, abs(d - next))) * (1 - smoothstep(6.0, 30.0, reach))
                     * (1 - smoothstep(2.0, 8.0, max(d, next))));
        float own = clamp(0.5 + 0.5 * (d - next) / reach, 0.0, 1.0);
        runs = mix(runs, box.melt.y, own);
        rod = mix(rod, box.rod, own);
        leans = mix(leans, leaning(p, box), own);
        d = min(d, next) - near * near * reach / 4;
        shared = max(shared, near);
    }
    return Melted{d, runs, shared, crease, rod, leans};
}

static float4 meltedAround(float2 pixel, float span, const device GelBox *boxes, uint count) {
    return float4(melted(pixel + float2(span, 0), boxes, count).d, melted(pixel - float2(span, 0), boxes, count).d,
                  melted(pixel + float2(0, span), boxes, count).d, melted(pixel - float2(0, span), boxes, count).d);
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
    return sign(d) * 2 * far / (line + sqrt(line * line + 2 * bends * shared * (1 - grows * grows) * far));
}

fragment float4 gelPieceLight(PieceVaryings in [[stage_in]], constant GelUniforms &uni [[buffer(1)]],
                              constant float4 *palette [[buffer(2)]], const device GelBox *all [[buffer(3)]]) {
    const device GelBox *boxes = all + in.near.x;
    uint count = in.near.y, nearest = count;
    float2 pixel = in.position.xy + in.shift;
    if (count > 1 && boxes[0].melt.z > 0) {
        Melted surface = melted(pixel, boxes, count);
        if (unlit(surface.d, uni)) return float4(0);
        GelBox box = boxes[0];
        float4 here = boxField(pixel, float2(box.centre), float2(box.extent), box.radius, box.sharpRadius, box.tint, surface.rod, uni);
        float4 near = meltedAround(pixel, 2, boxes, count);
        float2 side = slope(near, 2), wide = slope(meltedAround(pixel, 8, boxes, count), 8);
        float corners = melted(pixel + 2, boxes, count).d + melted(pixel - 2, boxes, count).d, grows = length(side);
        here.x = straightened(surface.d, near, corners, grows, surface.shared);
        // The highlight fades toward a tight crease, where it would turn a corner within a pixel or two.
        return lit(here, side, wide, pixel, uni, palette, surface.runs, grows * (1 - surface.crease), surface.leans);
    }
    float sd = 10000;
    for (uint i = 0; i < count; i++) {
        GelBox box = boxes[i];
        if (!within(pixel, box.outer) || within(pixel, box.hole)) continue;
        float d = edgeDistance(pixel, box);
        if (d < sd) { sd = d; nearest = i; }
    }
    if (nearest == count || unlit(sd, uni)) return float4(0);
    // Over 8 px a distance changes by at most 8, so a box 16 px farther than the nearest is never nearer there.
    float4 near = float4(sd + 4), wide = float4(sd + 16);
    for (uint i = 0; i < count; i++) {
        GelBox box = boxes[i];
        if (i != nearest && edgeDistance(pixel, box) >= sd + 16) continue;
        near = min(near, around(pixel, 2, box));
        wide = min(wide, around(pixel, 8, box));
    }
    GelBox box = boxes[nearest];
    float4 here = boxField(pixel, float2(box.centre), float2(box.extent), box.radius, box.sharpRadius, box.tint, box.rod, uni);
    if (box.stretch.w <= 0) return lit(here, slope(near, 2), slope(wide, 8), pixel, uni, palette);
    here.x = sd;
    return lit(here, slope(near, 2), slope(wide, 8), pixel, uni, palette, 0, 1, leaning(pixel, box));
}
