shader_type spatial;
render_mode diffuse_lambert;
// Felt variant of the toon shader (hats, scarves, earmuffs). Chosen by Toon.apply()
// when the source material name contains "felt".

#define FELT
#include "res://src/shaders/toon_body.gdshaderinc"
