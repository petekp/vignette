#include "InkGelLight.h"

// A pin's gel in one pass (`PinGelPieces`). The distance to a rounded box's edge is worked out where a pixel is
// lit, so no texture keeps it. Only the pieces of the layer the light reaches are drawn, packed into a sheet.

// A rounded box's tint (`GelBox.tint`), a whole number: its square corner plus 1 (0 for none) in
// bits 0-2, its colour's place in the light pass's palette in bits 3-5, how deep its edge is, 0 to 63,
// in bits 6-11, and bit 12 set when it has no border. `boxField` hands it to `lit` as 1, plus 1 for a box
// rather than a rod, plus the palette place times 2, plus the depth times 16, plus 1024 for no border.
struct BoxTint {
    int sharp;
    int colour;
    int depth;
    bool borderless;
};

static BoxTint boxTint(float rb) {
    int code = int(rb + 0.5);
    return BoxTint{(code & 7) - 1, (code >> 3) & 7, (code >> 6) & 63, (code >> 12) != 0};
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
/// corners `radius` round but the one `tintCode` names (`boxTint`), which is square. With `rod` above 0, to
/// the edge of a rod that many px either side of the box's.
static float boxDistance(float2 pixel, float2 centre, float2 extent, float radius, float tintCode, float rod) {
    int sharp = boxTint(tintCode).sharp;
    float4 radii = float4(radius);
    if (sharp >= 0) radii[sharp] = 0;
    float box = roundedBox(pixel - centre, extent, radii);
    return rod > 0 ? abs(box) - rod : box;
}

/// The field at `pixel` of the box or the rod `boxDistance` takes. A box is bevelled, and domed where -rod,
/// its dome's radius, is above 0.
static float4 boxField(float2 pixel, float2 centre, float2 extent, float radius, float tintCode, float rod,
                       constant GelUniforms &uni) {
    BoxTint tint = boxTint(tintCode);
    bool isRod = rod > 0;
    float fieldTint = 1 + (isRod ? 0 : 1) + tint.colour * 2 + tint.depth * 16 + (tint.borderless ? 1024 : 0);
    return float4(boxDistance(pixel, centre, extent, radius, tintCode, rod), isRod ? rod : -rod,
                  fmod(pixel.x + pixel.y + uni.offset.z + uni.offset.w, shimmerPeriod(uni)), fieldTint);
}

/// A rounded box as `boxField` takes it, and the pixels its light reaches: `outer` but not `hole`, each its
/// left, top, right and bottom, px. The hole of a box with none is empty.
struct GelBox {
    packed_float2 centre;
    packed_float2 extent;
    float radius, tint, rod, unused;
    float4 outer;
    float4 hole;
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

/// The signed distance from `p` to the edge of `box`.
static float edgeDistance(float2 p, GelBox box) {
    return boxDistance(p, float2(box.centre), float2(box.extent), box.radius, box.tint, box.rod);
}

/// The distances to `box` from `span` px right of, left of, below and above `pixel`.
static float4 around(float2 pixel, float span, GelBox box) {
    return float4(edgeDistance(pixel + float2(span, 0), box), edgeDistance(pixel - float2(span, 0), box),
                  edgeDistance(pixel + float2(0, span), box), edgeDistance(pixel - float2(0, span), box));
}

/// How the distance grows at a pixel, from the distances `span` px round it.
static float2 slope(float4 around, float span) { return float2(around.x - around.y, around.z - around.w) / (2.0 * span); }

fragment float4 gelPieceLight(PieceVaryings in [[stage_in]], constant GelUniforms &uni [[buffer(1)]],
                              constant float4 *palette [[buffer(2)]], const device GelBox *all [[buffer(3)]]) {
    const device GelBox *boxes = all + in.near.x;
    uint count = in.near.y, nearest = count;
    float2 pixel = in.position.xy + in.shift;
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
    float4 here = boxField(pixel, float2(box.centre), float2(box.extent), box.radius, box.tint, box.rod, uni);
    return lit(here, slope(near, 2), slope(wide, 8), pixel, uni, palette);
}
