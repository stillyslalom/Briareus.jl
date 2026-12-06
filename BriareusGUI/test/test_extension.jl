# The window extension (ext/BriareusGUIQtExt.jl) loads with the window packages,
# `window_call` calls into it, and every global that an extension method references is
# bound. The extension imports BriareusGUI names through an explicit list. A package
# function missing from that list would otherwise fail only when a callback runs.

# The methods that module `M` defines. Julia 1.12 keeps one method table. Earlier versions
# keep one table per function type, and one shared table for callable objects.
function module_methods(M::Module)
    if isdefined(Core, :methodtable)
        return Method[m for m in Base.MethodList(Core.methodtable) if m.module === M]
    end
    found = Set{Method}()
    for name in names(M; all = true)
        isdefined(M, name) || continue
        f = getglobal(M, name)
        f isa Function && union!(found, (m for m in methods(f) if m.module === M))
        f isa Type || continue
        union!(found, (m for m in methods(f) if m.module === M))          # constructors
        T = Base.unwrap_unionall(f)
        if T isa DataType && isdefined(T.name, :mt)                       # calls on instances
            union!(found, (m for m in Base.MethodList(T.name.mt) if m.module === M))
        end
    end
    return collect(found)
end

# Returns the method count of module `M` and the unbound globals that those methods
# reference, each with its method.
function unbound_globals(M::Module)
    hits = Set{String}()
    function walk(x, m)
        if x isa GlobalRef
            # `@async` and `Threads.@spawn` read the variable of an enclosing `@sync` only
            # after checking that it is a local, so that name is never an unbound global.
            isdefined(x.mod, x.name) || x.name === Base.sync_varname ||
                push!(hits, string(x.mod, ".", x.name, " in ", m.name, " (", basename(string(m.file)), ":", m.line, ")"))
        elseif x isa Expr
            foreach(a -> walk(a, m), x.args)
        elseif x isa Core.ReturnNode
            isdefined(x, :val) && walk(x.val, m)
        elseif x isa Core.GotoIfNot
            walk(x.cond, m)
        end
    end
    ms = module_methods(M)
    for m in ms
        foreach(s -> walk(s, m), Base.uncompressed_ast(m).code)
    end
    return length(ms), sort!(collect(hits))
end

@testset "the window extension" begin
    W = BriareusGUI.window_module()
    @test W === Base.get_extension(BriareusGUI, :BriareusGUIQtExt) && nameof(W) === :BriareusGUIQtExt
    @test all(p -> any(k -> k.name == p, keys(Base.loaded_modules)), BriareusGUI.WINDOW_PACKAGES)
    # `briareus` and the command call the window through `window_call`
    @test BriareusGUI.window_call(:file_url, "/x/y.txt") == "file:///x/y.txt"
    @test_throws UndefVarError BriareusGUI.window_call(:no_such_window_function)
    @test BriareusGUI._listed(["A"]) == "A" && BriareusGUI._listed(["A", "B"]) == "A and B" &&
          BriareusGUI._listed(BriareusGUI.WINDOW_PACKAGES) == "GLMakie, QML, and QMLMakie"
    # the check detects an unbound name
    m = Module()
    Core.eval(m, :(f(x) = x + no_such_global_here))
    n, hits = Base.invokelatest(unbound_globals, m)
    @test n == 1 && length(hits) == 1 && occursin("no_such_global_here", only(hits))
    # neither the extension nor the package references an unbound global
    n, hits = unbound_globals(W)
    @test n > 250
    @test isempty(hits)
    n, hits = unbound_globals(BriareusGUI)
    @test n > 500 && isempty(hits)
end
