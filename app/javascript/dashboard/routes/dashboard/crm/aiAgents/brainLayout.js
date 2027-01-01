// The geometry of the Cérebro map: our own drawing of a brain seen from the
// side (the forehead on the left), one region of it per subject, one neuron
// per piece and the labels around. Everything here is plain numbers.

// The brain is drawn in a box of 1000 x 760 and scaled to the screen.
const BOX = { x: 45, y: 30, width: 925, height: 735 };

const CEREBRUM = [
  [78, 385],
  [92, 290],
  [150, 195],
  [250, 115],
  [380, 68],
  [525, 55],
  [665, 75],
  [785, 135],
  [880, 225],
  [935, 335],
  [938, 425],
  [895, 500],
  [815, 532],
  [735, 525],
  [660, 540],
  [590, 592],
  [490, 628],
  [380, 632],
  [290, 600],
  [252, 552],
  [268, 505],
  [218, 488],
  [138, 470],
  [92, 435],
];
const CEREBELLUM = [
  [650, 570],
  [722, 530],
  [828, 525],
  [908, 550],
  [925, 603],
  [885, 660],
  [802, 690],
  [712, 672],
  [655, 628],
];
const STEM = [
  [575, 560],
  [690, 585],
  [682, 660],
  [706, 742],
  [668, 760],
  [636, 752],
  [618, 678],
  [565, 622],
];
// The folds of the surface.
const SULCI = [
  [
    [492, 66],
    [470, 130],
    [505, 190],
    [455, 255],
    [462, 325],
  ],
  [
    [268, 500],
    [355, 462],
    [440, 448],
    [530, 402],
    [630, 382],
    [690, 338],
  ],
  [
    [145, 292],
    [215, 262],
    [252, 205],
    [340, 190],
    [420, 140],
  ],
  [
    [112, 385],
    [190, 355],
    [262, 368],
    [325, 315],
    [410, 318],
  ],
  [
    [382, 82],
    [360, 150],
    [392, 222],
    [362, 300],
    [372, 390],
  ],
  [
    [590, 68],
    [578, 140],
    [612, 205],
    [568, 262],
    [578, 328],
  ],
  [
    [628, 205],
    [700, 232],
    [762, 205],
    [850, 252],
  ],
  [
    [782, 148],
    [752, 232],
    [790, 300],
    [752, 365],
  ],
  [
    [322, 545],
    [415, 530],
    [505, 540],
    [580, 488],
    [672, 470],
    [730, 420],
  ],
  [
    [370, 597],
    [450, 578],
    [520, 594],
    [610, 540],
    [720, 505],
    [800, 462],
  ],
  [
    [822, 340],
    [865, 395],
    [835, 450],
    [905, 470],
  ],
  [
    [255, 420],
    [330, 405],
    [405, 418],
  ],
  [
    [655, 130],
    [690, 160],
    [745, 150],
  ],
  [
    [665, 290],
    [712, 315],
    [715, 365],
    [690, 420],
  ],
];
const FOLIA = [552, 576, 600, 624, 648, 668].map(y => [
  [640, y - 8],
  [720, y + 6],
  [800, y + 10],
  [940, y - 22],
]);

// A smooth line through the points (Catmull-Rom).
const spline = (points, closed, steps) => {
  const size = points.length;
  const at = index =>
    closed
      ? points[(index + size) % size]
      : points[Math.max(0, Math.min(size - 1, index))];
  const line = [];
  const segments = closed ? size : size - 1;
  for (let i = 0; i < segments; i += 1) {
    const [p0, p1, p2, p3] = [at(i - 1), at(i), at(i + 1), at(i + 2)];
    for (let step = 0; step < steps; step += 1) {
      const u = step / steps;
      const blend = axis =>
        0.5 *
        (2 * p1[axis] +
          (p2[axis] - p0[axis]) * u +
          (2 * p0[axis] - 5 * p1[axis] + 4 * p2[axis] - p3[axis]) * u * u +
          (3 * p1[axis] - p0[axis] - 3 * p2[axis] + p3[axis]) * u * u * u);
      line.push([blend(0), blend(1)]);
    }
  }
  if (!closed) line.push(points[size - 1]);
  return line;
};

// The bumps of the gyri on the edge of a closed line, outwards.
const scallop = (line, spacing, height) => {
  let walked = 0;
  return line.map((point, index) => {
    const before = line[(index - 1 + line.length) % line.length];
    const after = line[(index + 1) % line.length];
    walked += Math.hypot(point[0] - before[0], point[1] - before[1]);
    const dx = after[0] - before[0];
    const dy = after[1] - before[1];
    const length = Math.hypot(dx, dy) || 1;
    const bump =
      height * Math.sqrt(Math.abs(Math.sin((Math.PI * walked) / spacing)));
    return [point[0] + (dy / length) * bump, point[1] - (dx / length) * bump];
  });
};

// A fold wanders a little to each side of its path.
const wander = (line, height) =>
  line.map((point, index) => {
    const after = line[Math.min(line.length - 1, index + 1)];
    const before = line[Math.max(0, index - 1)];
    const dx = after[0] - before[0];
    const dy = after[1] - before[1];
    const length = Math.hypot(dx, dy) || 1;
    // Two waves of different lengths, so no fold looks like a ruler wave.
    const offset =
      (Math.sin(index * 0.42) + 0.45 * Math.sin(index * 0.97)) * height;
    return [
      point[0] - (dy / length) * offset,
      point[1] + (dx / length) * offset,
    ];
  });

export const BRAIN = {
  cerebrum: scallop(spline(CEREBRUM, true, 16), 74, 13),
  cerebellum: scallop(spline(CEREBELLUM, true, 12), 30, 4),
  stem: spline(STEM, true, 8),
  sulci: SULCI.map(points => wander(spline(points, false, 14), 7)),
  folia: FOLIA.map(points => spline(points, false, 10)),
};

export const insidePolygon = ([x, y], polygon) => {
  let inside = false;
  for (let i = 0, j = polygon.length - 1; i < polygon.length; j = i, i += 1) {
    const [xi, yi] = polygon[i];
    const [xj, yj] = polygon[j];
    if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) {
      inside = !inside;
    }
  }
  return inside;
};

// Always the same "random", so the map does not move between two visits.
export const random = seed => {
  let state = seed;
  return () => {
    state = (state * 9301 + 49297) % 233280;
    return state / 233280;
  };
};

// Where the centre of the Cérebro sits, and how far the neurons keep from it.
const HUB = [500, 362];
// Where regions start, the ones far apart first.
const SEEDS = [
  [235, 300],
  [775, 300],
  [480, 160],
  [400, 530],
  [800, 605],
  [690, 470],
  [185, 420],
  [330, 180],
  [650, 170],
  [860, 420],
  [300, 420],
  [650, 270],
  [540, 540],
];

const distance = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);

// Evenly spread places inside the brain, a bit more than there are pieces.
const places = (wanted, hubRadius) => {
  const spacing = Math.sqrt(380000 / (wanted * 0.866));
  const next = random(7);
  const inside = point =>
    insidePolygon(point, BRAIN.cerebrum) ||
    insidePolygon(point, BRAIN.cerebellum);
  const found = [];
  let row = 0;
  for (let y = 60; y < 700; y += spacing * 0.866, row += 1) {
    for (let x = 70 + (row % 2) * (spacing / 2); x < 950; x += spacing) {
      const point = [
        x + (next() - 0.5) * spacing * 0.6,
        y + (next() - 0.5) * spacing * 0.6,
      ];
      const [px, py] = point;
      const clear = [
        [px - 16, py],
        [px + 16, py],
        [px, py - 16],
        [px, py + 16],
      ].every(inside);
      if (clear && distance(point, HUB) > hubRadius) found.push(point);
    }
  }
  return found;
};

// Shares the places among the branches, each one growing around its seed and
// getting room for what it has.
const share = (points, branches, seeds) => {
  const floor = Math.max(
    4,
    branches.reduce((sum, branch) => sum + branch.count, 0) * 0.07
  );
  const weight = branches.map(branch => branch.count + floor);
  const all = weight.reduce((sum, value) => sum + value, 0);
  const quota = weight.map(value => Math.ceil((value / all) * points.length));
  const regions = branches.map(() => []);
  const pairs = [];
  points.forEach((point, p) => {
    seeds.forEach((seed, r) => {
      pairs.push([distance(point, seed), p, r]);
    });
  });
  pairs.sort((one, other) => one[0] - other[0]);
  const taken = new Set();
  pairs.forEach(([, p, r]) => {
    if (taken.has(p) || regions[r].length >= quota[r]) return;
    taken.add(p);
    regions[r].push(points[p]);
  });
  return regions;
};

// `count` of the places of a region, as far from each other as they can be.
const spread = (points, count, seed) => {
  if (!points.length) return [];
  const gap = points.map(point => distance(point, seed));
  let pick = gap.indexOf(Math.min(...gap));
  gap.fill(Infinity);
  const chosen = [];
  while (chosen.length < Math.min(count, points.length)) {
    chosen.push(pick);
    let best = 0;
    for (let i = 0; i < points.length; i += 1) {
      gap[i] = Math.min(gap[i], distance(points[i], points[pick]));
      if (gap[i] > gap[best]) best = i;
    }
    pick = best;
  }
  return chosen.map(index => points[index]);
};

export const NARROW_WIDTH = 560;
const ROW_HEIGHT = 46;
const PER_ROW = 3;
const SIDE_WIDTH = 140;
const MAX_BRAIN_WIDTH = 640;

const chunks = (list, size) =>
  list.length ? [list.slice(0, size), ...chunks(list.slice(size), size)] : [];

// Labels above and below the brain (phones) or on its two sides.
const placeLabels = (regions, width) => {
  if (width < NARROW_WIDTH) {
    const byHeight = [...regions].sort((a, b) => a.seed[1] - b.seed[1]);
    const half = Math.ceil(byHeight.length / 2);
    const rows = list =>
      chunks(
        [...list].sort((a, b) => a.seed[0] - b.seed[0]),
        PER_ROW
      );
    const top = rows(byHeight.slice(0, half));
    const bottom = rows(byHeight.slice(half));
    const brainWidth = width - 8;
    const scale = brainWidth / BOX.width;
    const brain = {
      scale,
      x: 4 - BOX.x * scale,
      y: top.length * ROW_HEIGHT + 10 - BOX.y * scale,
    };
    const bottomY = top.length * ROW_HEIGHT + 20 + BOX.height * scale;
    const column = width / PER_ROW;
    const put = (list, y, above) =>
      list.forEach((region, index) => {
        const x = width / 2 + (index - (list.length - 1) / 2) * column;
        region.label = {
          x,
          y,
          width: column - 6,
          anchor: [x, above ? y + 17 : y - 17],
        };
      });
    top.forEach((list, row) =>
      put(list, row * ROW_HEIGHT + ROW_HEIGHT / 2, true)
    );
    bottom.forEach((list, row) =>
      put(list, bottomY + row * ROW_HEIGHT + ROW_HEIGHT / 2, false)
    );
    return { brain, height: bottomY + bottom.length * ROW_HEIGHT + 4 };
  }

  const brainWidth = Math.min(width - SIDE_WIDTH * 2 - 16, MAX_BRAIN_WIDTH);
  const scale = brainWidth / BOX.width;
  const byWidth = [...regions].sort((a, b) => a.seed[0] - b.seed[0]);
  const half = Math.ceil(byWidth.length / 2);
  const sides = [byWidth.slice(0, half), byWidth.slice(half)];
  const height = Math.max(
    BOX.height * scale + 32,
    half * (ROW_HEIGHT + 8) + 24
  );
  const brain = {
    scale,
    x: width / 2 - brainWidth / 2 - BOX.x * scale,
    y: (height - BOX.height * scale) / 2 - BOX.y * scale,
  };
  sides.forEach((list, side) => {
    const step = height / (list.length + 1);
    [...list]
      .sort((a, b) => a.seed[1] - b.seed[1])
      .forEach((region, index) => {
        const x = side ? width - SIDE_WIDTH / 2 - 4 : SIDE_WIDTH / 2 + 4;
        const y = step * (index + 1);
        const edge = SIDE_WIDTH / 2 - 8;
        region.label = {
          x,
          y,
          width: SIDE_WIDTH - 12,
          anchor: [side ? x - edge : x + edge, y],
        };
      });
  });
  return { brain, height };
};

// branches: [{ id, count, tone, attention }]; items: [{ branch }].
// Returns screen coordinates for a map of the given width.
export const brainLayout = ({ branches, items, width }) => {
  const drawn = branches.slice(0, SEEDS.length);
  // Left to right in the order of the list, so the colours flow.
  const seeds = SEEDS.slice(0, drawn.length).sort((a, b) => a[0] - b[0]);
  const regions = drawn.map((branch, index) => ({
    ...branch,
    seed: seeds[index],
  }));
  const { brain, height } = placeLabels(regions, width);
  const screen = ([x, y]) => [
    brain.x + x * brain.scale,
    brain.y + y * brain.scale,
  ];

  const hubRadius = Math.max(23, Math.min(34, 72 * brain.scale));
  const keepOut = (hubRadius + 9) / brain.scale;
  const total = drawn.reduce((sum, branch) => sum + branch.count, 0);
  const points = places(Math.max(240, total * 1.8), keepOut);
  const shared = drawn.length ? share(points, drawn, seeds) : [];

  const growth = Math.max(1, Math.min(1.35, brain.scale / 0.34));
  let size = 2.3;
  if (total <= 30) size = 4.4;
  else if (total <= 80) size = 3.6;
  else if (total <= 160) size = 2.9;
  const radius = size * growth;

  const neurons = [];
  const used = new Set();
  regions.forEach((region, r) => {
    const own = items
      .map((item, index) => ({ item, index }))
      .filter(({ item }) => item.branch === region.id);
    // What waits for approval has no item to open: a few sparks stand for it.
    const count = region.attention ? Math.min(region.count, 12) : own.length;
    const chosen = spread(shared[r], count, region.seed);
    chosen.forEach((point, position) => {
      used.add(point);
      const [x, y] = screen(point);
      neurons.push({
        x,
        y,
        r: radius,
        region: r,
        item: region.attention ? null : own[position].index,
      });
    });
    const inRegion = chosen.length ? chosen : [region.seed];
    const mean = axis =>
      inRegion.reduce((sum, point) => sum + point[axis], 0) / inRegion.length;
    [region.x, region.y] = screen([mean(0), mean(1)]);
  });

  const [hx, hy] = screen(HUB);
  return {
    width,
    height: Math.round(height),
    brain,
    hub: { x: hx, y: hy, r: hubRadius },
    regions,
    neurons,
    // The rest of the places: the faint tissue around the neurons.
    tissue: points.filter(point => !used.has(point)).map(screen),
  };
};
