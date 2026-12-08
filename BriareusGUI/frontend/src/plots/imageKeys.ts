// Keys for the image choices in the Diagnostics pane. The pane stores the selected image
// in its view state as a single string, so the selection survives docking and popping out.

/** The key for one imager's image at `frame`. */
export function imageKey(id: string, frame: number): string {
  return `image:${frame}:${id}`;
}

/** The imager id and frame encoded in an image key, or `null` for any other key. */
export function parseImageKey(key: string | undefined): { id: string; frame: number } | null {
  const match = /^image:(\d+):(.+)$/.exec(key ?? "");
  return match === null ? null : { id: match[2], frame: Number(match[1]) };
}
