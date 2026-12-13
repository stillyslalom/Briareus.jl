// Image export for the drawings: the SVG file for a drawing and a PNG image rendered from
// that file.

/** The font stack for text in a saved drawing. A viewer without the application font falls back to its sans-serif font. */
export const DRAWING_FONT = "Inter, Arial, sans-serif";

/** The line and text color of a drawing, written into each saved file. */
export const DRAWING_INK = "#1c2026";

/**
 * Build a standalone SVG file from `content`, the markup inside a drawing's `svg` element.
 * The file has a white background and the given size in pixels.
 */
export function svgFile(content: string, width: number, height: number): string {
  const w = Math.max(1, Math.ceil(width));
  const h = Math.max(1, Math.ceil(height));
  return (
    `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" font-family="${DRAWING_FONT}" font-size="11">` +
    `<rect width="${w}" height="${h}" fill="#ffffff"/>${content}</svg>`
  );
}

/** Build the SVG file for a drawing rendered on the page. */
export function svgOfElement(svg: SVGSVGElement): string {
  const box = svg.getBoundingClientRect();
  return svgFile(svg.innerHTML, box.width, box.height);
}

export function svgBlob(text: string): Blob {
  return new Blob([text], { type: "image/svg+xml" });
}

/** Render an SVG file to a PNG image at `scale` device pixels per drawing pixel. */
export async function svgToPng(text: string, scale = 2): Promise<Blob> {
  const address = URL.createObjectURL(svgBlob(text));
  try {
    const image = new Image();
    await new Promise<void>((resolve, reject) => {
      image.onload = () => resolve();
      image.onerror = () => reject(new Error("Failed to render drawing"));
      image.src = address;
    });
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(image.width * scale));
    canvas.height = Math.max(1, Math.round(image.height * scale));
    const context = canvas.getContext("2d");
    if (context === null) throw new Error("Failed to create 2D canvas context for PNG export");
    context.drawImage(image, 0, 0, canvas.width, canvas.height);
    return await new Promise<Blob>((resolve, reject) =>
      canvas.toBlob((blob) => (blob === null ? reject(new Error("Failed to encode PNG image")) : resolve(blob)), "image/png"),
    );
  } finally {
    URL.revokeObjectURL(address);
  }
}

/** Copy a PNG image to the clipboard. */
export async function copyPicture(picture: Blob): Promise<void> {
  await navigator.clipboard.write([new ClipboardItem({ "image/png": picture })]);
}
