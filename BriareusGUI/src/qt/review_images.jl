# This file renders the Daylight views for the 1ω review packet (`briareus review-1w
# --images`) offscreen on the 3D canvas.

"""
    review_images(sess::DesignSession, review; max_images = 24) -> Dict{Int,String}

A rendered Daylight view of each approach of a 1ω review (`Briareus.omega1_review` of the
session), as PNG data URIs keyed by the index in `review.items`, for the `images` of
`Briareus.write_omega1_review`. Each picture is the 3D view of the session with the row
under inspection ([`focus_talis_row!`](@ref)) and the camera of
[`daylight_view`](@ref), drawn offscreen. At most `max_images` approaches are drawn, the
tightest first.

The pictures need a graphics context of GLMakie, which cannot share a process with the
window: this function serves the headless command and scripts, and it throws an
`ArgumentError` while the window is open. The window grabs the same views from its 3D
view instead (File ▸ Export 1ω review report).
"""
function review_images(sess::DesignSession, review::Omega1Review; max_images::Integer = 24)
    _SHELL[] === nothing ||
        throw(ArgumentError("the Daylight pictures are drawn offscreen, which the open window does not allow"))
    images = Dict{Int,String}()
    isempty(review.items) && return images
    tl = sess.talis
    start_talis!(sess; spawn = false)
    rows = talis_rows(tl)
    sc = scene_canvas(sess)
    mktempdir() do dir
        for (i, it) in enumerate(review.items)
            length(images) >= max_images && break
            k = findfirst(x -> x.beam == it.row.beam && x.rule === it.row.rule && x.component === it.row.component, rows)
            k === nothing && continue
            focus_talis_row!(tl, k)
            talis_view!(sess, :daylight)
            png = joinpath(dir, "view.png")
            GLMakie.save(png, sc.fig; px_per_unit = 1)
            images[i] = "data:image/png;base64," * base64encode(read(png))
        end
    end
    clear_talis_focus!(tl)
    return images
end
