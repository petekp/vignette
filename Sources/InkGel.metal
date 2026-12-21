#include <metal_stdlib>
using namespace metal;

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

struct GelUniforms {
    float2 size;       // the layer, px
    float scale;       // px a point
    float time;        // the material's clock, s
    float4 light;      // rgb the ice's hue, and a: how white its middle is
    float4 deep;       // rgb the deep blue at the middle of the line
    float4 glow;       // glow, bloom, glow radius in px, shadow
    float4 more;       // unused, light wander in radians, shimmer, highlight
    float4 behind;     // x: the stroke's colour, 0 the ice and 1 the deep blue; w: the sheath's depth
    float4 offset;     // xy: px taken off every vertex's place, so a line laid out once is drawn as its layer moves;
                       // zw: the layer's corner on the screen in px, which a rounded box's shimmer is measured from
    float4 material;   // the highlight's sharpness, the glow's falloff, the deep blue's edge, the ice's edge opacity
    float4 lightPlace; // the shimmer's wavelength in pt and its speed, the light's angle in radians and its height
    float4 head[4];    // the head's corners, px, two to a float4, already moved in by its rounding
    float4 headShape;  // the corner count, the rounding, how far it is shrunk, px along the line at it
    float4 headMore;   // x: the line's half width where it meets the head, px; y: a rounded box's bevel, px; z: how much a
                       // box's face is shaded by how it faces the light; w: a box's edge opacity
    float4 pointer;    // the pointer's place in px of the layer, its light's height over the screen in px, and how much of the light it gives
    float4 border;     // x: the white border outside a pin's edge, px, 0 for none; y: its opacity
    // The hold's light (`HoldFillBand`), two fills: the newest, and one older still fading out under it.
    // Each is its front in pt along the line, how much of its light shows, its swell as the note opens,
    // and how far through the wait it is, 0 to 1.
    float4 holdFill[2];
    float4 holdLook;   // its brightness, its glow, its front's softness in pt, 1 when it brightens evenly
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

// A rounded box's tint in its vertices' rb, a whole number: its square corner plus 1 (0 for none) in
// bits 0-2, its colour's place in the light pass's palette in bits 3-5, how deep its edge is, 0 to 63,
// in bits 6-11, and bit 12 set when it has no border. The field keeps it for the light pass as 1, plus
// 1 for a box rather than a rod, plus the palette place times 2, plus the depth times 16, plus 1024
// for no border: whole numbers up to 2048, which a half float holds exactly.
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

/// The signed distance from `p` to a box of half size `extent` round the origin, each corner rounded
/// by its own radius: top left, top right, bottom right, bottom left, with y down.
static float roundedBox(float2 p, float2 extent, float4 radii) {
    float r = p.x > 0 ? (p.y > 0 ? radii.z : radii.y) : (p.y > 0 ? radii.w : radii.x);
    float2 q = abs(p) - extent + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

/// A half float keeps a length along a line only to 2 pt past 2,048 pt, so the field keeps it in two
/// parts: the whole length, below 0 so it never reads as a box's tint, and its remainder of `alongPart`
/// pt, kept to 1/8 pt.
constant float alongPart = 256;

/// The length along the line, in pt, at a live ink pixel of the field.
static float alongLine(float4 here) {
    float whole = -1 - here.w;
    return round((whole - here.z) / alongPart) * alongPart + here.z;
}

fragment FieldOut gelField(FieldVaryings in [[stage_in]], constant GelUniforms &uni [[buffer(1)]]) {
    float sd, r, s, fieldTint = 0;
    if (in.kind < 0.5) {
        // A capsule whose half width runs from `ra` to `rb`.
        float2 ba = in.b - in.a;
        float t = clamp(dot(in.pixel - in.a, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
        r = mix(in.ra, in.rb, t);
        sd = length(in.pixel - in.a - ba * t) - r;
        s = in.s + t * length(ba);
    } else if (in.kind < 1.5) {
        // The head, its corners rounded, shrunk toward its middle while it comes in.
        sd = polygon(in.pixel, uni, uni.offset.xy) - uni.headShape.y + uni.headShape.z;
        r = uni.headMore.x;
        s = uni.headShape.w;
    } else {
        // A rounded box round a: its half size b, its corners ra round but the one rb names, which is
        // square, none when rb is negative. With s above 0, a rod s px either side of its edge; otherwise
        // the box itself, bevelled, and domed where -s, its dome's radius, is above 0.
        BoxTint tint = boxTint(in.rb);
        float4 radii = float4(in.ra);
        if (tint.sharp >= 0) radii[tint.sharp] = 0;
        float box = roundedBox(in.pixel - in.a, in.b, radii);
        bool rod = in.s > 0;
        sd = rod ? abs(box) - in.s : box;
        r = rod ? in.s : -in.s;
        fieldTint = 1 + (rod ? 0 : 1) + tint.colour * 2 + tint.depth * 16 + (tint.borderless ? 1024 : 0);
        s = in.pixel.x + in.pixel.y + uni.offset.z + uni.offset.w;
    }
    float period = 2 * M_PI_F * max(uni.lightPlace.x, 1.0) * uni.scale;
    bool line = in.kind < 1.5;
    FieldOut out;
    out.field = float4(sd, r, line ? fmod(s / uni.scale, alongPart) : fmod(s, period), line ? -1 - s / uni.scale : fieldTint);
    out.depth = clamp((sd + 1024) / 4096, 0.0, 1.0);
    return out;
}

/// How much of the deep sheath covers a place `across` a line, 0 at its middle and 1 at its edge, at the
/// colour `behind` (0 the ice, 1 the deep blue): it grows in from the edge as the colour deepens, and
/// reaches the middle sooner the greater `depth`. `InkGel.lookShare` reads these numbers.
static float sheathOver(float behind, float depth, float across) {
    return smoothstep(1.12 - depth * behind, 1.28 - depth * behind, across);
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

/// How far behind the hold's front its light spreads to the gel's edge, in front softnesses.
constant float holdSpreadLength = 1.8;
/// How far ahead of the front its glow reaches, in front softnesses.
constant float holdGlowAhead = 2.07;

/// What one of the hold's fills gives a place `along` the line, in pt, `lag` pt behind the front where
/// the front curves round off the line's middle: x how lit the gel is, y how far its light has spread
/// from the gel's middle to its edge, z how lit its glow is. Ahead of the front the glow falls off along
/// the line as it does across it, so its tip is round.
static float3 holdFillAt(float4 fill, float4 look, float along, float lag) {
    if (fill.y <= 0) return float3(0);
    if (look.w > 0.5) return float3(fill.w * fill.y, fill.w, fill.w * fill.y);
    float soft = max(look.z, 0.5);
    float d = along - fill.x;
    float lit = smoothstep(-soft, soft, d - lag);
    float spread = max(max(clamp(d / (soft * holdSpreadLength), 0.0, 1.0), smoothstep(0.7, 1.0, fill.w)), fill.z);
    float ahead = max(soft - d, 0.0) / (soft * holdGlowAhead);
    return float3(lit * fill.y, spread, exp(-3 * ahead * ahead) * fill.y);
}

// The light pass draws the field pass's triangles again, so it shades only the pixels near the mark.
// Where they overlap, each draws the same colour from the same field.
fragment float4 gelLight(FieldVaryings in [[stage_in]], texture2d<float, access::read> field [[texture(0)]],
                         constant GelUniforms &uni [[buffer(1)]], constant float4 *palette [[buffer(2)]]) {
    uint2 at = uint2(in.position.xy);
    float4 here = field.read(at);
    float sd = here.x;
    float reach = max(uni.glow.z, 1.0);
    if (sd > max(reach * 3, uni.border.x + 1)) return float4(0);
    // The slope of the distance, read `span` px either side: a few pixels wide, so a turn as tight as
    // a rectangle's corner bends the light smoothly, and the glow's direction blends across the line
    // where two parts are equally near instead of flipping there.
    float2 side = slope(field, at, sd, 2);
    side = length(side) > 1e-4 ? normalize(side) : float2(0);
    float2 glowSide = slope(field, at, sd, 8);
    // A rounded box takes its colour and its edge's depth from the palette, and a box (not a rod) is
    // bevelled by the uniforms and domed by its field's radius, where that is above 0.
    int tint = int(here.w + 0.5) - 1;
    bool tinted = tint >= 0, domed = tinted && (tint & 1) == 1;
    float r = max(domed ? uni.headMore.y : here.y, 0.5);
    float3 hue = tinted ? palette[((tint >> 1) & 7) * 2].rgb : uni.light.rgb;
    float3 deepHue = tinted ? palette[((tint >> 1) & 7) * 2 + 1].rgb : uni.deep.rgb;
    float lightBehind = tinted ? float((tint >> 4) & 63) / 63.0 : uni.behind.x;
    bool bordered = tinted && (tint & 1024) == 0;

    // The light: from the light angle, drifting, and from a lamp over the pointer, so each pixel is
    // lit from where the pointer is.
    float phi = uni.lightPlace.z + uni.more.y * sin(uni.time * 0.45);
    float3 fixedLight = normalize(float3(cos(phi), sin(phi), uni.lightPlace.w));
    float3 lamp = normalize(float3(uni.pointer.xy - in.position.xy, max(uni.pointer.z, 1.0)));
    float3 L = normalize(mix(fixedLight, lamp, uni.pointer.w));
    // A rod's place across, 0 at its middle and 1 at its edge, from how deep in the shape it is; past
    // its half width, as inside the head, the shape is flat on top.
    float across = clamp(1 + sd / r, 0.0, 1.0);
    float h = sqrt(max(1 - across * across, 0.0));
    // A pin's top tilts over its dome, or with no dome only over its bevel and is flat inside it.
    float dome = domed ? here.y : 0;
    float tilt = dome > 0 ? clamp(1 + sd / dome, 0.0, 1.0) : across;
    float3 n = normalize(float3(side * tilt, sqrt(max(1 - tilt * tilt, 0.0))));
    float facing = abs(dot(glowSide, normalize(L.xy)));
    float along = tinted ? 0 : alongLine(here);
    float wave = tinted ? here.z / (max(uni.lightPlace.x, 1.0) * uni.scale) : along / max(uni.lightPlace.x, 1.0);
    float shimmer = 1 + 0.25 * uni.more.z * sin(wave - uni.time * uni.lightPlace.y);

    // The glow in the ice's colour, brightest where the edge faces the light, and the shadow, which
    // starts past the soft edge so it never reads as a dark outline. Over light content the glow
    // mostly goes, since it can only tint what is there.
    float fall = exp(-uni.material.y * pow(max(sd + 0.4 * r, 0.0) / reach, 2.0));
    float shadowFall = exp(-2.0 * pow(max(sd - 1.5, 0.0) / reach, 2.0));
    float strength = (uni.glow.x + uni.glow.y * facing * facing) * shimmer * (1 - 0.7 * lightBehind);
    float3 glow = clamp(hue, 0.0, 1.0) * fall * strength * 0.7;
    // Light of its own: over black it adds its colour, so its opacity is its brightness.
    float haloAlpha = max(dot(glow, float3(0.333)), uni.glow.w * shadowFall);
    float4 halo = float4(min(glow, float3(haloAlpha)), haloAlpha);

    float3 H = normalize(L + float3(0, 0, 1));
    float nh = max(dot(n, H), 0.0);
    // On a pin the glint stays on the bevel, off the number or logo on its face.
    float onBevel = domed ? smoothstep(-r - 1, -r + 1, sd) : 1.0;
    float spec = pow(nh, max(uni.material.x, 1.0)) * uni.more.w * onBevel;
    float soft = pow(nh, 12.0) * shimmer;
    float core = pow(h, 3.0);
    // The ice: a white middle falling to its hue at the edge, its highlight running with the light.
    float3 ice = mix(hue * 0.8, float3(1.0), uni.light.a * core) + spec + 0.08 * soft * hue;
    // The deep blue: darker at the edge, with a paler highlight.
    float3 deep = mix(deepHue * uni.material.z, deepHue, core) + spec * 1.5;
    // Between the two, the deep sheath grows in from the edge rather than the colours mixing: a mid
    // colour stands out from nothing, and a light middle in a dark sheath stands out from anything.
    // A pin's tint rests at 0 or 1 and blends the two looks between them, so a fade changes its look evenly.
    float sheath = tinted ? mix(sheathOver(0, uni.behind.w, across), sheathOver(1, uni.behind.w, across), lightBehind)
                          : sheathOver(lightBehind, uni.behind.w, across);
    float3 colour = mix(ice, deep, sheath);
    // A pin's face is shaded by how it faces the light, so its bevel, and a dome where there is one,
    // is darker away from it. Its slope is read wider, so the crease toward the square tip stays soft.
    if (domed) {
        float3 round = normalize(float3(glowSide * tilt, sqrt(max(1 - tilt * tilt, 0.0))));
        colour *= mix(1.0, 0.45 + 0.75 * max(dot(round, L), 0.0), uni.headMore.z);
    }
    float edge = clamp(0.5 - sd, 0.0, 1.0);
    // A pin's edge has its own opacity, so it stays crisp over dark content where live ink's fades.
    float edgeOpacity = domed ? uni.headMore.w : uni.material.w;
    float alpha = mix(edgeOpacity + (1 - edgeOpacity) * core, 0.95, sheath) * edge;
    // The hold's light: a thread of light along the gel's middle that runs back from where the pen
    // lifted, spreading to the gel's edge behind its front, with a glow round it. Its front is round
    // like the line's own end.
    if (!tinted && uni.holdLook.x > 0 && (uni.holdFill[0].y > 0 || uni.holdFill[1].y > 0)) {
        float lag = r / uni.scale * (1 - h);
        float3 first = holdFillAt(uni.holdFill[0], uni.holdLook, along, lag);
        float3 second = holdFillAt(uni.holdFill[1], uni.holdLook, along, lag);
        float lit = max(first.x, second.x) * uni.holdLook.x;
        float spread = first.x >= second.x ? first.y : second.y;
        float swell = max(uni.holdFill[0].z * uni.holdFill[0].y, uni.holdFill[1].z * uni.holdFill[1].y);
        float3 iceLit = mix(hue, float3(1.0), 0.42 + 0.45 * core);
        float3 deepLit = mix(float3(0.16, 0.48, 1.0), float3(0.70, 0.88, 1.0), core * 0.85);
        float filled = min(1.0, lit * pow(h, mix(10.0, 1.2, spread)) * (1 + 0.3 * swell));
        colour = mix(colour, mix(iceLit, deepLit, sheath), filled * 0.92)
            + float3(1.0) * pow(h, 8.0) * lit * (0.35 + 0.25 * swell) * (1 - 0.6 * sheath);
        alpha = max(alpha, filled * edge * 0.97);
        float glowFall = exp(-3.0 * pow(max(sd, 0.0) / (reach * 1.2), 2.0));
        float g = clamp(max(first.z, second.z) * uni.holdLook.x * uni.holdLook.y * (0.16 + 0.12 * swell) * glowFall
                        * (1 - 0.6 * lightBehind), 0.0, 1.0);
        halo = halo + float4(mix(hue, float3(1.0), 0.4) * g, g) * (1 - halo.a);
    }
    float4 body = float4(clamp(colour, 0.0, 1.0) * alpha, alpha);
    // A pin's white border starts under its soft edge and lies over its glow and shadow, so a pin
    // stands out from any picture: a white rim where the gel alone would match what is behind it.
    float borderAlpha = bordered && uni.border.x > 0
        ? uni.border.y * clamp(sd + 1, 0.0, 1.0) * (1 - smoothstep(uni.border.x - 0.5, uni.border.x + 0.5, sd)) : 0;
    float4 under = float4(borderAlpha) + halo * (1 - borderAlpha);
    return body + under * (1 - body.a);
}
