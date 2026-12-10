import { forwardRef } from "react";
import { cross, normalized, rotate, STANDARD_VIEWS, type Vec3 } from "./camera";

/** The cube's faces: the standard views that look straight at one side of the target. */
export const CUBE_FACES = ["front", "back", "left", "right", "top", "bottom"] as const;
export type CubeFace = (typeof CUBE_FACES)[number];

const SIZE = 56;

/**
 * The frame of a cube face in chamber coordinates: `u` to the right and `v` down across
 * the face's text, and `n` out of the face. The face of a standard view is the one that
 * the view looks at, with its text upright in that view.
 */
export function faceFrame(face: CubeFace): { u: Vec3; v: Vec3; n: Vec3 } {
  const [direction, up] = STANDARD_VIEWS[face];
  const forward = normalized(direction);
  const u = normalized(cross(forward, up));
  return { u, v: [-up[0], -up[1], -up[2]], n: [-forward[0], -forward[1], -forward[2]] };
}

/**
 * The view direction for the part of a face at the column `i` and the row `j` of its
 * three by three parts (-1, 0, or 1, from the left and from the top of the face's text).
 * The center part looks straight at the face, an edge part looks at the edge between two
 * faces, and a corner part looks at the corner between three.
 */
export function cubeDirection(face: CubeFace, i: number, j: number): Vec3 {
  const { u, v, n } = faceFrame(face);
  return normalized([-(n[0] + i * u[0] + j * v[0]), -(n[1] + i * u[1] + j * v[1]), -(n[2] + i * u[2] + j * v[2])]);
}

const PARTS = [-1, 0, 1] as const;

const matrix = (x: Vec3, y: Vec3, z: Vec3, t: Vec3): string => `matrix3d(${[...x, 0, ...y, 0, ...z, 0, ...t, 1].map((c) => +c.toFixed(6)).join(",")})`;

// A face's place on the cube. The cube's coordinates are the chamber's.
function faceTransform(face: CubeFace): string {
  const { u, v, n } = faceFrame(face);
  const h = SIZE / 2;
  return matrix(u, v, n, [n[0] * h, n[1] * h, n[2] * h]);
}

/**
 * The CSS transform that turns the cube as the camera sees the chamber. CSS has `x` to the
 * right, `y` down, and `z` toward the viewer, so a chamber point maps to its components
 * along the camera's right vector, against its up vector, and against its view direction.
 */
export function cubeTransform(frame: { right: Vec3; up: Vec3; forward: Vec3 }): string {
  const { right: r, up: u, forward: f } = frame;
  return matrix([r[0], -u[0], -f[0]], [r[1], -u[1], -f[1]], [r[2], -u[2], -f[2]], [0, 0, 0]);
}

/** A quarter turn of the view toward the side of the target that lies in a screen direction. */
export type Turn = "left" | "right" | "up" | "down";

/**
 * The view direction and the up vector after a quarter turn from the camera frame `frame`.
 * The turn brings the side that lies in the screen direction `turn` to the front: the
 * turn `up` looks down on the target, with the former view direction up on the screen.
 *
 * With `turntable`, the chamber's z axis stays up on the screen. A turn to the left or the
 * right is then a quarter turn about z, and a turn up or down from a view that is not
 * vertical leads to the view straight down or straight up.
 */
export function quarterTurn(frame: { right: Vec3; up: Vec3; forward: Vec3 }, turn: Turn, turntable = false): { forward: Vec3; up: Vec3 } {
  const { up, forward } = frame;
  const z: Vec3 = [0, 0, 1];
  const minus = (a: Vec3): Vec3 => [-a[0], -a[1], -a[2]];
  const vertical = Math.abs(forward[2]) > 0.999;
  if (turn === "left" || turn === "right") {
    const angle = turn === "right" ? Math.PI / 2 : -Math.PI / 2;
    const axis = turntable ? z : up;
    return { forward: rotate(forward, axis, angle), up: turntable && !vertical ? z : rotate(up, axis, angle) };
  }
  if (turntable && !vertical) {
    const level = normalized([forward[0], forward[1], 0]);
    return turn === "up" ? { forward: minus(z), up: level } : { forward: z, up: minus(level) };
  }
  return turn === "up" ? { forward: minus(up), up: forward } : { forward: up, up: minus(forward) };
}

const TURNS: [Turn, string, string][] = [
  ["up", "▴", "Rotate to the side above"],
  ["left", "◂", "Rotate to the side on the left"],
  ["right", "▸", "Rotate to the side on the right"],
  ["down", "▾", "Rotate to the side below"],
];

interface ViewCubeProps {
  ortho: boolean;
  turntable: boolean;
  onView: (view: CubeFace | "iso") => void;
  /** Look along a direction: the view of an edge or a corner. */
  onLook: (direction: Vec3) => void;
  onTurn: (turn: Turn) => void;
  onProjection: (ortho: boolean) => void;
  onTurntable: (on: boolean) => void;
}

/**
 * The view cube: it turns with the camera, and a click on the middle of a face looks
 * straight at that side of the target. A click near an edge or a corner of a face looks
 * at that edge or corner. The arrows around the cube turn the view by a quarter turn,
 * which reaches the sides that a straight view hides. The buttons below it switch the
 * projection and the orbit. The forwarded ref is the cube's body, whose transform the 3D
 * view sets on every frame.
 */
export const ViewCube = forwardRef<HTMLDivElement, ViewCubeProps>(function ViewCube({ ortho, turntable, onView, onLook, onTurn, onProjection, onTurntable }, body) {
  return (
    <div className="viewcube">
      <div className="viewcube-stage" style={{ width: 2.3 * SIZE, height: 2.3 * SIZE }}>
        {TURNS.map(([turn, mark, tip]) => (
          <button key={turn} className={`viewcube-turn ${turn}`} title={tip} aria-label={tip} onClick={() => onTurn(turn)}>
            {mark}
          </button>
        ))}
        <div className="viewcube-body" ref={body}>
          {CUBE_FACES.map((face) => (
            <div key={face} className="viewcube-face" style={{ width: SIZE, height: SIZE, left: -SIZE / 2, top: -SIZE / 2, transform: faceTransform(face) }}>
              {PARTS.flatMap((j) =>
                PARTS.map((i) =>
                  i === 0 && j === 0 ? (
                    <button key="center" className="viewcube-center" title={`Look at the ${face}`} onClick={() => onView(face)}>
                      {face[0].toUpperCase() + face.slice(1)}
                    </button>
                  ) : (
                    <button
                      key={`${i},${j}`}
                      className="viewcube-part"
                      title={i !== 0 && j !== 0 ? "Look at this corner" : "Look at this edge"}
                      aria-label={i !== 0 && j !== 0 ? `A corner of the ${face}` : `An edge of the ${face}`}
                      onClick={() => onLook(cubeDirection(face, i, j))}
                    />
                  ),
                ),
              )}
            </div>
          ))}
        </div>
      </div>
      <div className="viewcube-buttons">
        <button title="Isometric view" onClick={() => onView("iso")}>
          Iso
        </button>
        <button title="Switch between the perspective and the orthographic projection" onClick={() => onProjection(!ortho)}>
          {ortho ? "Ortho" : "Persp"}
        </button>
        <button title="Turntable keeps the chamber's z axis up, and free orbit lets the view roll" onClick={() => onTurntable(!turntable)}>
          {turntable ? "Turntable" : "Free"}
        </button>
      </div>
    </div>
  );
});
