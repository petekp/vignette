#include "InkGelLight.h"

// A pin's gel in one pass (`PinGelPieces`). A rounded box's field is worked out where the light pass
// reads it, so no texture keeps it. Only the pieces of the layer the light reaches are drawn, packed into
// a sheet.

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
};

struct PieceVaryings {
    float4 position [[position]];
    float2 shift [[flat]];
};

vertex PieceVaryings gelPieceVertex(uint id [[vertex_id]], const device PieceVertex *vertices [[buffer(0)]],
                                    constant float2 &sheet [[buffer(1)]]) {
    PieceVertex v = vertices[id];
    return PieceVaryings{float4(v.pos.x / sheet.x * 2 - 1, 1 - v.pos.y / sheet.y * 2, 0, 1), v.shift};
}

static bool within(float2 p, float4 box) { return p.x >= box.x && p.y >= box.y && p.x < box.z && p.y < box.w; }

/// What the field texture would hold at `pixel`: the nearest box's field, in the texture's half floats, or
/// its clear value where no box's light reaches.
static float4 nearest(float2 pixel, const device GelBox *boxes, uint count, constant GelUniforms &uni) {
    float4 field = float4(10000, 1, 0, 0);
    float depth = 1;
    for (uint i = 0; i < count; i++) {
        GelBox box = boxes[i];
        if (!within(pixel, box.outer) || within(pixel, box.hole)) continue;
        float4 one = boxField(pixel, float2(box.centre), float2(box.extent), box.radius, box.tint, box.rod, uni);
        float d = fieldDepth(one.x);
        if (d < depth) { depth = d; field = one; }
    }
    return float4(half4(field));
}

/// `slope` of the boxes' field, worked out rather than read.
static float2 boxSlope(float2 pixel, float sd, float span, const device GelBox *boxes, uint count, constant GelUniforms &uni) {
    float limit = sd + 2.0 * span;
    float right = min(nearest(pixel + float2(span, 0), boxes, count, uni).x, limit);
    float left = min(nearest(pixel - float2(span, 0), boxes, count, uni).x, limit);
    float down = min(nearest(pixel + float2(0, span), boxes, count, uni).x, limit);
    float up = min(nearest(pixel - float2(0, span), boxes, count, uni).x, limit);
    return float2(right - left, down - up) / (2.0 * span);
}

fragment float4 gelPieceLight(PieceVaryings in [[stage_in]], constant GelUniforms &uni [[buffer(1)]],
                              constant float4 *palette [[buffer(2)]], const device GelBox *boxes [[buffer(3)]],
                              constant uint &count [[buffer(4)]]) {
    float2 pixel = in.position.xy + in.shift;
    float4 here = nearest(pixel, boxes, count, uni);
    if (unlit(here.x, uni)) return float4(0);
    return lit(here, boxSlope(pixel, here.x, 2, boxes, count, uni), boxSlope(pixel, here.x, 8, boxes, count, uni), pixel, uni, palette);
}
