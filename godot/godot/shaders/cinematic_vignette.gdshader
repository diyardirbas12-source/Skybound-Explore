shader_type canvas_item;

uniform float vignette_strength : hint_range(0.0, 0.5) = 0.16;
uniform float vignette_inner_radius : hint_range(0.0, 1.0) = 0.38;
uniform float vignette_outer_radius : hint_range(0.0, 1.5) = 0.82;

void fragment() {
    vec2 centered = UV * 2.0 - vec2(1.0);
    float distance_from_center = length(centered);
    float vignette = smoothstep(vignette_inner_radius, vignette_outer_radius, distance_from_center);
    COLOR = vec4(0.0, 0.0, 0.0, vignette * vignette_strength);
}
