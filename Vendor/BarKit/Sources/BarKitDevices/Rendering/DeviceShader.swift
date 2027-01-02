/// The Metal source for a device on a stage, compiled when the first one is
/// shown. Text rather than a `.metal` file, so the package needs no resource
/// bundle and builds the same from Xcode and from the command line.
enum DeviceShader {
    static let source = """
        #include <metal_stdlib>
        #include <metal_raytracing>
        using namespace metal;
        using namespace metal::raytracing;

        constant bool traced [[function_constant(0)]];

        // Field for field the structures in DeviceScene.swift and DeviceShape.swift.
        struct Corner {
            packed_float3 place;
            packed_float3 normal;
            float open;       // How much of the room it can see, 0...1.
            uint finish;
        };
        struct Finish {
            packed_float3 colour;
            float roughness;
            float metal;
            float glow;
            float pressed;    // 1 for the button.
            float unused;
        };
        struct Scene {
            float4x4 toView;
            float4x4 toClip;
            float4x4 toModel;
            float4x4 pressed; // The button, from its place at rest, and back.
            float4x4 unpressed;
            float4 axis;      // The way light runs up the device; w is where it starts.
            float4 sweep;     // Length of that run, solid, spark, whether it fades evenly.
            float4 look;      // Dark page, distance to the eye, lift, shadow strength.
            float4 shadow;    // Slant towards the light, softness across and down.
        };

        // MARK: The studio

        // A rectangle of light as seen from the device. Rough surfaces see it
        // blurred: wider, and dimmer by as much.
        static float softbox(float3 way, float3 centre, float3 across, float2 half_size, float blur)
        {
            across = normalize(across - centre * dot(across, centre));
            float ahead = dot(way, centre);
            float2 place = float2(dot(way, across), dot(way, cross(centre, across))) / max(ahead, .05);
            float2 lit = smoothstep(half_size + blur, max(half_size - blur, 0.) - .001, abs(place));
            float2 spread = half_size / (half_size + blur * .6);
            return lit.x * lit.y * spread.x * spread.y * smoothstep(0., .25, ahead);
        }

        // What a surface reflects when it looks along `way`.
        static float3 studio(float3 way, float roughness, float dark)
        {
            float blur = .035 + 1.5 * roughness * roughness + .25 * roughness;
            float3 light = 0;
            light += float3(1.02, 1., .97) * 11. * softbox(way, normalize(float3(-.55, .8, .55)), float3(1, 0, 0), float2(.42, .3), blur);
            light += float3(.97, 1., 1.04) * 8. * softbox(way, normalize(float3(.95, .28, .22)), float3(0, 0, 1), float2(.13, .85), blur);
            light += 6. * softbox(way, normalize(float3(.1, 1., -.55)), float3(1, 0, 0), float2(1.7, .22), blur);
            // A broad, soft panel beside the viewer, for a sheen on flat faces.
            light += 2.6 * softbox(way, normalize(float3(-.62, .3, .72)), float3(0, 1, 0), float2(.75, .35), .55 + blur);
            // The room: a pale wall behind the device that its edges pick up,
            // and next to nothing behind the viewer, so black stays black.
            float behind = smoothstep(.35, -.75, way.z);
            light += mix(.1, dark > .5 ? 1.15 : .7, behind) * mix(.55, 1., way.y * .5 + .5);
            return light;
        }

        // Light arriving from everywhere at a matte surface.
        static float3 daylight(float3 normal)
        {
            float above = normal.y * .5 + .5;
            float key = saturate(dot(normal, normalize(float3(-.45, .7, .75))) * .8 + .2);
            float fill = saturate(dot(normal, normalize(float3(.9, .1, .5))));
            return mix(.2, .42, above) + .62 * key * float3(1.02, 1., .97) + .12 * fill;
        }

        // MARK: Device

        // Coloured once per sample, not once per pixel: thin bright edges on
        // dark plastic would break up otherwise.
        struct Point {
            float4 clip [[position]];
            float3 view [[sample_perspective]];
            float3 model [[sample_perspective]];
            float3 normal [[sample_perspective]];
            float open [[sample_perspective]];
            uint finish [[flat]];
        };

        vertex Point deviceCorner(uint id [[vertex_id]],
                                  const device Corner *corners [[buffer(0)]],
                                  constant Scene &scene [[buffer(1)]],
                                  const device Finish *finishes [[buffer(2)]])
        {
            Corner corner = corners[id];
            float4 place = float4(float3(corner.place), 1);
            float4 normal = float4(float3(corner.normal), 0);
            if (finishes[corner.finish].pressed > 0) {
                place = scene.pressed * place;
                normal = scene.pressed * normal;
            }
            float4 view = scene.toView * place;
            Point point;
            point.clip = scene.toClip * view;
            point.view = view.xyz;
            point.model = float3(corner.place);
            point.normal = (scene.toView * normal).xyz;
            point.open = corner.open;
            point.finish = corner.finish;
            return point;
        }

        static float3 surface(Finish finish, float3 normal, float3 toEye, float open, float3 reflection)
        {
            float facing = saturate(dot(normal, toEye));
            float3 colour = float3(finish.colour);
            float3 straight = mix(float3(.04), colour, finish.metal);
            float grazing = pow(1. - facing, 5.) * (1. - finish.roughness * .75);
            float3 shine = straight + (1. - straight) * grazing;
            return colour * (1. - finish.metal) * (1. - shine) * daylight(normal) * open + shine * reflection;
        }

        // What a mirror ray meets: the device itself, or the studio. `onward`
        // is the way it looks in the device's own axes.
        static float3 reflected(float3 from, float3 onward, float3 way, float roughness, constant Scene &scene,
                                primitive_acceleration_structure shape, const device Corner *corners,
                                const device uint *triangles, const device Finish *finishes)
        {
            float3 room = studio(way, roughness, scene.look.x);
            ray mirror(from, normalize(onward), .05, 1000.);
            intersector<triangle_data> tracer;
            tracer.assume_geometry_type(geometry_type::triangle);
            tracer.force_opacity(forced_opacity::opaque);
            auto hit = tracer.intersect(mirror, shape);
            if (hit.type == intersection_type::none) { return room; }
            const device uint *triangle = triangles + hit.primitive_id * 3;
            float3 share = float3(1. - hit.triangle_barycentric_coord.x - hit.triangle_barycentric_coord.y,
                                  hit.triangle_barycentric_coord);
            float3 normal = 0;
            float open = 0;
            for (uint i = 0; i < 3; i++) {
                normal += float3(corners[triangle[i]].normal) * share[i];
                open += corners[triangle[i]].open * share[i];
            }
            normal = normalize((scene.toView * float4(normal, 0)).xyz);
            Finish finish = finishes[corners[triangle[0]].finish];
            float3 beyond = studio(reflect(way, normal), max(finish.roughness, roughness), scene.look.x);
            float3 seen = surface(finish, normal, -way, open, beyond * open);
            // One ray speaks for less and less of what a rough surface sees, and
            // for least of all when the thing it met is far off.
            float blur = roughness * (1.4 + .16 * hit.distance);
            return mix(seen, mix(room * .5, room, saturate(blur - 1.)), saturate(blur));
        }

        static float3 encoded(float3 light)
        {
            // Straight up to a point, then a soft shoulder for the highlights.
            light = select(light, .62 + .38 * (1. - exp((.62 - light) / .38)), light > .62);
            return select(1.055 * pow(light, 1. / 2.4) - .055, light * 12.92, light < .0031308);
        }

        fragment float4 deviceColour(Point point [[stage_in]],
                                     constant Scene &scene [[buffer(1)]],
                                     const device Finish *finishes [[buffer(2)]],
                                     const device Corner *corners [[buffer(3)]],
                                     const device uint *triangles [[buffer(4)]],
                                     primitive_acceleration_structure shape [[buffer(5), function_constant(traced)]])
        {
            Finish finish = finishes[point.finish];
            float3 normal = normalize(point.normal);
            float3 toEye = normalize(float3(0, 0, scene.look.y) - point.view);
            // Interpolated normals can lean past the edge of what is visible.
            float lean = dot(normal, toEye);
            if (lean < .02) { normal = normalize(normal + toEye * (.02 - lean)); }
            // Tight curves would sparkle; let them see a wider, softer room.
            float bend = length(fwidth(normal));
            finish.roughness = saturate(finish.roughness + min(bend * .22, .25));

            float3 way = reflect(-toEye, normal);
            float3 reflection;
            if (traced && finish.roughness < .6) {
                // The device is traced as it is at rest, so a button looks out
                // from its place there.
                float4 out = scene.toModel * float4(normal, 0), onward = scene.toModel * float4(way, 0);
                if (finish.pressed > 0) { out = scene.unpressed * out; onward = scene.unpressed * onward; }
                reflection = reflected(point.model + out.xyz * .04, onward.xyz, way, finish.roughness, scene, shape, corners, triangles, finishes);
            } else {
                reflection = studio(way, finish.roughness, scene.look.x);
            }
            float shelter = mix(1., saturate(point.open * 1.4), .75 + .25 * finish.roughness);
            float3 light = surface(finish, normal, toEye, point.open, reflection * shelter);

            // Light runs up from the cable, leaving the device solid behind it.
            float along = (dot(point.model, scene.axis.xyz) - scene.axis.w) / scene.sweep.x;
            float front = mix(-.16, 1.16, scene.sweep.y);
            float solid = mix(smoothstep(front + .14, front - .14, along), scene.sweep.y, scene.sweep.w);
            float spark = scene.sweep.z * exp(-pow((along - front) / .055, 2.));
            light += float3(finish.colour) * finish.glow * solid;

            float dark = scene.look.x;
            float3 colour = encoded(light);
            float pale = dot(colour, float3(.2126, .7152, .0722));
            float rim = pow(1. - saturate(dot(normal, toEye)), 2.5);
            float3 ghost = mix(dark > .5 ? .72 : .5, pale, dark > .5 ? .45 : .3);
            float thickness = saturate((dark > .5 ? .2 : .26) + .3 * rim + .16 * (1. - point.open));
            float4 result = mix(float4(ghost * thickness, thickness), float4(colour, 1), solid);

            float3 warm = float3(1., .95, .86);
            float glow = saturate(spark * (.35 + .65 * saturate(rim + pale + .25)));
            result = mix(result, float4(warm, 1), glow);
            return result;
        }

        // MARK: Shadow

        // The device flattened onto the grid, along the line of the light.
        vertex float4 shadowCorner(uint id [[vertex_id]],
                                   const device Corner *corners [[buffer(0)]],
                                   constant Scene &scene [[buffer(1)]],
                                   const device Finish *finishes [[buffer(2)]])
        {
            float4 place = float4(float3(corners[id].place), 1);
            if (finishes[corners[id].finish].pressed > 0) { place = scene.pressed * place; }
            float4 view = scene.toView * place;
            float height = max(view.z + scene.look.z, 0.);
            view.xy -= scene.shadow.xy * height;
            view.z = -scene.look.z;
            float4 clip = scene.toClip * view;
            clip.z = clip.w * .5;
            return clip;
        }

        fragment float4 shadowShape() { return 1; }

        struct Page {
            float4 clip [[position]];
            float2 place;
        };

        vertex Page shadowPage(uint id [[vertex_id]])
        {
            float2 corner = float2((id << 1) & 2, id & 2);
            return { float4(corner * 2 - 1, 0, 1), float2(corner.x, 1 - corner.y) };
        }

        fragment float4 shadowColour(Page page [[stage_in]],
                                     constant Scene &scene [[buffer(1)]],
                                     texture2d<float> shape [[texture(0)]])
        {
            constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
            // Taps on a sunflower, each reading a patch as wide as the gaps.
            const int taps = 28;
            float2 reach = scene.shadow.zw;
            float width = reach.x * shape.get_width();
            float detail = log2(max(width * .42, 1.));
            float shade = 0, total = 0;
            for (int i = 0; i < taps; i++) {
                float distance = sqrt((i + .5) / taps);
                float angle = i * 2.39996;
                float weight = exp(-2. * distance * distance);
                shade += weight * shape.sample(smooth, page.place + reach * distance * float2(cos(angle), sin(angle)), level(detail)).r;
                total += weight;
            }
            return float4(0, 0, 0, shade / total * scene.look.w);
        }

        // MARK: Openness

        // How much of the room each corner can see, found once by looking out
        // from it in every direction. Creases and holes come out dark. A corner
        // that mostly sees the backs of surfaces is inside another piece, and
        // is marked -1.
        kernel void deviceOpenness(uint id [[thread_position_in_grid]],
                                   device Corner *corners [[buffer(0)]],
                                   constant float &reach [[buffer(1)]],
                                   primitive_acceleration_structure shape [[buffer(2)]],
                                   const device uint *triangles [[buffer(3)]])
        {
            const int looks = 160;
            float3 normal = normalize(float3(corners[id].normal));
            float3 side = normalize(abs(normal.y) < .9 ? cross(normal, float3(0, 1, 0)) : cross(normal, float3(1, 0, 0)));
            float3 up = cross(normal, side);
            intersector<triangle_data> tracer;
            tracer.assume_geometry_type(geometry_type::triangle);
            tracer.force_opacity(forced_opacity::opaque);
            float open = 0;
            int backs = 0;
            for (int i = 0; i < looks; i++) {
                float height = sqrt((i + .5) / looks);
                float angle = i * 2.39996;
                float3 way = normal * sqrt(max(1. - height * height, 0.)) + (side * cos(angle) + up * sin(angle)) * height;
                auto hit = tracer.intersect(ray(float3(corners[id].place) + normal * .06, way, .01, reach), shape);
                if (hit.type == intersection_type::none) { open += 1.; continue; }
                open += .75 * hit.distance / reach;
                const device uint *triangle = triangles + hit.primitive_id * 3;
                float3 facing = float3(corners[triangle[0]].normal) + float3(corners[triangle[1]].normal)
                    + float3(corners[triangle[2]].normal);
                backs += dot(facing, way) > 0. ? 1 : 0;
            }
            corners[id].open = backs * 2 > looks ? -1. : open / looks;
        }
        """
}
