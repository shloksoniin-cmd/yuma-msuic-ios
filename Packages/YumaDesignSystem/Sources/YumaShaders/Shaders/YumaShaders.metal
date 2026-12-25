#include <metal_stdlib>
using namespace metal;

/// Port of Android `LavaBackground.kt` AGSL shader (8 drifting metaball blobs + halo).
/// Computes blob positions analytically to keep SwiftUI Shader arguments strictly scalar.
[[ stitchable ]] half4 lavaBackground(
    float2 position,
    half4 currentColor,
    float width,
    float height,
    float time,
    float brightness,
    float tiltX,
    float tiltY,
    half4 primaryColor,
    half4 secondaryColor
) {
    float2 size = max(float2(width, height), float2(1.0));
    float minDim = min(size.x, size.y);
    float2 uv = position;

    float field = 0.0;
    float3 weightedColor = float3(0.0);
    float weightSum = 0.0001;

    for (int i = 0; i < 8; i++) {
        float fi = float(i);
        float speedX = 0.18 + 0.04 * fi;
        float speedY = 0.13 + 0.03 * fmod(fi * 3.0, 5.0);
        float phase = fi * 1.37;

        float cx = size.x * (0.5 + 0.36 * sin(time * speedX + phase)) + tiltX * (12.0 + fi * 4.0);
        float cy = size.y * (0.5 + 0.38 * cos(time * speedY + phase * 1.17)) + tiltY * (12.0 + fi * 4.0);

        float radius = minDim * (0.14 + 0.025 * sin(time * 0.35 + fi));
        float stretchY = 1.0 + 0.18 * sin(time * 0.4 + phase);

        float2 d = uv - float2(cx, cy);
        d.y /= stretchY;

        float contrib = (radius * radius) / max(dot(d, d), 1.0);
        field += contrib;

        float mixT = clamp(fi / 7.0, 0.0, 1.0);
        float3 blobColor = mix(float3(primaryColor.rgb), float3(secondaryColor.rgb), mixT);
        weightedColor += blobColor * contrib;
        weightSum += contrib;
    }

    float3 rgb = weightedColor / weightSum;
    float body = smoothstep(0.85, 1.15, field);
    float halo = smoothstep(0.30, 0.90, field) * 0.30;
    float alpha = max(body, halo) * clamp(brightness, 0.0, 1.0) * 0.34;

    float3 outRGB = mix(float3(currentColor.rgb), rgb, alpha);
    return half4(half3(outRGB), currentColor.a);
}

/// Port of Android `AmbientBackdrop.kt` AGSL shader (4-tone mesh + sine ribbon + grain).
[[ stitchable ]] half4 ambientBackdrop(
    float2 position,
    half4 currentColor,
    float width,
    float height,
    float time,
    half4 seamLeft,
    half4 seamRight,
    half4 deepColor,
    half4 accentColor
) {
    float2 size = max(float2(width, height), float2(1.0));
    float2 uv = position / size;

    float3 color = float3(deepColor.rgb);

    // Gaussian pool (seamLeft)
    float2 pLeft = float2(0.25 + 0.12 * sin(time * 0.12), 0.28 + 0.10 * cos(time * 0.10));
    float dLeft = length(uv - pLeft);
    color = mix(color, float3(seamLeft.rgb), exp(-dLeft * dLeft * 3.2) * 0.72);

    // Undulating sine ribbon (seamRight)
    float ribbonY = 0.52 + 0.14 * sin(uv.x * 4.2 + time * 0.24) + 0.06 * cos(uv.x * 2.1 - time * 0.16);
    float dRibbon = abs(uv.y - ribbonY);
    color = mix(color, float3(seamRight.rgb), exp(-dRibbon * dRibbon * 18.0) * 0.65);

    // Accent light pool
    float2 pAccent = float2(0.75 + 0.14 * cos(time * 0.11), 0.22 + 0.12 * sin(time * 0.15));
    float dAccent = length(uv - pAccent);
    color = mix(color, float3(accentColor.rgb), exp(-dAccent * dAccent * 2.8) * 0.62);

    // Radial vignette + bottom darken for lyrics legibility
    float vignette = smoothstep(0.35, 1.1, length(uv - float2(0.5)));
    color *= (1.0 - vignette * 0.22);
    float bottomDarken = smoothstep(0.60, 1.0, uv.y);
    color *= (1.0 - bottomDarken * 0.24);

    // Subtle film grain to prevent banding
    float grain = (fract(sin(dot(position, float2(12.9898, 78.233))) * 43758.5453) - 0.5) * (1.0 / 255.0);
    color = clamp(color + grain, 0.0, 1.0);

    return half4(half3(color), 1.0);
}
