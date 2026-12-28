const m   = @import("math.zig");
const Vec3 = m.Vec3;
const Rng  = m.Rng;

pub const MoodKind = enum { calm, chaos, geometric, strange, random };

pub const Mood = struct {
    kind: MoodKind,

    // Palette bias
    saturation:   f32,   // 0 = grey, 1 = vivid
    brightness:   f32,   // overall brightness
    pastel:       f32,   // how much to wash towards white

    // Scene bias
    sphere_count: u32,   // number of objects
    chaos_factor: f32,   // 0 = orderly, 1 = chaotic placement

    // Render style
    toon_shading: bool,
    fisheye:      bool,
    emit_chance:  f32,   // probability a material is emissive
    glass_chance: f32,

    // Post-process enabling flags
    pp_bloom:       bool,
    pp_kaleid:      bool,
    pp_pixel_sort:  bool,
    pp_dither:      bool,
    pp_color_grade: bool,

    pub fn calm() Mood {
        return .{
            .kind = .calm,
            .saturation = 0.4, .brightness = 1.0, .pastel = 0.5,
            .sphere_count = 30, .chaos_factor = 0.3,
            .toon_shading = false, .fisheye = false,
            .emit_chance = 0.08, .glass_chance = 0.25,
            .pp_bloom = true, .pp_kaleid = false, .pp_pixel_sort = false,
            .pp_dither = false, .pp_color_grade = true,
        };
    }
    pub fn chaos() Mood {
        return .{
            .kind = .chaos,
            .saturation = 1.0, .brightness = 1.4, .pastel = 0.0,
            .sphere_count = 80, .chaos_factor = 1.0,
            .toon_shading = false, .fisheye = true,
            .emit_chance = 0.3, .glass_chance = 0.1,
            .pp_bloom = true, .pp_kaleid = false, .pp_pixel_sort = true,
            .pp_dither = true, .pp_color_grade = true,
        };
    }
    pub fn geometric() Mood {
        return .{
            .kind = .geometric,
            .saturation = 0.8, .brightness = 1.1, .pastel = 0.1,
            .sphere_count = 50, .chaos_factor = 0.0,
            .toon_shading = true, .fisheye = false,
            .emit_chance = 0.05, .glass_chance = 0.0,
            .pp_bloom = false, .pp_kaleid = true, .pp_pixel_sort = false,
            .pp_dither = false, .pp_color_grade = true,
        };
    }

    pub fn strange() Mood {
        return .{
            .kind = .strange,
            .saturation = 1.0, .brightness = 1.35, .pastel = 0.0,
            .sphere_count = 120, .chaos_factor = 1.0,
            .toon_shading = false, .fisheye = true,
            .emit_chance = 0.42, .glass_chance = 0.32,
            .pp_bloom = true, .pp_kaleid = true, .pp_pixel_sort = true,
            .pp_dither = true, .pp_color_grade = true,
        };
    }

    pub fn fromKind(kind: MoodKind, rng: *Rng) Mood {
        return switch (kind) {
            .calm      => calm(),
            .chaos     => chaos(),
            .geometric => geometric(),
            .strange   => strange(),
            .random    => {
                // randomly pick one or blend
                return switch (rng.usize_range(0, 4)) {
                    0 => calm(),
                    1 => chaos(),
                    2 => geometric(),
                    else => strange(),
                };
            },
        };
    }
};

/// Generate a random color biased by the mood.
pub fn randomColor(mood: *const Mood, rng: *Rng) Vec3 {
    var c = Vec3{
        .x = rng.float(),
        .y = rng.float(),
        .z = rng.float(),
    };
    // pull towards grey to control saturation
    const grey = Vec3.splat((c.x + c.y + c.z) / 3.0);
    c = Vec3.lerp(grey, c, mood.saturation);
    // pastel: blend towards white
    c = Vec3.lerp(c, Vec3.one, mood.pastel * rng.float());
    // brightness scale
    c = Vec3.scale(c, mood.brightness);
    return Vec3.clamp01(c);
}
