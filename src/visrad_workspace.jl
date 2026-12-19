# Reader for VisRad workspaces (`.vrw`). It reads the target components (primitives and
# CAD meshes) and the laser beams with their pointing and spots.
#
# The workspace layout is undocumented (VR/files/workspace_files.html says only that it
# is a text file). The format handling in this file was read off two workspaces with
# Workspace Format ID 11 and target-component format 29. One is a NIF hohlraum with
# bundled CAD (VisRad 20.0.0, laser-beam format 22), and the other is a primitive hohlraum
# with a foil (VisRad 21.0.0, laser-beam format 23). Details those files do not fix are
# labeled *assumption*; see
# `reference/research-notes.md`, "VisRad workspace files".

"""
    VisRadObject

One target component of a VisRad workspace, as read by `read_visrad_workspace`.

Fields: `name`; VisRad's object `type` code and the `kind` Briareus recognizes
(`:mesh` for CAD/generalized meshes, `:sphere`, `:cylinder`, `:disk`, `:rectangle`,
`:cylindrical_hohlraum`, `:other`); the `folder` path in VisRad's component tree (`""` at the top); `params`,
every `key = value` line of the object verbatim; `rotation` and `position` (mm), the
object frame in the target-chamber frame (`x_chamber = rotation * x_object +
position`); `mesh`, the surface in the chamber frame (mm) for meshes (one patch per
VisRad surface element, without faces that repeat an earlier face with the same
winding) and `nothing` otherwise; `albedo`, `conversion` (x-ray
conversion efficiency) and `reflectivity` (laser); the flags `radiosity`, `laser`
(direct laser deposition) and `visible`; and `color` (RGB in [0, 1]).
"""
struct VisRadObject
    name::String
    type::Int
    kind::Symbol
    folder::String
    params::Dict{String,String}
    rotation::SMatrix{3,3,Float64,9}
    position::Vec3
    mesh::Union{Nothing,Mesh}
    albedo::Float64
    conversion::Float64
    reflectivity::Float64
    radiosity::Bool
    laser::Bool
    visible::Bool
    color::NTuple{3,Float64}
end

function Base.show(io::IO, o::VisRadObject)
    print(io, "VisRadObject(\"", o.name, "\", :", o.kind)
    o.mesh === nothing || print(io, ", ", ntriangles(o.mesh), " triangles")
    print(io, ")")
end

"""
    VisRadWorkspace

Contents of a VisRad workspace file (`read_visrad_workspace`): `path`, VisRad `version`
string, `objects` (`VisRadObject`s in file order), `beams` (`Beam`s), `clusters` (beam
cluster names in file order), and `rows`, the raw beam records (one `NamedTuple` per
beam with every column of the beam table, the reference frame name and any power
tables).
"""
struct VisRadWorkspace
    path::String
    version::String
    objects::Vector{VisRadObject}
    beams::Vector{Beam{Float64}}
    clusters::Vector{String}
    rows::Vector{NamedTuple}
end

function Base.show(io::IO, ws::VisRadWorkspace)
    print(io, "VisRadWorkspace(\"", basename(ws.path), "\", VisRad ", ws.version, ", ",
          length(ws.objects), " objects, ", length(ws.beams), " beams, ",
          count(b -> _vr_v(b.power) > 0, ws.beams), " on)")
end

# VisRad object type codes seen in workspaces. Meanings of 1 to 5 are inferred from
# their parameters and element counts (*assumption* for the code itself); 13 is an
# explicit node/connectivity mesh. 11 is the small invisible "reference cone" VisRad
# creates for a multi-shape STEP import, and the shapes are placed in its reference frame
# (VR/grid/import_export_cad_files.html); it is not meshed.
const _VRW_KINDS = Dict(1 => :sphere, 2 => :cylinder, 3 => :disk, 4 => :rectangle, 5 => :cylindrical_hohlraum,
                        11 => :cone, 13 => :mesh)

# Return the offset (mm, object frame) from the key point of VisRad object `name` that
# its position refers to, to the object's centroid. VisRad positions a cylinder by its
# centroid, top, or bottom (VR/grid/set_object_position.html), stored as 0, 1, or 2. The
# top is the `+z` end of the cylinder: tubes positioned by their bottom at a hohlraum wall
# then extend outward (*assumption* for the stored codes and the end names).
function _vrw_key_offset(p, name)
    id = _vrw_int(p, "Set position of ID", name, 0)
    id == 0 && return zero(Vec3)
    kind = get(_VRW_KINDS, _vrw_int(p, "Object type", name, -1), :other)
    (kind === :cylinder && id in (1, 2)) ||
        throw(ArgumentError("VisRad object $name is positioned by a key point other than its centroid (not supported)"))
    half = 5 * _vrw_float(p, "Length 2 value", name)                # half the length, mm
    return Vec3(0, 0, id == 1 ? -half : half)
end

# ---------------------------------------------------------------------------------------
# Text scanning
# ---------------------------------------------------------------------------------------

function _vrw_kv(line::AbstractString)
    i = findfirst('=', line)
    i === nothing && return nothing
    return strip(line[1:prevind(line, i)]), strip(line[nextind(line, i):end])
end

# A numeric parameter of VisRad object `name`. Without `default` the key is required: a
# missing, empty, or malformed value throws an error with the key and object names. With
# `default`, a missing or empty value is replaced by it; a malformed one still throws.
function _vrw_float(d, k, name)
    v = strip(get(d, k, ""))
    isempty(v) && throw(ArgumentError("VisRad object $name: no value for \"$k\""))
    x = tryparse(Float64, v)
    x === nothing && throw(ArgumentError("VisRad object $name: \"$k\" = \"$v\" is not a number"))
    return x
end
_vrw_float(d, k, name, default) =
    isempty(strip(get(d, k, ""))) ? Float64(default) : _vrw_float(d, k, name)
function _vrw_int(d, k, name, default...)
    x = _vrw_float(d, k, name, default...)
    isinteger(x) || throw(ArgumentError("VisRad object $name: \"$k\" = $x is not an integer"))
    return Int(x)
end

# Extracts N from "... # table times = N ...".
function _vrw_table_count(line)
    m = match(r"#\s*table\s+times\s*=\s*(\d+)", line)
    return m === nothing ? 0 : parse(Int, m[1])
end

function _vrw_find(lines, pat, from = 1, to = length(lines))
    for i in from:to
        startswith(lines[i], pat) && return i
    end
    return nothing
end

# ---------------------------------------------------------------------------------------
# Target components
# ---------------------------------------------------------------------------------------

# VisRad's orientation angles (VR/grid/specifying_orient_angles.html) define a rotation
# about z by the Rotation angle, then about the original y by the Polar angle, then about
# the original z by the Azimuthal angle. The workspace stores "Tilt angle",
# "Rotation angle" and "Spin angle"; reading them as Polar, Azimuthal and Rotation, and
# the right-hand sense, are an *assumption* (the workspaces seen have only a 90° tilt).
# The rotation is `euler_rotation(tilt, rot, spin)` (src/frames.jl).

# Position (cm, degrees) converted to mm. The coordinates are Cartesian (0), cylindrical
# (1, with r, z and φ as in the summary table, an *assumption*) or spherical (2, with r,
# θ and φ).
function _vrw_point(geom::Integer, p1, p2, p3)
    v = geom == 0 ? Vec3(p1, p2, p3) :
        geom == 1 ? Vec3(p1 * cosd(p3), p1 * sind(p3), p2) :
        geom == 2 ? p1 * port_vector(p2, p3) :
        throw(ArgumentError("unknown VisRad coordinate geometry $geom"))
    return 10 * v
end

# Parses a raw object block into (params, nodes, faces).
function _vrw_object_block(lines, i, stop)
    params = Dict{String,String}()
    nodes = Vec3[]
    faces = Vector{Vector{Int}}()
    nv = ns = 0
    while i <= stop
        l = lines[i]
        if startswith(l, "End Parameters for Object")
            return params, nodes, faces, i
        elseif startswith(l, "Time-Dependent")
            n = _vrw_table_count(l)
            n > 0 && (params[strip(split(l, " for ")[1])] = join(lines[i+1:i+n], '\n'))
            i += n
        elseif startswith(l, "Node positions:")
            sizehint!(nodes, nv)
            for k in 1:nv
                f = split(lines[i+k])
                push!(nodes, Vec3(parse(Float64, f[2]), parse(Float64, f[3]), parse(Float64, f[4])))
            end
            i += nv
        elseif startswith(l, "Surface element connectivity:")
            sizehint!(faces, ns)
            for k in 1:ns
                f = split(lines[i+k])
                vs = Int[]
                for s in @view f[2:end]
                    v = parse(Int, s)
                    v < 0 && break
                    push!(vs, v + 1)                 # 0-based in the file
                end
                push!(faces, vs)
            end
            i += ns
        else
            kv = _vrw_kv(l)
            if kv !== nothing
                k, v = kv
                params[k] = v
                k == "Number of vertices" && (nv = parse(Int, v))
                k == "Number of surfaces" && (ns = parse(Int, v))
            end
        end
        i += 1
    end
    throw(ArgumentError("unterminated object block (truncated file?)"))
end

# The directory tree is stored as "Number of target components = n", n names,
# "Number of child folders = m", then m × (folder name, subtree).
function _vrw_folders!(out, lines, i, path)
    n = parse(Int, last(_vrw_kv(lines[i])))
    for k in 1:n
        out[strip(lines[i+k])] = path
    end
    i += n + 1
    m = parse(Int, last(_vrw_kv(lines[i])))
    i += 1
    for _ in 1:m
        name = strip(lines[i])
        i = _vrw_folders!(out, lines, i + 1, isempty(path) ? name : path * "/" * name)
    end
    return i
end

function _vrw_flip(m::Mesh)
    Mesh(m.vertices, [(a, c, b) for (a, b, c) in m.triangles], m.patches)
end

# Primitive surfaces in the object frame (mm), as Briareus components.
# The grid conventions are inferred from the VisRad element counts in the power-source
# table of the primitive workspace. A rectangle with 10 × 10 mesh points has 81 elements,
# and a cylindrical hohlraum with mesh points (11, 12, 4) has 216: 10 × 12 wall,
# 2 × 3 × 12 end-cap and 2 × 12 laser-entrance-hole elements. Periodic azimuths count
# elements, and other directions count nodes. With `h` (mm) the grid is instead
# Briareus's grid for elements of about that size (`hohlraum_counts`, `capsule_counts`),
# and VisRad's counts are ignored.
function _vrw_primitive(kind, name, p, mat; h = nothing)
    L(k) = 10 * _vrw_float(p, "Length $k value", name)
    N(k) = _vrw_int(p, "Number of mesh pts $k", name)
    h === nothing || h > 0 || throw(ArgumentError("VisRad object $name: the element size must be positive"))
    cells(len) = max(1, ceil(Int, len / h))
    flip = _vrw_int(p, "Normals in/out", name, 0) != 0
    _vrw_int(p, "Use non-zero wall thickness", name, 0) != 0 &&
        @warn "VisRad object $name has a wall thickness; Briareus models its outer surface only"
    if kind === :rectangle
        # Length 1 × Length 2 (x × y) centered in the object's x-y plane, normal +z
        m = h === nothing ? rectangle_mesh(L(1), L(2); nu = max(1, N(1) - 1), nv = max(1, N(2) - 1)) :
            rectangle_mesh(L(1), L(2); nu = cells(L(1)), nv = cells(L(2)))
        return [Component(name, flip ? _vrw_flip(m) : m, mat)]
    elseif kind === :sphere
        # Length 1 = radius; Lengths 2–5 = angular limits (full sphere only)
        Ls = Tuple(_vrw_float(p, "Length $k value", name) for k in 2:5)
        Ls == (0.0, 360.0, 0.0, 180.0) ||
            throw(ArgumentError("VisRad sphere $name: partial spheres are not supported"))
        nt, np = h === nothing ? (max(2, N(1) - 1), max(3, N(2))) : values(capsule_counts(L(1), h))
        m = sphere_mesh(L(1); ntheta = nt, nphi = np, outward = !flip)
        return [Component(name, m, mat; surface = SphereSurface(L(1)))]
    elseif kind === :cylindrical_hohlraum
        # Length 1 = radius, Length 2 = length, Length 3 = LEH radius; mesh points 1 =
        # axial nodes, 2 = azimuthal elements, 3 = radial nodes on each end cap. VisRad
        # hohlraum normals point in by default. Each LEH is one ring of elements.
        R, H, r = L(1), L(2), L(3)
        # VisRad's grid has one ring of LEH elements. Briareus's grid follows `hohlraum`:
        # the LEH rings are about h wide and take the azimuthal count of the wall, so they
        # match the inner edges of the caps at every vertex.
        nz, nphi, nr, nr_leh, nphi_leh = if h === nothing
            max(1, N(1) - 1), max(3, N(2)), max(1, N(3) - 1), 1, max(3, N(2))
        else
            c = hohlraum_counts(; length = H, radius = R, leh_radius = min(r, R), h)
            c.nz, c.nphi, c.nr_cap, c.nr_leh, c.nphi
        end
        z = H / 2
        cyl = CylinderSurface(R)
        nm(s) = Symbol(name, "_", s)
        comps = Component[Component(nm(:wall), cylinder_mesh(R, -z, z; nz, nphi, inward = !flip), mat;
                                    surface = cyl)]
        if r < R
            push!(comps, Component(nm(:cap_top), annulus_mesh(r, R, z; nr, nphi, up = flip), mat;
                                   surface = DiskSurface(center = (0, 0, z))))
            push!(comps, Component(nm(:cap_bottom), annulus_mesh(r, R, -z; nr, nphi, up = !flip), mat;
                                   surface = DiskSurface(center = (0, 0, -z))))
        end
        if r > 0
            push!(comps, aperture(nm(:leh_top), disk_mesh(min(r, R), z; nr = nr_leh, nphi = nphi_leh, up = false);
                                  surface = DiskSurface(center = (0, 0, z))))
            push!(comps, aperture(nm(:leh_bottom), disk_mesh(min(r, R), -z; nr = nr_leh, nphi = nphi_leh, up = true);
                                  surface = DiskSurface(center = (0, 0, -z))))
        end
        return comps
    elseif kind === :cylinder
        # Length 1 = radius, Length 2 = length, and Lengths 3 and 4 = the azimuthal limits
        # in degrees (*assumption*). Mesh points 1 = axial nodes, and mesh points 2 =
        # azimuthal elements of a full turn or azimuthal nodes of a section. The normals
        # point outward by default.
        R, H = L(1), L(2)
        a, b = _vrw_float(p, "Length 3 value", name), _vrw_float(p, "Length 4 value", name)
        0 < b - a <= 360 || throw(ArgumentError("VisRad cylinder $name: the azimuthal limits $a and $b degrees are not usable"))
        full = b - a == 360
        arc = R * deg2rad(b - a)
        nz = h === nothing ? max(1, N(1) - 1) : cells(H)
        nphi = h === nothing ? (full ? max(3, N(2)) : max(1, N(2) - 1)) : max(full ? 8 : 1, cells(arc))
        m = cylinder_mesh(R, -H / 2, H / 2; nz, nphi, inward = flip, phi0 = deg2rad(a), span = deg2rad(b - a))
        return [Component(name, m, mat; surface = CylinderSurface(R))]
    elseif kind === :disk
        # Length 1 = outer radius and Length 2 = inner radius (*assumption*), in the
        # object's x-y plane with the normal along +z (VR/grid/specifying_orient_angles.html).
        # Mesh points 1 = radial nodes, and mesh points 2 = azimuthal elements.
        R, r = L(1), L(2)
        (_vrw_float(p, "Length 3 value", name), _vrw_float(p, "Length 4 value", name)) == (0.0, 360.0) ||
            throw(ArgumentError("VisRad disk $name: partial disks are not supported"))
        0 <= r < R || throw(ArgumentError("VisRad disk $name: the inner radius $r mm is not below the outer radius $R mm"))
        nr = h === nothing ? max(1, N(1) - 1) : cells(R - r)
        nphi = h === nothing ? max(3, N(2)) : max(8, cells(2π * R))
        m = annulus_mesh(r, R, 0.0; nr, nphi, up = !flip)
        return [Component(name, m, mat; surface = DiskSurface())]
    end
    return Component[]
end

function _vrw_objects(lines, a, b)
    blocks = []
    i = a
    while (j = _vrw_find(lines, "Begin Parameters for Object", i, b)) !== nothing
        name = String(strip(last(_vrw_kv(lines[j]))))
        params, nodes, faces, i = _vrw_object_block(lines, j + 1, b)
        push!(blocks, (; name, params, nodes, faces))
    end
    folders = Dict{String,String}()
    d = findnext(l -> occursin("Begin Target Component Directory Structure", l), lines, a)
    if d !== nothing
        k = findnext(l -> occursin("Number of target components", l), lines, d)
        k === nothing || _vrw_folders!(folders, lines, k, "")
    end
    return _vrw_build_objects(blocks, folders)
end

# `VisRadObject`s from parsed object blocks and the folder path of each object. A block
# is a named tuple `(; name, params, nodes, faces)`. Its nodes are in cm in the object
# frame, its faces are 1-based vertex lists, and its `params` are keyed as in the text
# format. The text and JSON readers share this function.
function _vrw_build_objects(blocks, folders)
    byname = Dict(blk.name => blk for blk in blocks)
    frames = Dict{String,Tuple{SMatrix{3,3,Float64,9},Vec3}}()
    function frame(name, depth = 0)
        haskey(frames, name) && return frames[name]
        depth > length(blocks) && throw(ArgumentError("cyclic VisRad reference frames at $name"))
        p = byname[name].params
        offset = _vrw_key_offset(p, name)
        ref = get(p, "Reference coord. system name", "Target Chamber")
        R0, t0 = _vrw_frame_of(ref, n -> haskey(byname, n) ? frame(n, depth + 1) : nothing)
        x = _vrw_point(_vrw_int(p, "Coord. sys. geometry type", name), _vrw_float(p, "Position 1", name),
                       _vrw_float(p, "Position 2", name), _vrw_float(p, "Position 3", name))
        R = euler_rotation(_vrw_float(p, "Tilt angle", name), _vrw_float(p, "Rotation angle", name),
                           _vrw_float(p, "Spin angle", name))
        return frames[name] = (R0 * R, R0 * (x + R * offset) + t0)
    end
    objs = VisRadObject[]
    for blk in blocks
        p = blk.params
        type = _vrw_int(p, "Object type", blk.name, -1)
        kind = get(_VRW_KINDS, type, :other)
        placed = try
            frame(blk.name)
        catch err
            err isa ArgumentError || rethrow()
            # An object that VisRad leaves out of its calculations, such as a line-of-sight
            # marker in a diagnostic port frame, is skipped when its placement is not read.
            (_vrw_int(p, "Include in radiosity calc.", blk.name, 0) != 0 ||
             _vrw_int(p, "Include in dir laser dep calc.", blk.name, 0) != 0) && rethrow()
            @warn "VisRad object $(blk.name) is not imported: $(err.msg)"
            continue
        end
        R, t = placed
        mesh = nothing
        if kind === :mesh
            # The nodes are in the object frame (cm), centered on its centroid. The
            # "Gen. mesh object origin", equal to -Position, maps them back to the frame
            # of the CAD file and is not needed for this conversion.
            vs = [R * (10 * v) + t for v in blk.nodes]
            tris = NTuple{3,Int}[]
            patches = UnitRange{Int}[]
            for f in blk.faces
                length(f) >= 3 || continue
                t0 = length(tris) + 1
                for k in 2:length(f)-1
                    push!(tris, (f[1], f[k], f[k+1]))
                end
                push!(patches, t0:length(tris))
            end
            mesh, dropped = _drop_duplicate_patches(Mesh(vs, tris, patches))
            dropped > 0 && @warn "VisRad object $(blk.name): $dropped duplicate faces removed"
            _vrw_int(p, "Normals in/out", blk.name, 0) != 0 && (mesh = _vrw_flip(mesh))
        end
        for (key, what) in (("Albedo model ID", "albedo"), ("Xray conv. effic. model ID", "x-ray conversion"),
                            ("Laser reflectivity model ID", "laser reflectivity"))
            _vrw_int(p, key, blk.name, 0) != 0 && @warn "VisRad object $(blk.name): time-dependent $what is not imported; using its constant value"
        end
        push!(objs, VisRadObject(blk.name, type, kind, get(folders, blk.name, ""), p, R, t, mesh,
                                 _vrw_float(p, "Albedo value", blk.name), _vrw_float(p, "Xray conv. effic. value", blk.name),
                                 _vrw_float(p, "Laser reflectivity value", blk.name),
                                 _vrw_int(p, "Include in radiosity calc.", blk.name) != 0,
                                 _vrw_int(p, "Include in dir laser dep calc.", blk.name) != 0,
                                 _vrw_int(p, "Object visibility", blk.name, 1) != 0,
                                 (_vrw_float(p, "Red value", blk.name, 0.7), _vrw_float(p, "Green value", blk.name, 0.7),
                                  _vrw_float(p, "Blue value", blk.name, 0.7))))
    end
    return objs
end

# The frame (rotation, origin in mm) of a reference coordinate system: the chamber, a
# component, or a chamber port. VisRad names a port "P θ - φ" (degrees, padded with
# spaces, as "P  90 -  78"). A port frame has its origin at TCC, z toward the port, and x
# along the port's θ̂ (VR/grid/set_object_position.html), which is `euler_rotation(θ, φ, 0)`.
function _vrw_frame_of(ref::AbstractString, lookup)
    r = strip(ref)
    (isempty(r) || lowercase(r) in ("target chamber", "tcc")) && return (SMatrix{3,3,Float64}(I), zero(Vec3))
    f = lookup(r)
    f === nothing || return f
    m = match(r"^P\s*([0-9.]+)\s*-\s*([0-9.]+)$", r)
    θ, φ = m === nothing ? (nothing, nothing) : (tryparse(Float64, m[1]), tryparse(Float64, m[2]))
    (θ === nothing || φ === nothing) &&
        throw(ArgumentError("unknown VisRad reference coordinate system \"$r\" " *
                            "(target mounts and custom diagnostic ports are not supported)"))
    return (euler_rotation(θ, φ, 0.0), zero(Vec3))
end

# ---------------------------------------------------------------------------------------
# Laser beams
# ---------------------------------------------------------------------------------------

# Columns of the per-beam row (laser-beam data formats 22 and 23), named from the
# header of the file. "rot_id" is blank in both files, leaving 52 tokens of 53.
const _VRW_BEAM_COLUMNS = (:port, :theta, :phi, :port_radius, :custom, :cone_min, :cone_max,
    :fnumber, :red, :green, :blue, :transparency, :method, :port_distance, :geometry,
    :p1, :p2, :p3, :focus, :rg_model, :on_blue, :on_green, :on_red, :vis_blue, :vis_green,
    :vis_red, :mode_blue, :mode_green, :mode_red, :power_blue, :power_green, :power_red,
    :random_mult, :energy_norm, :energy, :use_mult_blue, :use_mult_green, :use_mult_red,
    :mult_blue, :mult_green, :mult_red, :profile, :size_model, :major, :elliptical, :minor,
    :rotation, :rot_model, :rot_id, :order, :envelope_ratio, :lens_ratio, :dpr)

function _vrw_beam_row(line)
    f = split(line)
    n = length(_VRW_BEAM_COLUMNS)
    length(f) == n - 1 && insert!(f, findfirst(==(:rot_id), _VRW_BEAM_COLUMNS), "")
    length(f) == n || throw(ArgumentError("VisRad beam row has $(length(f)) fields, expected $n: $line"))
    vals = [k === :rot_id ? String(s) : parse(Float64, s) for (k, s) in zip(_VRW_BEAM_COLUMNS, f)]
    return NamedTuple{_VRW_BEAM_COLUMNS}(Tuple(vals))
end

# The built-in phase plate with these radii (µm) and exponent, if any. The workspace
# stores a profile-model number with the tabulated numbers of the plate copied into the
# row, so the numbers identify the plate and with it the intensity level the radii refer
# to.
function _vrw_plate_name(major, minor, order)
    for (k, v) in VISRAD_PHASE_PLATES
        isapprox(v.major, major; rtol = 1e-6) && isapprox(v.minor, minor; rtol = 1e-6) &&
            isapprox(v.order, order; rtol = 1e-6) && return k
    end
    return ""
end

function _vrw_beams(lines, a, b)
    clusters = String[]
    c = _vrw_find(lines, "Cluster Names:", a, b)
    if c !== nothing
        k = c + 1
        while k <= b && !isempty(strip(lines[k]))
            push!(clusters, strip(lines[k]))
            k += 1
        end
    end
    useran = false
    for l in @view lines[a:something(c, b)]
        kv = _vrw_kv(l)
        kv !== nothing && kv[1] == "use random beam pwr mult" && (useran = kv[2] != "0")
    end
    rows = NamedTuple[]
    i = a
    while (j = _vrw_find(lines, "Laser Beam Name", i, b)) !== nothing
        name = String(strip(last(_vrw_kv(lines[j]))))
        cluster = String(strip(last(_vrw_kv(lines[j+1]))))
        row = _vrw_beam_row(lines[j+2])
        k = j + 3
        info = Dict{String,String}()
        tables = Dict{String,Vector{String}}()
        while k <= b && !startswith(lines[k], "Laser Beam Name") && !startswith(lines[k], "[End")
            l = lines[k]
            m = match(r"^(Ref\. Coord\. Sys\.|D toward Port ID|Pulse Shape Name):\s*(.*)$", l)
            m === nothing || (info[m[1]] = strip(m[2]))
            if occursin("table values:", l)
                n = _vrw_table_count(l)
                tables[strip(split(l, ":")[1])] = lines[k+1:k+n]
                k += n
            end
            k += 1
        end
        push!(rows, merge((; name, cluster, ref = get(info, "Ref. Coord. Sys.", "Target Chamber"),
                           port_id = get(info, "D toward Port ID", ""),
                           pulse = get(info, "Pulse Shape Name", ""), tables, random_used = useran), row))
        i = k
    end
    return clusters, rows
end

# Fraction of the power column that is in the blue (3ω) cone. VisRad's red/green power
# models (VR/power_sources/set_laser_beam_energetics.html) are numbered in the order of
# the dialog: 0 None, 1 Absolute Power (TW), 2 Fraction of Total Beam Power, 3 Relative
# to Blue Cone Power. Only under model 2 is the power column the total, and the blue cone
# then carries 1 - f_G - f_R of it; the fractions apply whether or not those cones are
# on.
# The numbering and on/off rule were measured on the foil workspace, where four 1 TW
# beams with f_G = f_R = 0.05 (green off) deposit 3.60 TW.
_vrw_blue_fraction(r) = round(Int, r.rg_model) == 2 ? 1 - r.power_green - r.power_red : 1.0

# The power (TW) in the green (2ω) and red (1ω) cones of a raw beam row, 0 for a cone that
# is off. Under model 1 the color column is the power, under model 2 a fraction of the
# power column (the total) and under model 3 a fraction of the blue-cone power, which is
# then the power column. The color multiplier and beam random multiplier apply as
# they do to the blue cone.
function _vrw_unconverted_power(r)
    model = round(Int, r.rg_model)
    ref = model == 1 ? 1.0 : model in (2, 3) ? r.power_blue : 0.0
    rnd = r.random_used ? r.random_mult : 1.0
    green = r.on_green != 0 ? ref * r.power_green * (r.use_mult_green != 0 ? r.mult_green : 1.0) * rnd : 0.0
    red = r.on_red != 0 ? ref * r.power_red * (r.use_mult_red != 0 ? r.mult_red : 1.0) * rnd : 0.0
    return (; green, red)
end

# The ratio of the green (2ω) and red (1ω) power to the 3ω power of a raw beam row under the
# fraction models 2 and 3, whatever the beam's power: the power column and the random
# multiplier cancel. It is 0 for a cone that is off, and `nothing` under models 0 and 1,
# where the color power does not scale with the beam.
function _vrw_unconverted_ratio(r)
    round(Int, r.rg_model) in (2, 3) || return nothing
    blue = _vrw_blue_fraction(r) * (r.use_mult_blue != 0 ? r.mult_blue : 1.0)
    blue > 0 || return nothing
    green = r.on_green != 0 ? r.power_green * (r.use_mult_green != 0 ? r.mult_green : 1.0) / blue : 0.0
    red = r.on_red != 0 ? r.power_red * (r.use_mult_red != 0 ? r.mult_red : 1.0) / blue : 0.0
    return (; green, red)
end

"""
    visrad_unconverted(workspace) -> (; power = (; omega1, omega2), ratio = (; omega1, omega2),
                                        on = (; omega1, omega2))

The unconverted light of a VisRad workspace, per beam of `workspace.beams`: the `power`
(TW) in the red (1ω) and green (2ω) cone of each beam, and its `ratio` to the 3ω power of
the beam, which is what [`unconverted_deposition`](@ref) and
[`unconverted_history`](@ref) take as `ratio`. A cone that is off in VisRad has power 0.
`on` contains `true` for each beam whose red or green cone is on in VisRad, whatever its
power, so a beam that VisRad does not fire still shows which light it carries. A quad of
a template collects the beams of the file that it stands for, and its cone is on when any
of those beams has it on.

VisRad gives the red and green powers under one of four models per beam: none, an
absolute power (TW), a fraction of the total beam power (the rest is then in the 3ω
cone, as `read_visrad_workspace` imports it) or a fraction of the blue-cone power. The
color power multiplier and beam random multiplier are applied as for the blue cone. The
model numbering and the third model's blue fraction were measured on a workspace, and
the multiplier treatment is assumed. A beam without 3ω power, such as a drive beam that
the workspace leaves for the user to power, takes its ratio from the fractions of the
second and third models, which do not depend on the power. Under the absolute model, such
a beam gets ratio 0 and a warning, since a ratio cannot carry its power.
"""
function visrad_unconverted(ws::VisRadWorkspace)
    byname = Dict(_vr_key(r.name) => _vrw_unconverted_power(r) for r in ws.rows)
    fraction = Dict(_vr_key(r.name) => _vrw_unconverted_ratio(r) for r in ws.rows)
    lit = Dict(_vr_key(r.name) => (r.on_red != 0, r.on_green != 0) for r in ws.rows)
    members = any(b -> _is_nif_quad(b.name), ws.beams) ? _nif_quad_members() : nothing
    nb = length(ws.beams)
    p1, p2, q1, q2 = zeros(nb), zeros(nb), zeros(nb), zeros(nb)
    on1, on2, scaled = falses(nb), falses(nb), falses(nb)
    for (i, b) in enumerate(ws.beams)
        k = _vr_key(b.name)
        ks = haskey(byname, k) ? [k] :
             _is_nif_quad(b.name) ? [_vr_key(n) for n in members[b.name] if haskey(byname, _vr_key(n))] : String[]
        p1[i] = sum((byname[x].red for x in ks); init = 0.0)
        p2[i] = sum((byname[x].green for x in ks); init = 0.0)
        on1[i] = any(x -> lit[x][1], ks)
        on2[i] = any(x -> lit[x][2], ks)
        # the mean fraction ratio of the rows that have one, for a beam without 3ω power
        fs = [fraction[x] for x in ks if fraction[x] !== nothing]
        scaled[i] = !isempty(fs)
        q1[i] = sum((f.red for f in fs); init = 0.0) / max(length(fs), 1)
        q2[i] = sum((f.green for f in fs); init = 0.0) / max(length(fs), 1)
    end
    P = [b.power for b in ws.beams]
    dark = [b.name for (i, b) in enumerate(ws.beams) if P[i] <= 0 && !scaled[i] && (p1[i] > 0 || p2[i] > 0)]
    isempty(dark) ||
        @warn "unconverted light is on for beams without 3ω power; their ratio is 0" beams = dark
    ratio(p, q) = [P[i] > 0 ? p[i] / P[i] : q[i] for i in eachindex(p)]
    return (; power = (; omega1 = p1, omega2 = p2), ratio = (; omega1 = ratio(p1, q1), omega2 = ratio(p2, q2)),
            on = (; omega1 = Vector{Bool}(on1), omega2 = Vector{Bool}(on2)))
end

# Beam record (as `_vr_apply` takes it) from a raw row.
function _vrw_record(r, frame_of)
    method = round(Int, r.method)
    aim = if method == 0
        zero(Vec3)
    elseif method == 2
        # The beam table stores the angles of a cylindrical (r, z, φ) or spherical (r, θ, φ)
        # point in radians, while object positions store degrees.
        g = round(Int, r.geometry)
        q = g == 1 ? (r.p1, r.p2, rad2deg(r.p3)) : g == 2 ? (r.p1, rad2deg(r.p2), rad2deg(r.p3)) :
            (r.p1, r.p2, r.p3)
        R, t = _vrw_frame_of(r.ref, frame_of)
        R * _vrw_point(g, q...) + t
    else
        throw(ArgumentError("beam $(r.name): pointing toward a diagnostic port (method $method) is not supported"))
    end
    on = r.on_blue != 0
    r.mode_blue != 0 && @warn "beam $(r.name): time-dependent power is not imported; using the constant power column"
    r.energy_norm != 0 && @warn "beam $(r.name): power is normalized to an energy in VisRad; using the power column"
    r.dpr != 0 && @warn "DPR is on for beam $(r.name); Briareus does not model DPR"
    P = r.power_blue * _vrw_blue_fraction(r) * (r.use_mult_blue != 0 ? r.mult_blue : 1.0) *
        (r.random_used ? r.random_mult : 1.0)
    minor = r.elliptical != 0 ? r.minor : r.major
    plate = _vrw_plate_name(r.major, minor, r.order)
    spot = (model = plate, major = r.major, minor = minor, rot = r.rotation, order = r.order, level = nothing)
    return (name = r.name, on = on, theta = r.theta, phi = r.phi, aim = aim, defocus = 10 * r.focus,
            power = on ? P : 0.0, spot = spot)
end

# ---------------------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------------------

# Whether `path` is a JSON workspace: its first non-blank character is `{`.
function _vrw_is_json(path::AbstractString)
    open(path) do io
        while !eof(io)
            c = read(io, Char)
            c in ('﻿', ' ', '\t', '\r', '\n') && continue
            return c == '{'
        end
        return false
    end
end

"""
    read_visrad_workspace(path; template = nothing, absent = :off, spot_definition = :auto,
                          rotation_sense = :beam, angle_tol = 0.05) -> VisRadWorkspace

Read a VisRad workspace (`.vrw`) with its target components, including CAD imported as
generalized meshes, and its laser beams. Both of VisRad's formats are read: the text
format of VisRad 20–21 ("Workspace Format ID = 11") and the JSON format VisRad 21 writes
when it saves a computed workspace ("Workspace Format ID": 1001). The two formats contain
the same objects, meshes, beam rows and beams, except that the JSON file stores the beam
port angles and f-numbers to full precision (the text table rounds them to 3 decimals) and
colors to 6 digits. Lengths are converted from cm to mm; every object and beam frame is
resolved to the target-chamber frame. Build a Briareus target from the components with
`visrad_target`.

**Components** become `VisRadObject`s. CAD meshes keep VisRad's surface elements as
patches (one per triangle). Spheres, cylinders, disks, rectangles, and cylindrical
hohlraums are meshed on VisRad's grid when converted by `visrad_target`. Objects are placed by VisRad's
orientation angles and position (`VR/grid/specifying_orient_angles.html`), relative to the
chamber or to another component. The parameters that set the geometry and material of
an object (its position, coordinate type and orientation angles, the lengths and mesh
counts its primitive uses, the albedo, conversion and reflectivity values, and the
radiosity and laser-deposition flags) are required: a missing or malformed one throws
an `ArgumentError` with the key and object names. Flags that only modify (normals
flipped, wall thickness, time-dependent models, the key-point reference) default to 0,
visibility to on and the color to gray; a malformed value of any key throws.

Objects and beam aim points can also be placed in the frame of a chamber port, which
VisRad names "P θ - φ". That frame has its origin at TCC, its z axis toward the port, and
its x axis along the port's polar direction θ̂ (`VR/grid/set_object_position.html`).

**Beams.** Port angles and f-number come from the file. Pointing at TCC or at a point in
the chamber frame, a component frame, or a port frame is supported. The point becomes the
aim and the focus offset (cm) becomes the defocus (mm), as in `read_visrad_summary`. Power is
the 3ω (blue cone) power in TW for beams with 3ω on, and 0 otherwise. It is the power
column times the beam power multiplier when enabled and, under VisRad's "Fraction of Total
Beam Power" red/green model, where that column is the total, also times ``1 - f_G - f_R``.
Spots are VisRad's super-Gaussian radii (µm), exponent and minor-axis rotation, converted
as in `read_visrad_summary`. Radii that match a built-in phase plate
(`VISRAD_PHASE_PLATES`) are taken at the level of that plate (HWHM for NIF CPPs) and other
radii at `spot_definition` (`:auto` = 1/e). The rotation of a NIF beam is relative to the
horizontal of its quad; the quad comes from the template or, without one, from the beam
name. A beam with a NIF beam name that is read without a template has the square
aperture of [`nif_beams`](@ref). Unconverted light, time-dependent powers, energy normalization and DPR are warned
about and not imported.

With a `template` (e.g. `nif_beams()`), the pointing, power and spots in the file are
applied to the template beams by name, and their other properties (halo, wavelength,
quad, group) are kept; port angles are checked to `angle_tol` degrees and `absent`
handles template beams missing from the file, as in `read_visrad_summary`. Without one,
beams are built from the file, grouped by VisRad cluster.
"""
function read_visrad_workspace(path::AbstractString; template = nothing, absent::_Name = :off,
                               spot_definition = :auto, rotation_sense::_Name = :beam,
                               angle_tol = 0.05)
    absent, spot_definition, rotation_sense = _sym(absent), _sym(spot_definition), _sym(rotation_sense)
    _vr_sense(rotation_sense)
    if _vrw_is_json(path)
        version, objects, clusters, rows = _vrj_workspace(_vrj_parse(path), path)
    else
        lines = _vr_lines(path)
        occursin("Workspace Format ID", first(lines)) ||
            throw(ArgumentError("$path is not a VisRad workspace (first line: \"$(first(lines))\")"))
        vi = findfirst(l -> occursin("VisRad Version", l), lines)
        version = vi === nothing ? "" : String(strip(replace(lines[vi], r".*VisRad Version_?" => "")))
        section(name) = (a = _vrw_find(lines, "[" * name * "]"); a === nothing ? nothing :
                         (a, something(_vrw_find(lines, "[End " * name * "]", a), length(lines))))
        ts = section("Target Component Data")
        objects = ts === nothing ? VisRadObject[] : _vrw_objects(lines, ts...)
        ls = section("Laser Beam Data")
        clusters, rows = ls === nothing ? (String[], NamedTuple[]) : _vrw_beams(lines, ls...)
    end
    frames = Dict(o.name => (o.rotation, o.position) for o in objects)
    frame_of = n -> get(frames, n, nothing)
    recs = Dict{String,Any}()
    order = String[]
    for r in rows
        k = _vr_key(r.name)
        recs[k] = _vrw_record(r, frame_of)
        push!(order, k)
    end
    beams = if template === nothing
        out = Beam[]
        for (k, r) in zip(order, rows)
            rec = recs[k]
            sp = _vr_spot(rec.spot, nothing, spot_definition, rotation_sense)
            push!(out, _vr_quad_framed(Beam(r.name; theta = r.theta, phi = r.phi, power = rec.power,
                                            aim = rec.aim, defocus = rec.defocus, spot = sp,
                                            fnumber = r.fnumber, group = Symbol(r.cluster))))
        end
        identity.(out)
    else
        _vr_apply(template, recs, absent; angle_tol, spot_definition, sense = rotation_sense)
    end
    return VisRadWorkspace(String(path), version, objects, collect(Beam{Float64}, beams), clusters, rows)
end

"""
    visrad_profile(workspace) -> VisRadProfile

VisRad's beam model with the envelope ratio from the workspace for each beam (by name;
VisRad's default ratio differs by phase plate, 1.27–1.54 for the NIF plates). Pass it to
`DepositionOperator(target, beams; profile)`, or to a `Scenario` through
`deposition_kw = (; profile)`.
"""
visrad_profile(ws::VisRadWorkspace) =
    isempty(ws.rows) ? VisRadProfile() :
    VisRadProfile(; envelope = Dict(r.name => r.envelope_ratio for r in ws.rows))

"""
    visrad_component(object; material = nothing, two_sided = false, orient = false,
                     toward = (0, 0, 0), coarsen = nothing, remesh = nothing,
                     fit = remesh !== nothing, primitive_h = nothing) -> Vector{Component}

Briareus components for one `VisRadObject`, in the chamber frame (mm). The material
defaults to the albedo and x-ray conversion efficiency of the object. A CAD mesh becomes
one component radiating from the front of VisRad's surface elements (counterclockwise
winding, *assumption*), or from both sides when `two_sided`. VisRad does not let users
edit the normals of imported CAD (`VR/grid/import_export_cad_files.html`), and tessellated
CAD often faces the wrong way: in the NIF workspace this reader was built from, the
inner hohlraum wall faces away from the cavity. `orient = true` repairs the winding with
`orient_mesh`, so that it is consistent across shared edges, closed solids face out of
their material and open sheets face the point `toward` (mm, chamber frame; by default the
target chamber center). With `two_sided = true` the surfaces instead radiate from both
sides, and thin shells are then modeled as two radiating sides. CAD needs fewer, compact
elements before view factors: `remesh` (mm) divides the surface into near-planar elements
of about that size whatever the facet shapes (`remesh_mesh`; long slivers are cut), while
`coarsen` (mm) only merges whole near-coplanar facets up to that size (`coarsen_mesh`;
slivers longer than the size stay). `fit` is on by default with `remesh`, or is a named
tuple of `curved_components` and `fit_surfaces` keywords. It then splits a remeshed CAD
part into its cylinders, cones and spheres and the rest (`curved_components`). Each curved
piece is given its exact surface fitted to the CAD facets, and curved faces of under 10⁻³ of
the part area stay flat unless `minfraction = 0`. The radiation model then integrates on
the curved walls as it does for a primitive hohlraum. The pieces, `<name>/cyl1`, …,
`<name>/rest`, keep the object name as their `part`, which the name-taking functions and
reports use (see `cad_target`); `fit = false` keeps one flat component.

A rectangle becomes one component (normal +z before orientation) and a sphere one with a
`SphereSurface`. A cylinder becomes one component with a `CylinderSurface` about the
object's z axis, between its azimuthal limits, and a disk or annulus becomes one with a
`DiskSurface`. A cylindrical hohlraum becomes five components, `<name>_wall`,
`_cap_top`, `_cap_bottom` and the apertures `_leh_top` and `_leh_bottom`, with the curved
surfaces `hohlraum` uses. All are meshed on VisRad's grid (`Number of mesh pts`, which
reproduces VisRad's element table), or with `primitive_h` (mm) on Briareus's grid for
elements of about that size (`hohlraum_counts`, `capsule_counts`), e.g. to resolve a
spot on a foil that VisRad meshes coarsely. No components are made for other object
types, and a warning is issued.
"""
function visrad_component(o::VisRadObject; material = nothing, two_sided::Bool = false,
                          orient::Bool = false, toward = (0.0, 0.0, 0.0), coarsen = nothing,
                          remesh = nothing, fit = nothing, primitive_h = nothing)
    _check_coarsen_remesh(coarsen, remesh)
    mat = material === nothing ? Material(Symbol(o.name); albedo = o.albedo, conversion = o.conversion) :
          material
    o.reflectivity > 0 && @warn "VisRad object $(o.name) reflects laser light ($(o.reflectivity)); Briareus absorbs it all"
    if o.kind === :mesh
        facets = orient ? orient_mesh(o.mesh; toward) : o.mesh
        mesh = coarsen === nothing ? facets : coarsen_mesh(facets; size = coarsen)
        remesh === nothing || (mesh = remesh_mesh(mesh; size = remesh))
        c = Component(o.name, mesh, mat; two_sided)
        fit === nothing && (fit = remesh !== nothing)
        fit === false && return [c]
        # The surfaces are fitted on the CAD facets, whose vertices lie on them.
        return curved_components(c; reference = mesh === facets ? nothing : facets,
                                 (fit === true ? (;) : fit)...)
    end
    cs = _vrw_primitive(o.kind, o.name, o.params, mat; h = primitive_h)
    cs = [c.kind === :surface && two_sided ? Component(c.name, c.mesh, c.material; two_sided, surface = c.surface, c.part) : c
          for c in cs]
    isempty(cs) && (@warn "VisRad object $(o.name) (type $(o.type)) is not supported; skipped"; return cs)
    return [transform(c, o.rotation, o.position) for c in cs]
end

"""
    visrad_target(workspace; select = o -> o.radiosity || o.laser, materials = Dict(),
                  two_sided = false, orient = false, toward = (0, 0, 0),
                  coarsen = nothing, remesh = nothing, fit = remesh !== nothing,
                  inside = nothing, visibility = :sampled, closed = false,
                  apertures = false) -> Target

Target built from the components of a VisRad workspace (`read_visrad_workspace`) for which
`select(object)` is true — by default those that VisRad includes in its radiosity or
direct-laser calculation. `materials` maps object names (`String`s or `Symbol`s) to a
`Material` overriding the albedo and conversion efficiency in the file; a name that is not
an object of the workspace is an error. `two_sided` (a `Bool`, or a function of the
object) makes surfaces radiate from both sides; see `visrad_component` for why CAD meshes
often need it, and for `orient`, `toward`, `remesh`, `coarsen` and `fit`. These apply to
CAD meshes and give repaired windings, elements of about `remesh` or `coarsen` mm, and
exact cylinders, cones and spheres for the radiation model.

CAD meshes can hold hundreds of thousands of triangles, and each becomes a radiating
element. That is fine for ray tracing, as in deposition, clearance and imaging, but too
many for view factors; select the parts that matter for the radiation problem, e.g.
`select = o -> o.folder == "Hohlraum"` or by name, and remesh them. `inside`, a point (mm,
chamber frame) in the cavity, keeps only the elements that bound the free space around it,
as `enclosure` does with its defaults; `enclosure` called on the full target gives the
options and a per-component account of what was dropped. It needs consistent windings
(`orient = true`). The selection runs on the CAD facets as oriented. `remesh` or `coarsen`
then divides only the facets kept (much cheaper when most of the assembly lies outside the
cavity), and a second selection on the resulting elements drops those that average too
little flux. `fit` then applies to the elements kept and fits them on the kept facets. The
CAD meshes go through these steps in `cad_target`, which takes the other components as
they are (into the selection, but not remeshed or fitted); it does the same for CAD read
from STL files. `visibility` is the default `view_factors` visibility rule of the target.
It is `:sampled`, as for `cad_target`, because workspaces contain entrance-hole washers and
CAD with rims. `closed = true` declares the target a closed enclosure (balanced view
factors), as for `cad_target`; it applies only when apertures close every opening (see
[`open_fraction`](@ref)). With `inside`, `apertures = true` closes the cavity with
apertures fitted to its openings and removes the elements beyond them, as for
`cad_target` (see [`fit_apertures`](@ref)).

Two targets from the same workspace are usually built, one for a comparison with VisRad
and one for a radiation study. [`visrad_deposition`](@ref) maps VisRad's per-element
deposition only onto components on the VisRad elements, so it takes a target built
without `remesh`, `coarsen`, `fit` and `inside` (e.g. `visrad_target(ws)`, with the same
`select`). On that target a `DepositionOperator` reproduces VisRad's calculation per
element, and the view factors are computed on the remeshed, cut target. The same beams
are used for both, with one `DepositionOperator` per target.
"""
function visrad_target(ws::VisRadWorkspace; select = o -> o.radiosity || o.laser,
                       materials = Dict{String,Material}(), two_sided = false,
                       orient::Bool = false, toward = (0.0, 0.0, 0.0), coarsen = nothing,
                       remesh = nothing, fit = nothing, inside = nothing, visibility::_Name = :sampled,
                       closed::Bool = false, apertures::Bool = false)
    visibility = _sym(visibility)
    _check_coarsen_remesh(coarsen, remesh)
    # Object names may be `String`s or `Symbol`s; a name that is not an object of the
    # workspace is an error.
    materials = Dict{String,Material}(String(k) => v for (k, v) in materials)
    for k in keys(materials)
        any(o -> o.name == k, ws.objects) ||
            throw(ArgumentError("materials: the workspace has no object \"$k\" (objects: $(join(repr.(getfield.(ws.objects, :name)), ", ")))"))
    end
    parts = Union{Component,Pair{Symbol,Mesh}}[]
    mats = Dict{Symbol,Material}()        # of the CAD parts, for cad_target
    sides = Dict{Symbol,Bool}()
    miswound = Pair{String,Float64}[]     # CAD parts read one-sided with inconsistent windings
    for o in ws.objects
        select(o) || continue
        (o.radiosity && o.laser) || @warn "VisRad object $(o.name) is included in only one of VisRad's radiosity and laser calculations; Briareus uses it in both"
        ts = two_sided isa Bool ? two_sided : Bool(two_sided(o))
        material = get(materials, o.name, nothing)
        if o.kind === :mesh
            if !(orient || ts)
                f = _vrw_miswound(o)
                f > 0.1 && push!(miswound, o.name => f)
            end
            # The CAD part is built with the material and sidedness that VisRad gives it;
            # cad_target does the rest.
            c = only(visrad_component(o; material, two_sided = ts))
            push!(parts, c.name => c.mesh)
            mats[c.name], sides[c.name] = c.material, c.two_sided
        else
            append!(parts, visrad_component(o; material, two_sided = ts, orient, toward, coarsen, remesh, fit))
        end
    end
    isempty(parts) && throw(ArgumentError("no VisRad components selected"))
    isempty(miswound) ||
        @warn "$(length(miswound)) VisRad CAD meshes are wound inconsistently (share of each one's area against the rest of its surface: $(join(("$n $(round(100f; digits = 1))%" for (n, f) in miswound), ", "))). Read one-sided as stored, laser light lands on back sides there; pass `orient = true` (consistent windings, facing `toward`) or `two_sided = true`."
    return cad_target(parts; orient, toward, inside, remesh, coarsen, fit, material = mats, two_sided = sides,
                      visibility, closed, apertures)
end

# Share of the area of a CAD mesh that is wound against the rest of its surface, which is
# the share `orient_mesh` turns over without a reference point. Without one, each open
# surface is left in its majority winding, and closed solids are turned to face out of
# their material. The share is 0 for a consistent mesh. A mesh read one-sided as stored
# radiates and absorbs on the front of each triangle as the file winds it, and CAD
# windings are often inconsistent. In a NIF CAD workspace about half the area of the
# hohlraum parts is wound against the rest. The VisRad laser deposition does not depend
# on the winding (research notes, "VisRad JSON workspaces"), but Briareus then puts
# nearly all the laser power on back sides.
function _vrw_miswound(o::VisRadObject)
    m = o.mesh
    (m === nothing || isempty(m.triangles)) && return 0.0
    om = Base.CoreLogging.with_logger(Base.CoreLogging.NullLogger()) do
        orient_mesh(m; strict = false)
    end
    a = [norm(_tri_cross(triangle_vertices(m, k)...)) / 2 for k in eachindex(m.triangles)]
    return sum(a[k] for k in eachindex(a) if m.triangles[k] != om.triangles[k]; init = 0.0) / max(sum(a), eps())
end

# ---------------------------------------------------------------------------------------
# Power-source result tables
# ---------------------------------------------------------------------------------------

# Column names and units from the comment header of a power-source table. The first
# line names the columns. Its cells are separated by 2+ spaces, which also fixes where
# each column starts. Later lines add words or "(unit)" cells to the column that starts
# nearest them. For example, "Direct Laser" / "Pwr Source" / "(TW/cm2)" becomes
# :direct_laser_pwr_source with the unit "TW/cm2".
function _vrw_ps_columns(header, ncol)
    cells(l) = [(m.offset, String(m.match)) for m in eachmatch(r"\S+(?: \S+)*", l[2:end])]
    generic = ([Symbol("col", k) for k in 1:ncol], fill("", ncol))
    isempty(header) && return generic
    first_cells = cells(header[1])
    length(first_cells) == ncol || return generic
    starts = first.(first_cells)
    words = [[s] for (_, s) in first_cells]
    units = fill("", ncol)
    for l in header[2:end], (o, s) in cells(l)
        k = argmin(abs.(starts .- o))
        startswith(s, "(") && endswith(s, ")") ? (units[k] = s[2:end-1]) : push!(words[k], s)
    end
    names = Symbol[]
    for w in words
        s = replace(lowercase(join(w, " ")), "#" => "n ")
        s = strip(replace(s, r"[^a-z0-9]+" => "_"), '_')
        s = isempty(s) ? "col$(length(names) + 1)" : s
        push!(names, Symbol(s in String.(names) ? "$(s)_$(length(names) + 1)" : s))
    end
    return names, units
end

"""
    visrad_power_sources(workspace; stale = :error) -> (; time, units, tables)

VisRad's power-source results saved in a computed workspace (a `.vrw` path or a
`VisRadWorkspace`, re-read from its `path`), taken from the `[Power Source Data]` section
that VisRad writes after computing the power sources. Per object it lists one row per
surface element: index (0-based), direct laser power source (TW/cm², the laser power
absorbed per area averaged over the element), uniform source, albedo, x-ray conversion
efficiency, laser reflectivity, pre-reflection laser power, numbers of red and blue cones
hitting the element, and minimum overlap angles at 1ω and 3ω.

`tables` maps each object name to a `NamedTuple` of column vectors, named from the
section header (`:surface_index`, `:direct_laser_pwr_source`, `:uniform_source`,
`:albedo`, `:x_ray_conv_efficiency`, `:laser_reflectivity`, `:pre_reflect_laser_pwr`,
`:n_red_cones_hitting_surf`, `:n_blue_cones_hitting_surf`, `:min_angle_overlap_1w`,
`:min_angle_overlap_3w` in VisRad 20–21); integer columns are `Int`. `units` maps
column names to the header units (`"TW/cm2"`, `"deg"`, `""`), and `time` is the
simulation time (ns) the sources were computed for.

A workspace saved before computing, or changed since, shows "Power sources are not up to
date" and has no tables: that is an error, or `nothing` with `stale = :nothing`.
Tables of the same layout in other sections (beam capture and clearance data) are not
read. Map the direct laser source onto a Briareus target with `visrad_deposition`.

JSON workspaces (VisRad 21's format for a computed workspace) contain the same tables.
Their "Power source data" lists the objects in the order of the target components without
names, with values at full precision (the text table rounds the direct source to 5
decimals, 5 × 10⁻⁷ relative on a NIF wall).
"""
function visrad_power_sources(path::AbstractString; stale::_Name = :error)
    stale = _sym(stale)
    stale in (:error, :nothing) || throw(ArgumentError("stale must be :error or :nothing, not :$stale"))
    _vrw_is_json(path) && return _vrj_power_sources(_vrj_parse(path), path, stale)
    lines = _vr_lines(path)
    occursin("Workspace Format ID", first(lines)) ||
        throw(ArgumentError("$path is not a VisRad workspace (first line: \"$(first(lines))\")"))
    a = _vrw_find(lines, "[Power Source Data]")
    a === nothing && throw(ArgumentError("$path has no [Power Source Data] section"))
    b = something(_vrw_find(lines, "[End Power Source Data]", a), length(lines))
    re = r"Power sources are (not )?up to date for time\s*=\s*(\S+)"
    s = findfirst(l -> occursin(re, l), lines[a:b])
    s === nothing && throw(ArgumentError("$path: no up-to-date line in [Power Source Data]"))
    m = match(re, lines[a+s-1])
    if m[1] !== nothing
        stale === :nothing && return nothing
        throw(ArgumentError("$path: VisRad's power sources are not up to date (compute them in VisRad and save the workspace)"))
    end
    time = parse(Float64, m[2])
    tables = Dict{String,NamedTuple}()
    units = Dict{Symbol,String}()
    summary = r"^#\s*---\s*Power Source Summary for\s+(.*?)\s*$"
    i = a
    while (i = findnext(l -> occursin(summary, l), lines, i + 1)) !== nothing && i < b
        name = String(match(summary, lines[i])[1])
        j = findnext(l -> !startswith(l, "#"), lines, i + 1)          # first row
        (j === nothing || j > b) && throw(ArgumentError("$path: no rows for $name"))
        head = lines[i+1:j-1]
        k = findfirst(l -> occursin("Number of surfaces", l), head)
        k === nothing && throw(ArgumentError("$path: no surface count for $name"))
        n = parse(Int, strip(last(split(head[k], '='))))
        rows = [split(l) for l in lines[j:j+n-1]]
        (j + n - 1 < b && all(r -> !isempty(r) && !startswith(r[1], "#"), rows)) ||
            throw(ArgumentError("$path: $name lists fewer than its $n surfaces"))
        ncol = length(rows[1])
        all(r -> length(r) == ncol, rows) || throw(ArgumentError("$path: ragged rows for $name"))
        header = [l for l in head if occursin(r"^#\s*\S", l) && !occursin('=', l)]
        cols, us = _vrw_ps_columns(header, ncol)
        vals = map(1:ncol) do c
            ints = [tryparse(Int, r[c]) for r in rows]
            all(!isnothing, ints) ? Int.(ints) : [parse(Float64, r[c]) for r in rows]
        end
        vals[1] == 0:n-1 || throw(ArgumentError("$path: $name's rows are not surfaces 0, 1, …, $(n - 1)"))
        tables[name] = NamedTuple{Tuple(cols)}(Tuple(vals))
        for (c, u) in zip(cols, us)
            units[c] = u
        end
        i = j + n - 1
    end
    return (; time, units, tables)
end

visrad_power_sources(ws::VisRadWorkspace; kw...) = visrad_power_sources(ws.path; kw...)

# Briareus patch of each VisRad surface element (row) of the component of an object, or
# `nothing` when the order is not established. A CAD mesh has one patch per VisRad
# surface element, in file order, because the row order is the connectivity order. This
# was checked on the NIF workspaces, where Briareus's deposition matches VisRad's at
# every element. On a rectangle VisRad runs the local x fastest and `rectangle_mesh` the
# local y (measured on the foil workspace, research notes). The order on the other
# primitives is unknown.
function _vrw_row_patches(o::VisRadObject, n)
    o.kind === :mesh && return collect(1:n)
    if o.kind === :rectangle
        nu = max(1, _vrw_int(o.params, "Number of mesh pts 1", o.name, 0) - 1)
        nv = max(1, _vrw_int(o.params, "Number of mesh pts 2", o.name, 0) - 1)
        nu * nv == n || return nothing
        return [ix * nv + iy + 1 for r in 0:n-1 for (iy, ix) in (divrem(r, nu),)]
    end
    return nothing
end

"""
    visrad_deposition(workspace, target = visrad_target(workspace);
                      sources = visrad_power_sources(workspace)) -> Vector{Float64}

VisRad's absorbed laser power per element of `target` (TW), from the direct laser power
source of a computed workspace (`visrad_power_sources`). Each value is the source of a
VisRad surface element (TW/cm²) times its area. This is the convention of
`deposit(...).element`, so the VisRad and Briareus depositions on the same target compare
per element and per component (`sum(P[elements(target, :wall)])`).

`target` must hold the workspace objects as `visrad_target(workspace)` or
`visrad_component` build them, one component per object (named after it) on the
VisRad elements. Each component is checked against the elements of its object, and a
component remeshed, coarsened, fitted or cut to a cavity is refused. The target compared
with VisRad is therefore not the remeshed target of a radiation study (see
[`visrad_target`](@ref)): build both from the workspace, and compare depositions on this
one. Elements are matched as follows.

- A CAD mesh (generalized mesh) has one Briareus patch per VisRad surface element, in
  the connectivity order of the file. The order is that of VisRad. It is confirmed by
  Briareus's deposition matching VisRad's at every element (correlation 1.0000, 0.9% rms
  with `VisRadProfile`) on 2388 wall elements of a NIF workspace.
- On a rectangle on VisRad's grid, VisRad's elements run the local x fastest (measured
  on a foil workspace).
- On spheres, cylinders, disks, and cylindrical hohlraums, VisRad's element order is not
  established; only the counts are. An object of these kinds with any laser power is refused; leave it out
  of the target (`visrad_target(ws; select)`) to map the rest.

On a two-sided component the power is assigned to its front elements (VisRad's table has one
value per surface element). Objects with laser power but no component in `target` are
warned about; components without a VisRad table stay zero.
"""
function visrad_deposition(ws::VisRadWorkspace, t::Target = visrad_target(ws);
                           sources = visrad_power_sources(ws))
    P = zeros(nelements(t))
    objs = Dict(o.name => o for o in ws.objects)
    for (name, tbl) in sources.tables
        k = findfirst(c -> startswith(String(c), "direct_laser"), keys(tbl))
        k === nothing && throw(ArgumentError("$name: no direct laser power source column in $(keys(tbl))"))
        col = keys(tbl)[k]
        q = tbl[col]
        f = _vr_flux_scale(get(sources.units, col, ""))         # to TW/cm²
        o = get(objs, name, nothing)
        o === nothing && throw(ArgumentError("VisRad object $name has power sources but is not in the workspace"))
        ci = findfirst(c -> String(c.name) == name, t.components)
        ci === nothing && any(!iszero, q) && any(c -> String(c.part) == name, t.components) &&
            throw(ArgumentError("component $name is not on VisRad's $(length(q)) elements (fitted into pieces)"))
        if ci === nothing
            mine = o.kind === :cylindrical_hohlraum &&
                   any(c -> startswith(String(c.name), name * "_"), t.components)
            if any(!iszero, q)
                mine && throw(ArgumentError("VisRad's element order on hohlraum $name is not established; leave it out of the target"))
                @warn "VisRad object $name absorbs laser power but has no component in the target; not mapped"
            end
            continue
        end
        all(iszero, q) && continue
        for (k, e) in enumerate(_vrw_row_elements(o, t, ci, length(q)))
            e == 0 && continue                                   # a zero-area element
            P[e] = q[k] * f * t.elem_area[e] / 100                  # TW/cm² × mm²/100
        end
    end
    return P
end

# The element of target `t` (its front side, or the back of a back-only patch; 0 for a
# zero-area patch) for each of VisRad object `o`'s `n` surface elements, in VisRad's row
# order, where component `ci` of `t` is the object on the VisRad elements. An object
# whose element order is not established is refused, as is a component that is not on
# VisRad's elements because it was remeshed, coarsened, fitted or cut.
function _vrw_row_elements(o::VisRadObject, t::Target, ci::Integer, n::Integer)
    c = t.components[ci]
    name = o.name
    rows = _vrw_row_patches(o, n)
    rows === nothing &&
        throw(ArgumentError("VisRad's element order on $(o.kind) $name is not established; leave it out of the target"))
    ref = o.kind === :mesh ? o.mesh : only(visrad_component(o; material = c.material)).mesh
    (c.mesh.patches == ref.patches && length(c.mesh.vertices) == length(ref.vertices) &&
     all(isapprox.(c.mesh.vertices, ref.vertices; atol = 1e-9)) && npatches(ref) == n) ||
        throw(ArgumentError("component $name is not on VisRad's $n elements (remeshed, coarsened, fitted or cut?)"))
    t0 = findfirst(==(ci), t.tri_comp) - 1
    return map(rows) do p
        tri = t0 + first(c.mesh.patches[p])
        t.tri_front[tri] != 0 ? t.tri_front[tri] : t.tri_back[tri]
    end
end

visrad_deposition(path::AbstractString, args...; kw...) =
    visrad_deposition(read_visrad_workspace(path), args...; kw...)

"""
    write_visrad_workspace(path, template, beams; angle_tol = 0.05, overwrite = false) -> path

A VisRad workspace with the pointing, focus, power and on/off of `beams` written into a
copy of the workspace `template` (a `.vrw` file, e.g. the one a design was imported
from with `read_visrad_workspace`). Each beam row of the template whose name matches a
beam is given the aim of that beam, as a Cartesian position in the reference frame of the
row (cm), its focus offset `defocus` (cm), its power as the 3ω power column (divided by
the power multipliers of the row and, under the "Fraction of Total Beam Power"
red/green model, by its blue fraction, so that the beam power is in VisRad's blue cone)
and on (power > 0) or off. Everything else is copied verbatim: the target components
and their frames, the spots, pulse shapes and VisRad's settings stay as the template
has them. Numbers are written in place at the column widths and decimals of the
template (0.1 µm for positions).

The results of a computed template (power sources, radiosities, beam capture and
clearance) are reset to "not up to date" when any row is written: they belong to the
old beams. The template must be a text workspace: VisRad 21 saves computed workspaces
as JSON, which is read (`read_visrad_workspace`) but not patched.

A `path` that already contains VisRad's results — a JSON workspace, or a text one with
power sources or radiosities up to date, including the template itself — is refused
unless `overwrite = true`: those results exist only in that file.

Rows without a matching beam are left as they were, and beams without a row are reported
in a warning: the template defines which beams exist. A beam whose port differs from the
port of its row by more than `angle_tol` degrees is refused (ports cannot be changed).
Time-dependent power tables and energy normalization in the template are left as they are,
so a row that uses them does not take the constant power (with a warning).
"""
function write_visrad_workspace(path::AbstractString, template::AbstractString,
                                beams::AbstractVector{<:Beam}; angle_tol = 0.05, overwrite::Bool = false)
    _vrw_is_json(template) &&
        throw(ArgumentError("template $template is a JSON workspace; export requires VisRad's text workspace format (save the template from VisRad as text before computing it)"))
    if isfile(path) && !overwrite
        why = _vrw_is_json(path) ? "a JSON workspace (VisRad's computed workspace format)" :
              _vrw_has_results(path) ? "a workspace with VisRad computed results" : nothing
        why === nothing ||
            throw(ArgumentError("$path is $why and would be overwritten; choose a different path or enable overwrite"))
    end
    ws = read_visrad_workspace(template)
    frames = Dict(o.name => (o.rotation, o.position) for o in ws.objects)
    byname = Dict(b.name => b for b in beams)
    rows = Dict(r.name => r for r in ws.rows)
    text = read(template, String)
    lines = split(text, '\n')                       # line endings (\r) stay on the lines
    used = Set{String}()
    for (j, l) in enumerate(lines)
        startswith(l, "Laser Beam Name") || continue
        name = String(strip(last(_vrw_kv(rstrip(l, '\r')))))
        haskey(byname, name) && haskey(rows, name) || continue
        b, r = byname[name], rows[name]
        θ, φ = port_angles(b)
        (abs(θ - r.theta) <= angle_tol && abs(mod(φ - r.phi + 180, 360) - 180) <= angle_tol) ||
            throw(ArgumentError("beam $name port (θ $θ, φ $φ) differs from workspace port ($(r.theta), $(r.phi))"))
        (r.mode_blue != 0 || r.energy_norm != 0) &&
            @warn "beam $name uses a VisRad power table or energy normalization; the written constant power will be ignored"
        R, t = _vrw_frame_of(r.ref, n -> get(frames, n, nothing))
        p = transpose(R) * (Vec3(_vr_v.(b.aim)) - t) / 10
        P = _vr_v(b.power)
        mult = _vrw_blue_fraction(r) * (r.use_mult_blue != 0 ? r.mult_blue : 1.0) *
               (r.random_used ? r.random_mult : 1.0)
        mult > 0 || throw(ArgumentError("beam $name has a zero power multiplier or blue fraction in the workspace"))
        new = Dict(:method => 2, :geometry => 0, :p1 => p[1], :p2 => p[2], :p3 => p[3],
                   :focus => _vr_v(b.defocus) / 10, :on_blue => P > 0 ? 1 : 0,
                   :power_blue => P > 0 ? P / mult : r.power_blue)
        lines[j+2] = _vrw_patch_row(lines[j+2], new)
        push!(used, name)
    end
    missing_rows = [b.name for b in beams if !(b.name in used)]
    isempty(missing_rows) ||
        @warn "$(length(missing_rows)) beams have no row in the template workspace and were not written" beams = missing_rows
    out = join(lines, '\n')
    isempty(used) || (out = _vrw_stale_results(out))
    write(path, out)
    return path
end

const _VRW_CAPTURE_KINDS = ("3w Capture", "3w Clearance", "1w Clearance", "1w Footprint", "3w Footprint")

# Whether a text workspace contains computed results (power sources or radiosities up to
# date).
_vrw_has_results(path::AbstractString) =
    any(l -> occursin(r"(?:Power sources|Radiosities) are up to date for", l), eachline(path))

# The results of a computed template (power sources, radiosities, beam capture and
# clearance) belong to its old beams. They are reset to "not up to date", as VisRad
# writes a workspace that has not been run (VisRad 21 loads such files), so
# `visrad_power_sources` cannot read them back as current. The line endings are kept.
function _vrw_stale_results(text::AbstractString)
    nl = occursin("\r\n", text) ? "\r\n" : "\n"
    m = match(r"(?:Power sources|Radiosities) are (?:not )?up to date for (time\s*=\s*\S+)", text)
    t0 = m === nothing ? "time = 0.000000e+00" : m.captures[1]
    text = replace(text, r"\[Power Source Data\]:\r?\n.*?\[End Power Source Data\]"s =>
        "[Power Source Data]:$(nl)   Power sources are not up to date for $t0$(nl)[End Power Source Data]")
    text = replace(text, r"\[Radiosity Data\]:\r?\n.*?\[End Radiosity Data\]"s =>
        "[Radiosity Data]:$(nl)   Radiosities are not up to date for $t0$(nl)[End Radiosity Data]")
    stale = "  Num Capture-Clearance Data Types = $(length(_VRW_CAPTURE_KINDS))$nl" *
            join("   $k data are not up to date for $t0$nl" for k in _VRW_CAPTURE_KINDS)
    head = r"(\[Beam Capture-Clearance Data\]:\r?\n.*?  Number of laser beams = \d+\r?\n).*?(\[End Beam Capture-Clearance Data\])"s
    return replace(text, head => s -> (c = match(head, s); c.captures[1] * stale * c.captures[2]))
end


const _VRW_DECIMALS = Dict(:p1 => 6, :p2 => 6, :p3 => 6, :focus => 6, :power_blue => 4)

# A beam row with the given columns rewritten in place. Each value is right-aligned where
# the old token ended and is written with the decimals of the old token, at least
# `_VRW_DECIMALS` of them (the VisRad precision, 0.1 µm for positions in cm); integer
# tokens stay integers.
function _vrw_patch_row(line::AbstractString, new::AbstractDict)
    cr = endswith(line, '\r')
    s = cr ? chop(line) : String(line)
    spans = [m.offset:m.offset+ncodeunits(m.match)-1 for m in eachmatch(r"\S+", s)]
    n = length(_VRW_BEAM_COLUMNS)
    blank = length(spans) == n - 1            # the "rot_id" column is blank
    length(spans) == n || blank || throw(ArgumentError("unexpected VisRad beam row: $line"))
    ri = findfirst(==(:rot_id), _VRW_BEAM_COLUMNS)
    tok(k) = (i = findfirst(==(k), _VRW_BEAM_COLUMNS); blank && i > ri ? i - 1 : i)
    edits = sort([(tok(k), k, v) for (k, v) in new]; by = first, rev = true)
    for (i, k, v) in edits
        sp = spans[i]
        old = s[sp]
        d = occursin('.', old) ? max(length(old) - findfirst('.', old), get(_VRW_DECIMALS, k, 0)) : 0
        txt = d == 0 ? string(round(Int, v)) : @sprintf("%.*f", d, v)
        from = i == 1 ? 1 : last(spans[i-1]) + 1  # start of field and spaces
        w = last(sp) - from + 1
        s = s[1:from-1] * lpad(txt, max(w, length(txt) + 1)) * s[last(sp)+1:end]
    end
    return cr ? s * "\r" : s
end
