#pragma once

#include <metal_stdlib>
using namespace metal;

// The look of the gel of live ink and of pins, from a body's swell. `InkGel.metal` reads the swell of a line from its field
// pass; `InkGelPieces.metal` works out that of a pin where it lights a pixel.

struct GelUniforms {
    float2 size;       // the layer, px
    float scale;       // px a point
    float time;        // the material's clock, s
    float4 light;      // rgb a line's hue
    float4 deep;       // rgb the colour it turns toward over light content, and a: how far
    float4 offset;     // xy: px taken off every vertex's place, so a line laid out once is drawn as its layer moves;
                       // zw: where a line's currents start, px of the layer
    float4 head[4];    // the head's corners, px, two to a float4, already moved in by its rounding
    float4 headShape;  // the corner count, the rounding, how far it is shrunk, px
    float4 headMore;   // x: the line's half width where it meets the head, px; y: what the line lies on (`Surface.ground`)
    float4 pointer;    // the pointer's place in px of the layer, its light's height over the screen in px, and how much of the light it gives
};

/// What the gel is made of. `GelLook` in GelLook.swift has the same values in the same order and says what each does.
struct GelLook {
    float height, flat, shoulder;
    float deepen, pale, milk, gather, blackLight, shade, currents;
    float gloss, window, grazing, coat, film;
    float lamp, follow, angle, tilt, thinQuiet, strip, wander, calm;
    float rim, rimWidth, rimWhite, rimTurn, deepEdge, deepWidth, whiteEdge;
    float contact, shadow, shadowSize, shadowDrop, shadowTint, caustic;
    float thinFlat, thinLight;
    float fades;
    float reach;       // how far past a body's edge its shadow and the light it throws go, pt
};

/// A body of gel at a pixel.
struct Surface {
    float swell;       // 1 in its middle, 0 at its edge and below 0 outside
    float2 grows;      // how the swell grows there, per px
    float radius;      // from its middle to its edge, px
    float depth;       // how far in from its edge the pixel is, px, below 0 outside
    float2 middle;     // px, which its currents run round
    float3 hue;
    float3 deepHue;    // the colour it turns toward over light content, and how far
    float turns;
    float ground;      // what it lies on: 0 dark content, 0.5 white content, 1 content between
    float runs;        // 0 to 1: how far its light runs on along the sides that face away from the light
    float2 leans;      // how far it leans, as the light sees it
};

static float3 encoded(float3 c) { return pow(clamp(c, 0.0, 1.0), float3(1 / 2.2)); }
static float3 decoded(float3 c) { return pow(max(c, 0.0), float3(2.2)); }

/// Slow streams, -1 to 1.
static float flow(float2 x, float t) {
    x += 0.7 * sin(x.yx * 1.3 + float2(t, 1.7 - 0.7 * t));
    return 0.5 * (sin(x.x * 1.7 + 0.6 * t) + sin(x.y * 1.9 - 0.4 * t + 0.8 * x.x));
}

constant float currentSize = 11;   // how broad a stream is, pt
constant float currentSpeed = 0.5;
constant float filmThickness = 1.1;
constant float2 windowHalf = float2(0.17, 0.36);  // the reflected window's half size and its corners, in slope
constant float windowCorner = 0.12;
constant float causticSize = 4;    // how far the light it throws goes, pt

/// How far the surface of `at` tips at a pixel, downhill. Light is placed by the slope that mirrors it to the eye, so a
/// highlight is a distance in slope.
static float2 tipping(Surface at, float flatly, constant GelLook &look) {
    float out = 1 - clamp(at.swell, 0.0, 1.0), rises = 1 - pow(out, look.flat) + 0.015;
    float2 tips = -at.grows * at.radius * look.height * look.shoulder * pow(rises, look.shoulder - 1) * look.flat
        * pow(max(out, 1e-4), look.flat - 1);
    tips *= mix(1.0, 0.35, flatly);
    return tips / sqrt(1 + dot(tips, tips) / 20);
}

/// The gel's colour at `pixel`, premultiplied: the body, over the shadow and the light it lays on what is under it.
static float4 lit(Surface at, float2 pixel, constant GelUniforms &uni, constant GelLook &look) {
    float px = uni.scale;
    // An outline or a line lies flat, not round like a tube.
    float slim = 1 - smoothstep(3.0, 12.0, at.radius / px), flatly = look.thinFlat * slim, domed = 1 - flatly;
    float2 tips = tipping(at, flatly, look);
    float turn = length(fwidth(tips));
    if (at.depth < -look.reach * px) return float4(0);

    float2 outward = length(at.grows) > 1e-6 ? -normalize(at.grows) : float2(0);
    // One edge that follows what is under it: a pale rim over dark content, a dark band over light, and less of that over
    // white, where the body stands out by itself.
    float overLight = min(at.ground * 2, 1.0), between = max(at.ground * 2 - 1, 0.0);
    float edgeWanted = mix(look.whiteEdge * overLight, 1.0, between);
    float3 colour = decoded(mix(at.hue, at.deepHue, overLight * at.turns));
    float out = 1 - clamp(at.swell, 0.0, 1.0);
    float thick = mix(pow(min(1 - pow(out, look.flat) + 0.015, 1.0), look.shoulder), 0.55, flatly);
    float up = rsqrt(1 + dot(tips, tips));

    // The light comes from its angle, drifting, and from a lamp over the pointer.
    float angle = look.angle + look.wander * 0.6 * sin(uni.time * 0.45);
    float2 from = float2(cos(angle), sin(angle)), pane = from * look.tilt;
    float3 lamp = normalize(float3(uni.pointer.xy - pixel, max(uni.pointer.z, 1.0)));
    float2 shines = mix(pane * 0.8, lamp.xy / (1 + lamp.z), look.follow * uni.pointer.w) + at.leans * 0.5;
    shines += from * 0.42 * look.calm * exp(-dot(shines, shines) * 14);
    float2 lightward = shines / max(length(shines), 1e-3);
    float aside = smoothstep(0.0, 0.3, length(shines));
    float offFace = mix(1.0, smoothstep(0.12, 0.62, out), look.calm);  // keeps a glint off the number

    // Inside: the colour deepens where the gel is thick, and light goes in on one side and glows on the other.
    float most = max(colour.r, max(colour.g, colour.b)) + 0.035;
    float3 pure = (colour + 0.05 * most + 0.002) / (1.05 * most + 0.002), bright = most * pow(pure, float3(0.42));
    float black = 1 - smoothstep(0.0, 0.2, most);
    float stream = look.currents > 0
        ? look.currents * flow(((pixel - at.middle) / px - tips * 1.6) / currentSize * 2.4, uni.time * currentSpeed * 2) : 0;
    float3 body = colour * pow(pure, float3(0.55 * look.deepen * (thick - 0.35) - look.pale * (1 - thick) * 0.9 + stream * 0.5))
        * exp2(stream * 0.45 - look.deepen * (thick - 0.35) * 0.9);
    body = mix(body, mix(bright, float3(0.9), 0.35) * (0.6 + 0.4 * thick), look.milk * 0.7);
    float3 faces = normalize(float3(2 * shines, max(1 - dot(shines, shines), 0.15)));
    float facing = dot(float3(tips, 1) * up, faces);
    body *= mix(1.0, 0.42 + 0.75 * clamp(facing * 0.6 + 0.4, 0.0, 1.0), look.shade * domed);
    float toward = dot(tips * up, -lightward) * 1.6 + 0.45, away = 0.5 * (toward + sqrt(toward * toward + 0.12));
    away = pow(away / pow(1 + away * away * away * away, 0.25), 1.6);
    float gathers = look.gather * domed * aside * away * (1 - 0.75 * thick * look.calm);
    body += bright * 0.8 * 1.3 * gathers;
    // A black gel has no colour to glow in, so it is lent a little light.
    body += look.blackLight * 0.16 * black * gathers;
    // An outline or a line is too thin for that: it takes one even turn of light from side to side.
    body *= exp2(look.thinLight * flatly * (0.3 + 0.75 * aside * clamp(dot(at.grows * at.radius * 0.5, lightward), -1.0, 1.0)));

    // Its edge.
    float in = max(at.depth, 0.0) / px;
    float slimBand = min(look.deepWidth, 0.42 * at.radius / px);
    float band = mix(exp(-pow(in / look.deepWidth, 3.0)), mix(0.2, exp(-pow(in / slimBand, 3.0)), between), flatly);
    float dark = band * look.deepEdge * edgeWanted;
    body = mix(body, colour * pure * 0.09, dark);
    float lights = dot(outward, lightward);
    float turned = 0.3 + 0.85 * pow(clamp(0.5 + 0.5 * lights, 0.0, 1.0), 2.0) + 0.3 * pow(clamp(-lights, 0.0, 1.0), 3.0);
    turned = mix(1.0, turned, look.rimTurn * aside * (1 - at.runs));
    float thin = 1 - look.thinQuiet * slim;
    float pale = look.rim * exp(-pow(in / look.rimWidth, 2.0)) * turned * mix(1.0, thin, 0.7) * domed * (1 - overLight);
    body = mix(body, mix(mix(bright, float3(1), 0.12), float3(1), look.rimWhite), clamp(pale, 0.0, 1.0));

    // On top.
    float rough = mix(0.5, 0.05, look.gloss), wide = sqrt(rough * rough + turn * turn * 0.35);
    float2 off = tips - shines;
    float glint = look.lamp * exp(-dot(off, off) / (2 * wide * wide)) * mix(0.3, 1.0, look.gloss) * rough / wide * offFace;
    float2 across = float2(-from.y, from.x), place = float2(dot(tips - pane, from), dot(tips - pane, across));
    float2 past = abs(place) - windowHalf + windowCorner;
    float toPane = length(max(past, 0.0)) + min(max(past.x, past.y), 0.0) - windowCorner;
    float blur = 0.03 + 0.3 * (1 - look.gloss) + turn * 0.6;
    float window = look.window * (1 - smoothstep(-blur, blur, toPane)) * (0.55 + 0.45 * smoothstep(-windowHalf.x, windowHalf.x, place.x))
        * windowHalf.x / (windowHalf.x + blur * 0.5) * offFace;
    float graze = pow(1 - up, 2.5), sky = 0.35 + 0.65 * clamp(0.5 + 0.6 * dot(tips * up, from), 0.0, 1.0);
    float2 low = tips + from * 0.95;
    float strip = look.strip * exp(-pow(dot(low, from) / (0.12 + blur), 2.0) - pow(dot(low, across) / 0.7, 2.0)) * 0.9;
    float3 shine = float3(glint + window + look.grazing * graze * sky * 1.3 + strip) * thin;
    if (look.film > 0) {
        float3 bands = 0.5 + 0.5 * cos(2 * M_PI_F * (filmThickness * (0.35 + up) * float3(1, 1.19, 1.43) + float3(0, 0.05, 0.1) + thick * 0.35));
        shine = shine * mix(float3(1), bands * 1.7, look.film) + look.film * bands * (graze * 0.8 + 0.1 * out);
    }
    if (look.coat > 0) {
        float sharp = sqrt(0.0016 + turn * turn * 0.3);
        float2 mirrored = tips - shines * 1.12;
        shine += thin * look.coat * (1.1 * exp(-dot(mirrored, mirrored) / (2 * sharp * sharp)) * 0.04 / sharp * offFace
                                     + 0.45 * pow(1 - up, 3.0) * sky + 0.12 * (1 - smoothstep(-0.02 - turn, 0.02 + turn, toPane)) * offFace);
    }
    shine *= 1 - overLight * min(dark * 1.15, 1.0) * domed;
    float cover = clamp(at.depth + 0.5, 0.0, 1.0) * (look.fades > 0 ? smoothstep(0.1, look.fades, out) : 1.0);
    float4 gel = float4(encoded(body + shine * mix(bright * 1.15, float3(1), 0.6)), 1) * cover;

    // What it lays on what is under it.
    float beyond = max(-at.depth, 0.0) / px;
    float2 falls = -lightward * aside;
    float below = dot(outward, falls);
    float shadow = look.shadow * mix(1.0, domed, 0.6) * exp(-pow(max(beyond - below * look.shadowDrop, 0.0) / look.shadowSize, 1.3) * 1.4)
        * mix(0.55, 1.0, clamp(0.5 + 0.5 * below, 0.0, 1.0));
    float contact = look.contact * domed * exp(-beyond * beyond * beyond / 0.3);
    float3 dim = colour * pure * look.shadowTint;
    float4 under = float4(encoded(dim * 0.1) * contact + encoded(dim * 0.35) * shadow * (1 - contact), 1 - (1 - shadow) * (1 - contact));
    if (look.caustic > 0) {
        float thrown = look.caustic * aside * pow(clamp(below, 0.0, 1.0), 2.2) * exp(-pow(beyond / causticSize, 1.2));
        under = float4(encoded(bright) * thrown * 0.85, thrown * 0.7) + under * (1 - thrown * 0.7);
    }
    return gel + under * (1 - gel.a);
}
