shader_type canvas_item;
render_mode blend_mix;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float animation_time = 0.0;
uniform float rain_strength : hint_range(0.0, 1.0) = 0.0;
uniform float wind_angle = -0.18;
uniform float wind_strength = 0.12;
uniform vec2 viewport_size = vec2(1280.0, 720.0);

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float rain_layer(vec2 uv, vec2 grid_size, float speed, float width_pixels,
        float seed_offset, float slant) {
    vec2 pixel = uv * viewport_size;
    vec2 cell_size = viewport_size / grid_size;
    vec2 grid = pixel / cell_size;
    vec2 cell = floor(grid);
    vec2 local = fract(grid);

    float seed = hash21(cell + vec2(seed_offset, seed_offset * 1.73));
    float start_x = mix(0.10, 0.90, hash21(cell + seed_offset + 4.7));
    float start_y = hash21(cell + seed_offset + 9.1);
    float phase = fract(local.y + start_y + animation_time * speed);
    float streak_length = mix(0.34, 0.92, hash21(cell + seed_offset + 17.3));
    float vertical_head = 1.0 - phase;
    float center_x = fract(start_x + (0.5 - phase) * slant + wind_angle * phase);

    float lateral = abs(local.x - center_x);
    lateral = min(lateral, 1.0 - lateral);
    float width_in_cell = width_pixels / max(cell_size.x, 1.0);
    float aa = max(fwidth(lateral), 0.0015);
    float horizontal = 1.0 - smoothstep(
        width_in_cell * 0.45 - aa,
        width_in_cell * 0.85 + aa,
        lateral
    );

    float tail_distance = streak_length - phase;
    float vertical_aa = max(fwidth(phase), 0.0015);
    float tail = smoothstep(-vertical_aa, vertical_aa * 2.0, tail_distance);
    float head_fade = smoothstep(0.0, 0.10 + vertical_aa, phase);
    float vertical = tail * head_fade;
    float tapered_head = exp(-phase * phase * 44.0);
    float visibility = smoothstep(0.08, 0.26, seed);
    float soft_core = horizontal * vertical;
    float halo = exp(-lateral * lateral / max(width_in_cell * width_in_cell * 7.0, 0.00001));
    return clamp((soft_core * 0.78 + halo * tapered_head * 0.10) * visibility, 0.0, 1.0);
}

void fragment() {
    vec2 uv = SCREEN_UV;
    float far_rain = rain_layer(uv, vec2(48.0, 24.0), 1.25, 1.05, 3.0, 0.10);
    float mid_rain = rain_layer(uv, vec2(33.0, 17.0), 1.70, 1.25, 19.0, 0.16);
    float near_rain = rain_layer(uv, vec2(20.0, 11.0), 2.05, 1.65, 41.0, 0.22);
    float rain = clamp(far_rain * 0.38 + mid_rain * 0.52 + near_rain * 0.62, 0.0, 1.0);
    rain *= rain_strength;

    vec2 refraction = vec2(-wind_strength * 0.00065, 0.00035) * rain;
    vec3 scene = texture(screen_texture, SCREEN_UV + refraction).rgb;
    vec3 cool_highlight = vec3(0.70, 0.82, 0.96) * rain * 0.10;
    float soft_glint = smoothstep(0.16, 0.82, rain) * rain_strength * 0.05;
    COLOR = vec4(scene + cool_highlight + vec3(soft_glint), 1.0);
}
