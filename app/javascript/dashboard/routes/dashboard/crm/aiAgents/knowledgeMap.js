// Geometry of the Cérebro map (CrmKnowledgeMap), in CSS pixels. No DOM here:
// the component measures its width and draws what this returns.
// Phone widths get two columns around the centre; wider screens, a circle.
export const NARROW_WIDTH = 560;

const DEFAULT_WIDTH = 640;
const MAX_DOTS = 14;
const GOLDEN_ANGLE = 2.39996;
// Room for the zoom buttons under the drawing.
const BUTTONS_HEIGHT = 44;
// Average width of a 12px Inter character, a bit large on purpose.
const CHARACTER_WIDTH = 6.8;

const round = value => Math.round(value * 10) / 10;

// The count stays with the last word of the label ("label · 3"); when both do
// not fit one line, the dot goes away, so it never ends up alone on a line.
const COUNT_SEPARATOR = '\u00a0·\u00a0';

// Whole words per line; only a word longer than the line itself is split.
export const wrapLabel = (text, maxCharacters) => {
  const size = Math.max(6, maxCharacters);
  return String(text)
    .split(' ')
    .filter(Boolean)
    .flatMap(word =>
      word.length > size ? word.split(COUNT_SEPARATOR) : [word]
    )
    .flatMap(word => word.match(new RegExp(`.{1,${size}}`, 'g')))
    .reduce((lines, word) => {
      const last = lines.at(-1);
      if (last !== undefined && last.length + word.length + 1 <= size) {
        lines[lines.length - 1] = `${last} ${word}`;
      } else {
        lines.push(word);
      }
      return lines;
    }, []);
};

// One dot per item (up to a limit), spread evenly around the end of a branch.
const dotsAround = (x, y, count, turn) => {
  const total = Math.min(count, MAX_DOTS);
  return Array.from({ length: total }, (_, index) => {
    const angle = turn + index * GOLDEN_ANGLE;
    const distance = 11 + 15 * Math.sqrt((index + 1) / MAX_DOTS);
    return {
      x: round(x + distance * Math.cos(angle)),
      y: round(y + distance * Math.sin(angle)),
      r: index % 3 ? 1.8 : 2.6,
    };
  });
};

const curve = (from, control1, control2, to) =>
  `M${round(from.x)} ${round(from.y)} C${round(control1.x)} ${round(control1.y)} ${round(control2.x)} ${round(control2.y)} ${round(to.x)} ${round(to.y)}`;

const node = (branch, index, { x, y, path, labelWidth }) => ({
  ...branch,
  x: round(x),
  y: round(y),
  path,
  dots: dotsAround(x, y, branch.count, index),
  lines: wrapLabel(branch.text, Math.floor(labelWidth / CHARACTER_WIDTH)),
});

// The first label line sits 42px below the node, the next ones 15px apart.
const labelBottom = ({ y, lines }) => y + 46 + (lines.length - 1) * 15;

const columns = (branches, width) => {
  const total = branches.length;
  const radius = 32;

  if (total < 2) {
    const center = { x: width / 2, y: 100, r: radius };
    const nodes = branches.map((branch, index) => {
      const to = { x: width / 2, y: 250 };
      return node(branch, index, {
        ...to,
        labelWidth: width - 24,
        path: curve(
          center,
          { x: center.x + 34, y: center.y + 60 },
          { x: to.x - 34, y: to.y - 60 },
          to
        ),
      });
    });
    const height = total ? 340 : 220;
    return { height: height + BUTTONS_HEIGHT, center, nodes };
  }

  const columnX = Math.max(56, width * 0.19);
  const rows = Math.ceil(total / 2);
  const top = 12;
  const usable = Math.max(rows * 108, 280);
  const center = { x: width / 2, y: top + usable / 2, r: radius };
  const sides = [rows, total - rows];

  const nodes = branches.map((branch, index) => {
    // The first half goes down the left side, the rest down the right one.
    const side = index < rows ? 0 : 1;
    const row = side ? index - rows : index;
    const to = {
      x: side ? width - columnX : columnX,
      y: top + ((row + 0.4) * usable) / sides[side],
    };
    const distance = to.x - center.x;
    return node(branch, index, {
      ...to,
      labelWidth: columnX * 2 - 6,
      path: curve(
        center,
        { x: center.x + distance * 0.6, y: center.y },
        { x: center.x + distance * 0.4, y: to.y },
        to
      ),
    });
  });

  // A long label on the last row must still end above the zoom buttons.
  const lowest = Math.max(...nodes.map(labelBottom));
  const height = Math.max(top + usable, lowest) + BUTTONS_HEIGHT;
  return { height: round(height), center, nodes };
};

const circle = (branches, width) => {
  const total = branches.length;
  const crowded = total > 10;
  let height = crowded ? 700 : 500;
  if (!total) height = 320;
  const center = { x: width / 2, y: height / 2 - 18, r: 40 };
  const radiusX = Math.min(width / 2 - 90, 330);
  const radiusY = height / 2 - 92;
  // One or two branches lie sideways; more start at the top.
  const start = total < 3 ? 0 : -Math.PI / 2;

  const polar = (angle, rx, ry) => ({
    x: center.x + rx * Math.cos(angle),
    y: center.y + ry * Math.sin(angle),
  });

  const nodes = branches.map((branch, index) => {
    const angle = start + (index * 2 * Math.PI) / total;
    // Many branches: every other one comes closer, so labels do not collide.
    const reach = crowded && index % 2 ? 0.66 : 1;
    const rx = radiusX * reach;
    const ry = radiusY * reach;
    const to = polar(angle, rx, ry);
    return node(branch, index, {
      ...to,
      labelWidth: crowded ? 104 : 150,
      path: curve(
        center,
        polar(angle - 0.5, rx * 0.4, ry * 0.4),
        polar(angle + 0.1, rx * 0.72, ry * 0.72),
        to
      ),
    });
  });

  return { height, center, nodes };
};

// branches: [{ count, text, ... }]. Each node gets its position, the curve from
// the centre, its dots and its label lines; other keys pass through.
export const mapLayout = (branches, width) => {
  const measured = Math.round(width) || DEFAULT_WIDTH;
  const place = measured < NARROW_WIDTH ? columns : circle;
  return { width: measured, ...place(branches, measured) };
};
