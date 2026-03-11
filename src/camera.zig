const std = @import("std");
const m   = @import("math.zig");
const Vec3 = m.Vec3;
const Ray  = m.Ray;
const Rng  = m.Rng;

pub const Camera = struct {
    origin:     Vec3,
    lower_left: Vec3,
    horizontal: Vec3,
    vertical:   Vec3,
    u: Vec3, v: Vec3, w: Vec3,
    lens_radius: f32,

    pub fn init(
        look_from:  Vec3,
        look_at:    Vec3,
        vup:        Vec3,
        vfov_deg:   f32,
        aspect:     f32,
        aperture:   f32,
        focus_dist: f32,
    ) Camera {
        const theta = vfov_deg * std.math.pi / 180.0;
        const h     = @tan(theta / 2.0);
        const vp_h  = 2.0 * h;
        const vp_w  = aspect * vp_h;

        const ww = Vec3.normalize(Vec3.sub(look_from, look_at));
        const uu = Vec3.normalize(Vec3.cross(vup, ww));
        const vv = Vec3.cross(ww, uu);

        const horiz = Vec3.scale(uu, vp_w  * focus_dist);
        const vert  = Vec3.scale(vv, vp_h  * focus_dist);
        const ll    = Vec3.sub(Vec3.sub(Vec3.sub(
            look_from,
            Vec3.scale(horiz, 0.5)),
            Vec3.scale(vert,  0.5)),
            Vec3.scale(ww, focus_dist));

        return .{
            .origin     = look_from,
            .lower_left = ll,
            .horizontal = horiz,
            .vertical   = vert,
            .u = uu, .v = vv, .w = ww,
            .lens_radius = aperture / 2.0,
        };
    }

    pub fn getRay(self: Camera, s: f32, t: f32, rng: *Rng) Ray {
        const rd     = Vec3.scale(rng.inDisk(), self.lens_radius);
        const offset = Vec3.add(Vec3.scale(self.u, rd.x), Vec3.scale(self.v, rd.y));
        const target = Vec3.add(self.lower_left,
                       Vec3.add(Vec3.scale(self.horizontal, s),
                                Vec3.scale(self.vertical,   t)));
        return .{
            .origin = Vec3.add(self.origin, offset),
            .dir    = Vec3.normalize(Vec3.sub(target, Vec3.add(self.origin, offset))),
        };
    }
};

/// Generate a random dramatic camera for a given scene bounding sphere.
pub fn randomCamera(center: Vec3, radius: f32, rng: *Rng, aspect: f32) Camera {
    // Place camera on a random point on a sphere around the scene
    const dist  = radius * rng.range(2.0, 4.5);
    const theta = rng.range(0.1, 0.5) * std.math.pi;
    const phi   = rng.range(0.0, 2.0) * std.math.pi;
    const from  = Vec3{
        .x = center.x + dist * @sin(theta) * @cos(phi),
        .y = center.y + dist * @sin(theta) * @sin(phi),
        .z = center.z + dist * @cos(theta),
    };
    // random look target near scene center with small jitter
    const jitter = Vec3.scale(rng.unitSphere(), radius * 0.3);
    const at     = Vec3.add(center, jitter);
    const vfov   = rng.range(20.0, 90.0);
    const aperture    = rng.range(0.0, 0.12);
    const focus_dist  = Vec3.len(Vec3.sub(at, from));

    return Camera.init(from, at, Vec3.up, vfov, aspect, aperture, focus_dist);
}
