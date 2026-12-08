// The picture of the 3D view for commands outside the view, such as File ▸ Save view as
// image. The 3D view sets `save` while it is mounted.

export const viewPicture: { save: (() => Promise<void>) | null } = { save: null };
