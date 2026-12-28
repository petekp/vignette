#pragma once

#include "InkGelLight.h"

// The look of a comment's marker and of its area's outline: clear glass with a line of light round its edge.
// `InkGelPieces.metal` works out the surface it lies on. The arithmetic is in light, not in sRGB (`decoded`, `encoded`).

/// How the glass is lit. `GlassLook` in GlassLook.swift has the same values in the same order.
struct GlassLook {
    float light;      // how much light it gives off
    float point;      // px a point of the marker's own size, which is less than a screen's on a stage drawn small
    float reach;      // how far past an edge the light of one that lies on the page goes, pt
    float onlyLight;  // above 0 to draw the light alone, to lie over a marker whose own light is out
    float softness;   // how soft its shadow is, 1 as it ships
    float strength;   // how dark its shadow is, 1 as it ships
};

/// Where what the glass bends is. `GlassBackdrop` in GlassLook.swift has the same values in the same order.
struct GlassBackdrop {
    float4 picture;      // what takes a layer's px to a place on the picture, 0 to 1 across: times xy, plus zw
    float4 marks;        // the same for the marks over it
    float share;         // how far the glass has gone from clear to bending, 0 to 1
    float bend;          // how much it bends, 1 as it ships
    float pictureFiner;  // how many times a layer's px is halved to be one of the picture's
    float marksFiner;    // and one of the marks'
};

/// What a marker says by its light (`PinGel.Light`).
struct GlassState {
    float glow;   // how much light, 1 at rest
    float full;   // how full of light the glass is
    float out;    // how far its light has gone out and its rim is dark
    float grey;   // how far it is resolved
    float works;  // how far its rim waits for the light that goes round it
    float height; // how high it is over what it lies on, pt
    bool isRod;
    bool isPlain;  // one flat colour that gives off no light, as a selected marker's ring
};

/// Toward white by way of a clearer blue. Blue mixed evenly with white turns violet.
static float3 whiter(float3 c, float w) { return mix(c, float3(1), float3(w * w, pow(w, 0.84), w)); }

/// Light too bright to show turns white and keeps its colour on the way.
static float3 shown(float3 c) {
    float top = max(c.r, max(c.g, max(c.b, 1e-4))), over = max(top - 0.65, 0.0), cube = top * top * top;
    return whiter(c / pow(1 + cube * cube, 1.0 / 6), over * over / (over * over + 1.1));
}

static float most(float3 c) { return max(c.r, max(c.g, c.b)); }

/// The way toward the light over the pointer from `place`, at most 0.46 long, or toward the upper left with no pointer.
static float2 lightFrom(float2 place, constant GelUniforms &uni, float point) {
    float3 lamp = normalize(float3(uni.pointer.xy - place, max(uni.pointer.z, 1.0)));
    float2 slope = lamp.xy / (1 + lamp.z);
    return mix(float2(-0.24, -0.39), slope * 0.46 / sqrt(dot(slope, slope) + 0.008), clamp(uni.pointer.w, 0.0, 1.0));
}

/// How far a shadow lies from what casts it, away from the light, for each point of height.
constant float shadowSlope = 1.9;

/// How wide the edge of its shadow is, pt. A higher marker's is softer.
static float shadowWidth(GlassState is, constant GlassLook &look) { return look.softness * (0.45 + 0.5 * is.height); }

/// From `pixel` to the place whose shadow falls there, px.
static float2 shadowWay(Surface at, GlassState is, float2 pixel, constant GelUniforms &uni, constant GlassLook &look) {
    return lightFrom(is.isRod ? pixel : at.middle, uni, look.point) * shadowSlope * is.height * look.point;
}

/// How far inside its edge a place is, pt.
static float depthIn(Surface at, GlassState is, constant GlassLook &look) {
    return (is.isRod ? at.radius * (1 - sqrt(max(1 - at.swell, 0.0))) : at.depth) / look.point;
}

/// The way out of the glass from `pixel`.
static float2 wayOut(Surface at, GlassState is, float2 pixel) {
    float2 fromMiddle = (pixel - at.middle) / at.radius;
    return is.isRod ? -at.grows / max(length(at.grows), 1e-6) : fromMiddle / max(length(fromMiddle), 1e-3);
}

/// How thick the glass is `in` pt from its edge, 0 to 1.
static float thickness(float in, GlassState is) { return is.isRod ? 1.0 : smoothstep(0.0, 5.5, in); }

/// The place on what is behind the glass that shows at `pixel`, px, and how wide it is blurred there, pt. The glass bends it
/// in a band along its edge, where a drop is steep.
static float3 bentTo(Surface at, GlassState is, float2 pixel, float bend, constant GlassLook &look) {
    float in = max(depthIn(at, is, look), 0.0), fall = clamp(1 - in / (is.isRod ? 2.0 : 7.0), 0.0, 1.0);
    float2 from = is.isRod ? pixel : at.middle + (pixel - at.middle) * (1 - 0.10 * min(bend, 1.5));
    from -= wayOut(at, is, pixel) * bend * (is.isRod ? 4.5 : 13.0) * fall * fall * look.point;
    return float3(from, is.isRod ? 0.5 : mix(0.45, 1.7, thickness(in, is)));
}

/// The picture and its marks at a place `bentTo` gives, in light.
static float3 pictureAt(float3 bent, constant GlassBackdrop &back, constant GlassLook &look, texture2d<float> picture, texture2d<float> marks) {
    constexpr sampler inside(filter::linear, mip_filter::linear, address::clamp_to_edge);
    constexpr sampler alone(filter::linear, mip_filter::linear, address::clamp_to_zero);
    float wide = bent.z * look.point, lod = log2(wide * 0.8);
    float3 sum = float3(0);
    for (int i = 0; i < 9; i++) {
        float turn = float(i - 1) * 2.39996, far = i == 0 ? 0.0 : sqrt((float(i) - 0.3) / 8) * 1.25;
        float2 p = bent.xy + wide * far * float2(cos(turn), sin(turn));
        float3 seen = picture.sample(inside, p * back.picture.xy + back.picture.zw, level(max(lod + back.pictureFiner, 0.0))).rgb;
        float4 mark = marks.sample(alone, p * back.marks.xy + back.marks.zw, level(max(lod + back.marksFiner, 0.0)));
        sum += decoded(seen * (1 - mark.a) + mark.rgb) * (i == 0 ? 2.0 : 1.0);
    }
    return sum / 10;
}

/// The glass at `pixel`, premultiplied: the marker, over the light and the shadow it lays on what is under it.
/// `held` is how far inside the marker the place `shadowWay` off is, px. `back` is what shows bent through it, in light, and how
/// far the glass has gone from clear, with the page straight behind it, to that.
static float4 glass(Surface at, GlassState is, float held, float2 pixel, float4 back, constant GelUniforms &uni, constant GlassLook &look) {
    float depth = depthIn(at, is, look);
    float beyond = max(-depth, 0.0), in = max(depth, 0.0), px = 1 / look.point, spread = 1 + 0.05 * is.height;
    float soft = clamp(0.5 + held / look.point / (3.2 * shadowWidth(is, look)), 0.0, 1.0);
    if (beyond > look.reach * spread && soft <= 0) return float4(0);
    float cover = clamp(depth / px + 0.5, 0.0, 1.0);
    float lightPage = min(at.ground * 2, 1.0), between = max(at.ground * 2 - 1, 0.0), darkPage = 1 - lightPage;
    if (is.isPlain) return float4(mix(at.hue, at.deepHue, lightPage * at.turns), 1) * cover;

    float3 base = decoded(mix(at.hue, at.deepHue, lightPage * at.turns)), clear = decoded(at.hue);
    float top = most(base) + 0.035;
    float3 pure = (base + 0.05 * top + 0.002) / (1.05 * top + 0.002);
    float black = 1 - smoothstep(0.0, 0.2, top);
    // A black marker gives off white light, since nothing gives off black.
    float3 emit = mix(clear, float3(0.60, 0.66, 0.74), black), pale = whiter(emit, mix(0.62, 0.30, lightPage));

    float2 fromMiddle = (pixel - at.middle) / at.radius;
    float2 way = wayOut(at, is, pixel);
    float2 slope = lightFrom(is.isRod ? pixel : at.middle, uni, look.point), toward = slope / max(length(slope), 0.2);

    // On what is under it: a soft shadow, a fine dark line where the two touch, which goes as it rises, and the light it throws.
    float shade = 0.6 * look.strength * (0.5 + 0.35 * darkPage) / (1 + 0.075 * is.height * look.softness)
        * soft * soft * soft * (soft * (6 * soft - 15) + 10);
    float farSide = is.isRod ? 0.5 : clamp(0.5 - 0.5 * dot(fromMiddle, slope * shadowSlope) / 0.874, 0.0, 1.0);
    float touch = 0.372 * look.strength * (0.4 + 0.6 * farSide) * exp(-beyond / (0.55 + 0.45 * is.height)) / pow(1 + 0.55 * is.height, 2.0);
    float3 dim = base * pure * 0.12 * lightPage;
    float4 under = float4(encoded(dim) * shade, shade);
    under = float4(encoded(dim * 0.4) * touch, touch) + under * (1 - touch);
    float spill = 0.30 * exp(-beyond / (2.4 * spread)) + (is.isRod ? 0.09 : 0.13) * exp(-beyond / (6 * spread));
    // Where the light goes round, the rim is dark but for it, and it is brighter than a rim at rest.
    spill *= mix(1.0, look.onlyLight > 0 ? mix(2.1, 3.2, lightPage) : 0.01, is.works) * (1 + 1.2 * is.full);
    float glow = is.glow * look.light;
    spill = (1 - exp(-spill * glow * 1.25 / spread)) * (1 - smoothstep(0.45, 1.0, beyond / (look.reach * spread)));
    float4 thrown = float4(encoded(whiter(emit, 0.12)), mix(0.55, 1.0, lightPage)) * spill;
    float4 around = look.onlyLight > 0 ? thrown : thrown + under * (1 - thrown.a);
    if (cover <= 0) return around;

    // The light inside it: a thin line along its edge, and a glow that fades toward the number.
    float thick = thickness(in, is);
    float line = exp(-pow((in - (is.isRod ? 0.55 : 0.75)) / max(is.isRod ? 0.38 : 0.48, px * 0.7), 2.0));
    float side = abs(dot(way, toward));
    line *= mix(0.68 + 0.32 * side * side, 1.0, is.works);
    float3 give;
    if (is.isRod) {
        // One even band. Light that changed across it would look like a bevel.
        give = emit * 0.66 + pale * 0.14;
    } else {
        give = (emit * (0.80 * exp(-in / 1.1) + 0.40 * exp(-in / 3.6)) + pale * line)
                * mix(1.0, look.onlyLight > 0 ? mix(2.8, 1.6, lightPage) : 0.01, is.works)
            + emit * mix(0.80, 0.86, thick) * is.full;
        if (look.onlyLight > 0) give += emit * 0.50 * exp(-in / 4);
    }
    // Glass that bends the page is opaque, and its light can be brighter, but for the light that fills it.
    float3 overPage = (give - emit * 0.50 * thick * is.full * (is.isRod ? 0.0 : 1.0)) * glow;
    give *= glow * (1 - 0.65 * thick);
    float much = min(most(give), 1.0);
    float3 on = encoded(shown(give));
    if (look.onlyLight > 0) return float4(on, 1) * much * cover + around * (1 - cover);

    // The glass takes away most under the number, and least at its thin edge.
    float3 through = mix(pure * (0.62 - 0.30 * black), float3(0.12, 0.12, 0.128), is.grey);
    // A pale colour's glass goes deeper, so the white number and logos stand out.
    through *= min(1.0, 0.125 / dot(through, float3(0.2126, 0.7152, 0.0722)));
    float dense = mix(0.45, 0.96, thick) * (1 - 0.08 * between * (1 - is.grey));
    dense = mix(dense, 1.25, is.out);
    float3 see = encoded(pow(through, float3(dense)));
    float clearness = min(see.r, min(see.g, see.b));
    float3 fill = (see - clearness) * mix(0.45, 0.86, lightPage) + 0.02 * darkPage;
    fill = fill * (1 - much) + on * mix(0.85, 1.0, much);
    clearness *= (1 - much * 0.85) * mix(1.0, 0.35 + 0.3 * (1 - exp(-in / 1.5)), is.out);
    float3 plain = base * mix(0.10, 0.20, darkPage) * is.out * (1 - 0.80 * exp(-in / 1.3));
    fill = mix(fill, encoded(plain + base * 0.12 * lightPage), is.out * 0.7);
    // A light page would swallow a pale light, so there the rest of the rim goes dark and shows where the light is.
    float unlit = 1 - 0.72 * is.works * lightPage * exp(-in / 2);
    float4 body = float4(min(fill * unlit, 1.0), 1 - clearness * unlit);
    if (back.a > 0) {
        float3 page = back.rgb * pow(through, float3(dense)) + 0.012 * darkPage;
        // On a light page there is no room to add light, so the light takes the page's place.
        page = page * (1 - 0.85 * lightPage * min(most(overPage), 1.0)) + overPage;
        page = (page * mix(1.0, 0.30 + 0.35 * (1 - exp(-in / 1.5)), is.out) + plain) * unlit;
        body = mix(body, float4(encoded(shown(page)), 1), back.a);
    }
    return body * cover + around * (1 - cover);
}
