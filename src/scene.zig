const std = @import("std");
const m = @import("math.zig");
const mat = @import("material.zig");
const Vec3 = m.Vec3;
const Ray = m.Ray;
const Rng = m.Rng;

// ─── AABB ─────────────────────────────────────────────────────────────────────

pub const AABB = struct {
    min: Vec3,
    max: Vec3,

    pub fn hit(self: AABB, ray: Ray, t_min: f32, t_max: f32) bool {
        var tlo = t_min;
        var thi = t_max;
        inline for ([3]u2{ 0, 1, 2 }) |axis| {
            const inv: f32 = 1.0 / switch (axis) {
                0 => ray.dir.x,
                1 => ray.dir.y,
                2 => ray.dir.z,
                else => unreachable,
            };
            const orig: f32 = switch (axis) {
                0 => ray.origin.x,
                1 => ray.origin.y,
                2 => ray.origin.z,
                else => unreachable,
            };
            const blo: f32 = switch (axis) {
                0 => self.min.x,
                1 => self.min.y,
                2 => self.min.z,
                else => unreachable,
            };
            const bhi: f32 = switch (axis) {
                0 => self.max.x,
                1 => self.max.y,
                2 => self.max.z,
                else => unreachable,
            };
            var t0 = (blo - orig) * inv;
            var t1 = (bhi - orig) * inv;
            if (inv < 0) std.mem.swap(f32, &t0, &t1);
            tlo = @max(tlo, t0);
            thi = @min(thi, t1);
            if (thi <= tlo) return false;
        }
        return true;
    }

    pub fn surrounding(a: AABB, b: AABB) AABB {
        return .{
            .min = .{ .x = @min(a.min.x, b.min.x), .y = @min(a.min.y, b.min.y), .z = @min(a.min.z, b.min.z) },
            .max = .{ .x = @max(a.max.x, b.max.x), .y = @max(a.max.y, b.max.y), .z = @max(a.max.z, b.max.z) },
        };
    }

    pub fn centroid(self: AABB) Vec3 {
        return Vec3.scale(Vec3.add(self.min, self.max), 0.5);
    }

    pub fn longestAxis(self: AABB) u2 {
        const d = Vec3.sub(self.max, self.min);
        if (d.x >= d.y and d.x >= d.z) return 0;
        if (d.y >= d.z) return 1;
        return 2;
    }
};

// ─── HitRecord ───────────────────────────────────────────────────────────────

pub const HitRecord = struct {
    p: Vec3,
    normal: Vec3,
    t: f32,
    front: bool,
    mat_idx: u32,
    u: f32,
    v: f32,
};

// ─── Primitives ───────────────────────────────────────────────────────────────

pub const Sphere = struct {
    center: Vec3,
    radius: f32,
    mat_idx: u32,

    pub fn boundingBox(self: Sphere) AABB {
        const r = @abs(self.radius);
        return .{
            .min = Vec3.sub(self.center, Vec3.splat(r)),
            .max = Vec3.add(self.center, Vec3.splat(r)),
        };
    }

    pub fn hit(self: Sphere, ray: Ray, t_min: f32, t_max: f32) ?HitRecord {
        const oc = Vec3.sub(ray.origin, self.center);
        const a = Vec3.lenSq(ray.dir);
        const hb = Vec3.dot(oc, ray.dir);
        const c = Vec3.lenSq(oc) - self.radius * self.radius;
        const disc = hb * hb - a * c;
        if (disc < 0) return null;
        const sq = @sqrt(disc);
        var root = (-hb - sq) / a;
        if (root < t_min or root > t_max) {
            root = (-hb + sq) / a;
            if (root < t_min or root > t_max) return null;
        }
        const p = ray.at(root);
        const outward = Vec3.scale(Vec3.sub(p, self.center), 1.0 / self.radius);
        const front = Vec3.dot(ray.dir, outward) < 0;
        const normal = if (front) outward else Vec3.neg(outward);
        // UV on sphere
        const theta = std.math.acos(-outward.y);
        const phi = std.math.atan2(-outward.z, outward.x) + std.math.pi;
        return HitRecord{
            .p = p,
            .normal = normal,
            .t = root,
            .front = front,
            .mat_idx = self.mat_idx,
            .u = phi / (2 * std.math.pi),
            .v = theta / std.math.pi,
        };
    }
};

pub const Plane = struct {
    normal: Vec3,
    d: f32, // plane eq: dot(normal,p) = d
    mat_idx: u32,

    pub fn hit(self: Plane, ray: Ray, t_min: f32, t_max: f32) ?HitRecord {
        const denom = Vec3.dot(self.normal, ray.dir);
        if (@abs(denom) < 1e-6) return null;
        const t = (self.d - Vec3.dot(self.normal, ray.origin)) / denom;
        if (t < t_min or t > t_max) return null;
        const p = ray.at(t);
        const front = denom < 0;
        return HitRecord{
            .p = p,
            .normal = if (front) self.normal else Vec3.neg(self.normal),
            .t = t,
            .front = front,
            .mat_idx = self.mat_idx,
            .u = 0,
            .v = 0,
        };
    }
};

// ─── BVH – flat array, midpoint split ────────────────────────────────────────

pub const BvhNode = struct {
    aabb: AABB,
    left_or_first: u32, // child left index (internal) or first sphere idx (leaf)
    count: u32, // 0 = internal, >0 = leaf object count
};

pub const Bvh = struct {
    nodes: []BvhNode,
    objects: []u32, // sphere indices sorted by BVH build

    pub fn hit(self: Bvh, spheres: []const Sphere, ray: Ray, t_min: f32, t_max: f32) ?HitRecord {
        if (self.nodes.len == 0) return null;
        return hitNode(self, spheres, ray, t_min, t_max, 0);
    }
};

fn hitNode(bvh: Bvh, spheres: []const Sphere, ray: Ray, t_min: f32, t_max: f32, idx: u32) ?HitRecord {
    const node = bvh.nodes[idx];
    if (!node.aabb.hit(ray, t_min, t_max)) return null;
    if (node.count > 0) {
        // Leaf
        var best: ?HitRecord = null;
        var cur_max = t_max;
        const start = node.left_or_first;
        const end = start + node.count;
        var i = start;
        while (i < end) : (i += 1) {
            const si = bvh.objects[i];
            if (spheres[si].hit(ray, t_min, cur_max)) |rec| {
                cur_max = rec.t;
                best = rec;
            }
        }
        return best;
    }
    // Internal
    const left_hit = hitNode(bvh, spheres, ray, t_min, t_max, node.left_or_first);
    const tmax2 = if (left_hit) |h| h.t else t_max;
    const right_hit = hitNode(bvh, spheres, ray, t_min, tmax2, node.left_or_first + 1);
    return right_hit orelse left_hit;
}

pub fn buildBvh(allocator: std.mem.Allocator, spheres: []const Sphere) !Bvh {
    if (spheres.len == 0) {
        return Bvh{
            .nodes = try allocator.alloc(BvhNode, 0),
            .objects = try allocator.alloc(u32, 0),
        };
    }
    const object_ids = try allocator.alloc(u32, spheres.len);
    for (object_ids, 0..) |*id, i| id.* = @intCast(i);

    var nodes = try std.ArrayListUnmanaged(BvhNode).initCapacity(allocator, 0);
    defer nodes.deinit(allocator);

    try buildNode(allocator, spheres, &nodes, object_ids, 0, @intCast(spheres.len));
    return Bvh{
        .nodes = try nodes.toOwnedSlice(allocator),
        .objects = object_ids,
    };
}

const CmpCtx = struct { spheres: []const Sphere, axis: u2 };
fn cmpAxis(ctx: CmpCtx, a: u32, b: u32) bool {
    const ca = ctx.spheres[a].boundingBox().centroid();
    const cb = ctx.spheres[b].boundingBox().centroid();
    return switch (ctx.axis) {
        0 => ca.x < cb.x,
        1 => ca.y < cb.y,
        2 => ca.z < cb.z,
        else => unreachable,
    };
}

fn buildNode(
    allocator: std.mem.Allocator,
    spheres: []const Sphere,
    nodes: *std.ArrayListUnmanaged(BvhNode),
    objects: []u32,
    start: u32,
    end: u32,
) !void {
    const node_idx = nodes.items.len;
    try nodes.append(allocator, undefined); // placeholder, we'll fill it

    // Compute bounding box of all objects in [start, end)
    var box = spheres[objects[start]].boundingBox();
    var i = start + 1;
    while (i < end) : (i += 1) box = box.surrounding(spheres[objects[i]].boundingBox());

    const count = end - start;
    if (count <= 4) {
        // Leaf
        nodes.items[node_idx] = .{
            .aabb = box,
            .left_or_first = start,
            .count = count,
        };
        return;
    }

    // Split on longest axis
    const axis = box.longestAxis();
    const mid = (start + end) / 2;
    const slice = objects[start..end];
    std.sort.pdq(u32, slice, CmpCtx{ .spheres = spheres, .axis = axis }, cmpAxis);

    nodes.items[node_idx] = .{
        .aabb = box,
        .left_or_first = @intCast(nodes.items.len),
        .count = 0,
    };
    try buildNode(allocator, spheres, nodes, objects, start, mid);
    try buildNode(allocator, spheres, nodes, objects, mid, end);
}

// ─── Scene ───────────────────────────────────────────────────────────────────

pub const Scene = struct {
    spheres: []Sphere,
    planes: []Plane,
    materials: []mat.Material,
    bvh: ?Bvh,
    background: Vec3,

    pub fn deinit(self: *Scene, allocator: std.mem.Allocator) void {
        allocator.free(self.spheres);
        allocator.free(self.planes);
        allocator.free(self.materials);
        if (self.bvh) |bvh| {
            allocator.free(bvh.nodes);
            allocator.free(bvh.objects);
        }
    }

    pub fn hit(self: *const Scene, ray: Ray, t_min: f32, t_max: f32) ?HitRecord {
        var best: ?HitRecord = null;
        var cur_max = t_max;

        // Planes (usually very few)
        for (self.planes) |pl| {
            if (pl.hit(ray, t_min, cur_max)) |rec| {
                cur_max = rec.t;
                best = rec;
            }
        }

        // Spheres via BVH
        if (self.bvh) |bvh| {
            if (bvh.hit(self.spheres, ray, t_min, cur_max)) |rec| {
                cur_max = rec.t;
                best = rec;
            }
        } else {
            for (self.spheres) |sp| {
                if (sp.hit(ray, t_min, cur_max)) |rec| {
                    cur_max = rec.t;
                    best = rec;
                }
            }
        }
        return best;
    }

    /// Centre of mass of all sphere centres — used by camera placement.
    pub fn centroid(self: *const Scene) Vec3 {
        if (self.spheres.len == 0) return Vec3.zero;
        var acc = Vec3.zero;
        for (self.spheres) |sp| acc = Vec3.add(acc, sp.center);
        return Vec3.scale(acc, 1.0 / @as(f32, @floatFromInt(self.spheres.len)));
    }

    pub fn boundingRadius(self: *const Scene) f32 {
        const c = self.centroid();
        var r: f32 = 0;
        for (self.spheres) |sp| {
            r = @max(r, Vec3.len(Vec3.sub(sp.center, c)) + @abs(sp.radius));
        }
        return if (r == 0) 5.0 else r;
    }
};
