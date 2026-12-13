import { describe, expect, it } from "vitest";
import { SAVE_FILES } from "./appMenu";
import { cleanPath, withExtension } from "./files";

describe("typed paths", () => {
  it("removes surrounding whitespace and one pair of quotes", () => {
    expect(cleanPath('  "C:\\work\\shot.vrw" ')).toBe("C:\\work\\shot.vrw");
    expect(cleanPath("'/home/a b/shot.vrw'")).toBe("/home/a b/shot.vrw");
    expect(cleanPath("C:\\work\\shot.vrw")).toBe("C:\\work\\shot.vrw");
    // a lone or unmatched quote is part of the path
    expect(cleanPath('"C:\\work\\shot.vrw')).toBe('"C:\\work\\shot.vrw');
    expect(cleanPath('"')).toBe('"');
  });

  it("adds the save request's extension to a file name without one", () => {
    expect(withExtension("C:\\work\\design", SAVE_FILES.session)).toBe("C:\\work\\design.briar");
    expect(withExtension("/work/design", SAVE_FILES.sessionRefs)).toBe("/work/design.briar.toml");
    expect(withExtension("beams", SAVE_FILES.beams)).toBe("beams.csv");
    expect(withExtension("out", SAVE_FILES.vrw)).toBe("out.vrw");
    expect(withExtension("target", SAVE_FILES.stl)).toBe("target.stl");
    expect(withExtension("design", SAVE_FILES.script)).toBe("design.jl");
    expect(withExtension("view", { title: "", name: "view.png", filters: [{ name: "PNG", extensions: ["png"] }] })).toBe("view.png");
  });

  it("keeps a typed extension, a folder path, and a request for several types", () => {
    expect(withExtension("C:\\work\\design.toml", SAVE_FILES.session)).toBe("C:\\work\\design.toml");
    expect(withExtension("C:\\v1.2\\design", SAVE_FILES.session)).toBe("C:\\v1.2\\design.briar");
    expect(withExtension("C:\\work\\", SAVE_FILES.session)).toBe("C:\\work\\");
    const both = { title: "", name: "plot.csv", filters: [{ name: "Tables", extensions: ["csv", "tsv"] }] };
    expect(withExtension("plot", both)).toBe("plot");
  });
});
