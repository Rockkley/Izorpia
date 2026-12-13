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

float rain_layer(vec2 uv, float cell_width, float cell_height, float speed,
        float thickness, float layer_seed, float slant) {
    vec2 pixel = uv * viewport_size;
    vec2 grid = pixel / vec2(cell_width, cell_height);
    vec2 cell = floor(grid);
    vec2 local = fract(grid);
    float seed = hash21(cell + vec2(layer_seed, layer_seed * 1.73));
    float start_x = mix(0.12, 0.88, hash21(cell + layer_seed + 4.7));
    float start_y = hash21(cell + layer_seed + 9.1);
    float phase = fract(start_y + animation_time * speed);
    float distance_from_head = fract(phase - local.y);
    float streak_length = mix(0.22, 0.82, hash21(cell + layer_seed + 17.3));
    float drift = (distance_from_head - 0.5 * streak_length) * slant;
    float center_x = fract(start_x + drift + wind_angle * distance_from_head);
    float lateral_distance = abs(local.x - center_x);
    lateral_distance = min(lateral_distance, 1.0 - lateral_distance);
    float horizontal_mask = 1.0 - smoothstep(thickness, thickness * 2.8, lateral_distance);
    float vertical_mask = 1.0 - smoothstep(streak_length - 0.035, streak_length, distance_from_head);
    float head = exp(-distance_from_head * distance_from_head * 150.0);
    float visibility = smoothstep(0.12, 0.34, seed);
    return (horizontal_mask * vertical_mask + head * horizontal_mask * 0.45) * visibility;
}

void fragment() {
    vec2 uv = SCREEN_UV;
    float far_rain = rain_layer(uv, 30.0, 58.0, 1.45, 0.055, 3.0, 0.11);
    float mid_rain = rain_layer(uv, 52.0, 94.0, 1.95, 0.040, 19.0, 0.18);
    float near_rain = rain_layer(uv, 86.0, 148.0, 2.5, 0.030, 41.0, 0.26);
    float rain = clamp(far_rain * 0.42 + mid_rain * 0.66 + near_rain * 0.92, 0.0, 1.0);
    rain *= rain_strength;

    vec2 distortion = vec2(-wind_strength * 0.0018, 0.0012) * rain;
    vec3 scene = texture(screen_texture, SCREEN_UV + distortion).rgb;
    vec3 cool_highlight = vec3(0.70, 0.83, 0.98) * rain * 0.19;
    float droplet_glint = pow(rain, 2.4) * rain_strength * 0.16;
    vec3 result = scene + cool_highlight + vec3(droplet_glint);
    COLOR = vec4(result, 1.0);
}
