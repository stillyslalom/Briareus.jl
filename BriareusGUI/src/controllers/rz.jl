# A section through the positive x half of the chamber x–z plane. Only beams
# are projected from other azimuths. A gap separates disconnected line segments.
_rz_line() = (; z = Float64[], r = Float64[])

function _rz_start!(line, z, r)
    if !isempty(line.z)
        push!(line.z, z)
        push!(line.r, NaN)
    end
    push!(line.z, z)
    push!(line.r, r)
end

function _rz_edge!(line, a, b, tol)
    a[1] > b[1] && ((a, b) = (b, a))
    b[1] < 0 && return
    a[1] < 0 && (a = a + (a[1] / (a[1] - b[1])) * (b - a))
    norm(b - a) <= tol && return
    _rz_start!(line, a[3], max(0.0, a[1]))
    push!(line.z, b[3])
    push!(line.r, b[1])
end

function _rz_section(t, observed)
    body, surface = _rz_line(), _rz_line()
    tol = 1e-9 * max(t.scale, 1.0)
    for j in eachindex(t.tri_area)
        t.tri_opaque[j] && t.tri_area[j] > 0 || continue
        a = t.tri_v0[j]
        vertices = (a, a + t.tri_e1[j], a + t.tri_e2[j])
        y = map(p -> p[2], vertices)
        (minimum(y) > tol || maximum(y) < -tol) && continue
        c = t.components[t.tri_comp[j]]
        line = observed in (c.part, c.name) ? surface : body
        if all(v -> abs(v) <= tol, y)
            for i in 1:3
                _rz_edge!(line, vertices[i], vertices[mod1(i + 1, 3)], tol)
            end
        else
            # The vertices on the clipping plane bound the section chord,
            # including a triangle edge coincident with the plane.
            poly, _ = _clip_side(vertices, (true, true, true), y, 1, tol)
            filter!(p -> abs(p[2]) <= tol, poly)
            length(poly) == 2 && _rz_edge!(line, poly[1], poly[2], tol)
        end
    end
    return body, surface
end

# A straight ray can turn in r, even crossing the axis. Subdivide where the
# midpoint deviates from the projected chord.
_rz_radius(p) = hypot(p[1], p[2])

function _rz_project!(line, a, b, tol)
    _rz_start!(line, a[3], _rz_radius(a))
    _rz_chord!(line, a, b, tol)
end

function _rz_chord!(line, a, b, tol)
    mid = (a + b) / 2
    if (_rz_radius(a) + _rz_radius(b)) / 2 - _rz_radius(mid) > tol
        _rz_chord!(line, a, mid, tol)
        _rz_chord!(line, mid, b, tol)
    else
        push!(line.z, b[3])
        push!(line.r, _rz_radius(b))
    end
end

function _rz_beams(sess, tol)
    t = sess.target.target[]
    line = _rz_line()
    # Crop the paths to a sphere just outside the target, through the first hit.
    for (b, on) in zip(sess.beams.beams[], sess.beams.enabled[])
        on || continue
        path = beam_path(t, b)
        d = direction(b)
        p = path.aim - dot(path.aim, d) * d
        h2 = (1.15 * t.scale)^2 - dot(p, p)
        h2 > 0 || continue
        lo = max(-sqrt(h2), dot(path.start, d))
        hi = min(sqrt(h2), dot(path.stop, d))
        lo < hi && _rz_project!(line, p + lo * d, p + hi * d, tol)
    end
    return line
end

function _rz_front(rocket, k)
    line = _rz_line()
    rocket === nothing && return line
    x, y, z = rocket.center
    radius = rocket.radius[k]
    radius > abs(y) || return line
    # A displaced sphere intersects the section in a circle of smaller radius.
    h = sqrt(radius^2 - y^2)
    x + h > 0 || return line
    angle = acos(clamp(-x / h, -1, 1))
    for a in range(-angle, angle; length = 121)
        push!(line.z, z + h * sin(a))
        push!(line.r, max(0.0, x + h * cos(a)))
    end
    return line
end

function _rz_chart(sess)
    t = sess.target.target[]
    tol = max(t.scale, 1.0) * 1e-4
    body, surface = _rz_section(t, observed_name(sess.target))
    series = NamedTuple[]
    function add(label, line, color, width)
        isempty(line.z) && return
        push!(series, (; _series(label, line.z, line.r, color)..., width))
    end
    if !isempty(body.z) || !isempty(surface.z)
        add("Beam axes", _rz_beams(sess, tol), "#B3BDCB", 1)
        add("Target", body, "#35465C", 3)
        add("Observed surface", surface, "#AC6823", 2)
    end
    time = time_label(sess)
    if !isempty(time)
        k = time_step(sess.time)
        (; cbet, bubble, rocket) = sess.time.history[].models
        gain, loss = _rz_line(), _rz_line()
        _cbet_segments(sess.beams.beams[], cbet, k) do a, b, change
            _rz_project!(change > 0 ? gain : loss, a, b, tol)
        end
        add("CBET gain", gain, "#00865E", 3)
        add("CBET loss", loss, "#CF2852", 3)
        if bubble !== nothing && bubble.depth[k] > 0
            wall = _rz_line()
            for z in bubble.z
                z === nothing && continue
                _rz_start!(wall, z, bubble.radius)
                push!(wall.z, z)
                push!(wall.r, bubble.radius - bubble.depth[k])
            end
            add("Wall bubble", wall, "#0072CE", 5)
        end
        add("Ablation front", _rz_front(rocket, k), "#009EAC", 3)
    end
    title = "r–z section, " * (isempty(time) ? "static" : time)
    empty = isempty(series) ? "No target surface intersects the chamber plane at y = 0 and x ≥ 0." : ""
    return (; chart = :rz, title, xlabel = "z (mm)", left = (; label = "r (mm)", series),
            right = nothing, legend = _key.(series), cursor = nothing, empty)
end
