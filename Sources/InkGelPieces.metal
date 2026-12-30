#include "InkGelSurface.h"

// A pin's gel in one pass (`PinGelPieces`). The distance to a rounded box's edge is worked out where a pixel is
// lit, so no texture keeps it. Only the pieces of the layer the light reaches are drawn, packed into a sheet.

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

/// How far outside every shadow a place is said to be that shows none.
constant float unshaded = -1e6;

/// Whether a place shows none of its marker's shadow: the glass hides it, or it casts none.
static bool hidesShadow(GlassBody at, GlassState is, constant GlassLook &look) {
    return is.isPlain || look.onlyLight > 0 || (!is.isRod && at.depth > 1);
}

/// Whether the shadow of a marker alone ends before a place.
static bool pastShadow(GlassBody at, GlassState is, constant GlassLook &look) {
    return depthIn(at, look) < -(0.874 * is.height + 1.6 * shadowWidth(is, look) + 1);
}

/// The glass of `box` at `pixel`, with `back` bent through it.
static float4 laid(float2 pixel, GelBox box, GlassBody at, float4 back, const device GlassPaint *paints, constant GlassLook &look) {
    GlassState is = stateOf(box);
    float held = hidesShadow(at, is, look) || pastShadow(at, is, look) ? unshaded
        : insideAt(pixel + shadowWay(is, look), box, 1.6 * shadowWidth(is, look) * look.point);
    return glass(at, is, held, pixel, back, paints[paintOf(box.tint)], look);
}

/// The one body `boxes` melt into at `pixel`, whose surface there is `at`.
static float4 meltedGlass(float2 pixel, const device GelBox *boxes, uint count, GlassBody at, const device GlassPaint *paints,
                          constant GlassLook &look, constant GlassBackdrop &back, texture2d<float> picture, texture2d<float> marks) {
    GlassState is = stateOf(boxes[0]);
    // A pin that joins one whose light goes round keeps its own until it is a part of it.
    is.works *= at.first;
    float held = hidesShadow(at, is, look) ? unshaded
        : insideMelted(pixel + shadowWay(is, look), boxes, count, 1.6 * shadowWidth(is, look) * look.point);
    float4 bent = float4(0);
    if (back.share > 0 && at.depth > -1) bent = float4(pictureAt(bentTo(at, is, pixel, back.bend, look), is.isRod, back, look, picture, marks), back.share);
    return glass(at, is, held, pixel, bent, paints[paintOf(boxes[0].tint)], look);
}

/// Whether `box` is drawn as one body with the boxes after it.
static bool melts(GelBox box) { return box.melt.z > 0 || box.stretch.w > 0; }

fragment float4 gelPieceLight(PieceVaryings in [[stage_in]],
                              const device GlassPaint *paints [[buffer(2)]], const device GelBox *all [[buffer(3)]],
                              constant GlassLook &look [[buffer(4)]], constant GlassBackdrop &back [[buffer(5)]],
                              texture2d<float> picture [[texture(0)]], texture2d<float> marks [[texture(1)]]) {
    const device GelBox *boxes = all + in.near.x;
    uint count = in.near.y;
    float2 pixel = in.position.xy + in.shift;
    if (count == 0) return float4(0);
    if (melts(boxes[0])) return meltedGlass(pixel, boxes, count, meltedSurface(pixel, boxes, count), paints, look, back, picture, marks);
    // Each box lies over those before it, and so does the light it throws.
    float4 seen = float4(0);
    for (uint i = 0; i < count; i++) {
        if (boxes[i].more.y > 0 || !within(pixel, boxes[i].outer) || within(pixel, boxes[i].hole)) continue;
        GelBox box = boxes[i];
        GlassBody at = surface(pixel, box);
        float4 bent = float4(0);
        if (back.share > 0 && box.plain <= 0 && at.depth > -1) {
            float3 from = bentTo(at, stateOf(box), pixel, back.bend, look);
            float3 page = encoded(pictureAt(from, box.rod > 0, back, look, picture, marks));
            // The markers and the outlines under it, as clear glass.
            for (uint j = 0; j < i; j++) {
                if (!within(from.xy, boxes[j].outer) || within(from.xy, boxes[j].hole)) continue;
                GelBox under = boxes[j];
                float4 lies = laid(from.xy, under, surface(from.xy, under), float4(0), paints, look);
                page = lies.rgb + page * (1 - lies.a);
            }
            bent = float4(decoded(page), back.share);
        }
        float4 over = laid(pixel, box, at, bent, paints, look);
        seen = over + seen * (1 - over.a);
    }
    return seen;
}

/// The marker on a card on clear glass, and over it the light that goes round it, as `LivePinLight` lays it over a marker that
/// stays where it is. Both read the surface once. `shows` is how much of the light's two drawings shows at each place round the rim.
fragment float4 gelPieceTide(PieceVaryings in [[stage_in]],
                             const device GlassPaint *paints [[buffer(2)]], const device GelBox *all [[buffer(3)]],
                             constant GlassLook &look [[buffer(4)]], constant GlassBackdrop &back [[buffer(5)]],
                             constant GlassTide &tide [[buffer(6)]], constant float2 *shows [[buffer(7)]],
                             texture2d<float> picture [[texture(0)]], texture2d<float> marks [[texture(1)]]) {
    const device GelBox *boxes = all + in.near.x;
    uint count = in.near.y;
    float2 pixel = in.position.xy + in.shift;
    if (count == 0) return float4(0);
    bool isMelted = melts(boxes[0]);
    GlassBody at = isMelted ? meltedSurface(pixel, boxes, count) : surface(pixel, boxes[0]);
    float4 seen = isMelted ? meltedGlass(pixel, boxes, count, at, paints, look, back, picture, marks)
        : laid(pixel, boxes[0], at, float4(0), paints, look);
    float2 from = pixel - tide.middle;
    float shines = tide.shines * at.first;
    if (shines <= 0) return seen;
    float place = fract(atan2(from.x, -from.y) / (2 * M_PI_F) + 1) * tide.places;
    uint before = min(uint(place), uint(tide.places) - 1);
    float2 share = mix(shows[before], shows[before + 1], place - before);
    GlassState is = stateOf(boxes[0]);
    float glow = is.glow;
    is.full = 0;
    is.out = 0;
    is.works = 1;
    float4 light = float4(0);
    for (int i = 0; i < 2; i++) {
        if (share[i] <= 0) continue;
        is.glow = glow * tide.glows[i];
        float4 one = glass(at, is, unshaded, pixel, float4(0), paints[paintOf(boxes[0].tint)], tide.look) * share[i];
        light = one + light * (1 - one.a);
    }
    light *= shines;
    return light + seen * (1 - light.a);
}
