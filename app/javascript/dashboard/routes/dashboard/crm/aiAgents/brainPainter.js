// Draws the Cérebro on a canvas: a still picture (brain, tissue, links and
// neurons), painted once, and over it the synapses, painted on every frame.
import { BRAIN, random } from './brainLayout';

// The colours of the theme, read from the CSS variables of the screen.
const VARIABLES = ['--teal-9', '--blue-9', '--iris-9', '--violet-9'].concat(
  '--amber-9'
);
const FALLBACK = [
  '18 165 148',
  '0 144 255',
  '91 91 214',
  '110 86 207',
  '255 197 61',
];

export const readPalette = element => {
  const style = window.getComputedStyle(element);
  const tones = VARIABLES.map((name, index) =>
    (style.getPropertyValue(name).trim() || FALLBACK[index])
      .split(/[\s,]+/)
      .slice(0, 3)
      .join(',')
  );
  return { tones, dark: !!element.closest('.dark') };
};

export const rgba = (tone, alpha) => `rgba(${tone},${alpha})`;

// Point of a curve { from, control, to } at u (0 to 1).
export const along = ({ from, control, to }, u) => {
  const v = 1 - u;
  return [
    v * v * from[0] + 2 * v * u * control[0] + u * u * to[0],
    v * v * from[1] + 2 * v * u * control[1] + u * u * to[1],
  ];
};

const curve = (from, to, hub, bend) => {
  const mid = [(from[0] + to[0]) / 2, (from[1] + to[1]) / 2];
  return {
    from,
    to,
    control: [
      mid[0] + (hub.x - mid[0]) * bend - (to[1] - from[1]) * 0.12,
      mid[1] + (hub.y - mid[1]) * bend + (to[0] - from[0]) * 0.12,
    ],
  };
};

const nearest = (points, index, count) => {
  const [x, y] = points[index];
  const best = [];
  points.forEach(([px, py], other) => {
    if (other === index) return;
    const gap = (px - x) ** 2 + (py - y) ** 2;
    if (best.length === count && gap >= best[count - 1][0]) return;
    best.push([gap, other]);
    best.sort((a, b) => a[0] - b[0]);
    best.length = Math.min(best.length, count);
  });
  return best.map(([, other]) => other);
};

// All the ways a synapse can run.
//  links: [{ a, b, strength }] between items.
export const brainWiring = (layout, links) => {
  const { neurons, regions, tissue, hub } = layout;
  const neuronOf = new Map();
  neurons.forEach((neuron, index) => {
    if (neuron.item !== null) neuronOf.set(neuron.item, index);
  });

  const edges = [];
  const between = new Map();
  links.forEach(({ a, b, strength }) => {
    const from = neuronOf.get(a);
    const to = neuronOf.get(b);
    if (from === undefined || to === undefined) return;
    const one = neurons[from];
    const other = neurons[to];
    edges.push({
      ...curve([one.x, one.y], [other.x, other.y], hub, 0.14),
      kind: 'link',
      ends: [from, to],
      tones: [regions[one.region].tone, regions[other.region].tone],
      strength,
    });
    if (one.region === other.region) return;
    const pair = [one.region, other.region].sort((x, y) => x - y).join(':');
    between.set(pair, (between.get(pair) || 0) + strength);
  });

  // Between subjects: only the two strongest of each one.
  const kept = regions.map(() => 0);
  [...between.entries()]
    .sort((one, other) => other[1] - one[1])
    .forEach(([pair]) => {
      const [a, b] = pair.split(':').map(Number);
      if (kept[a] >= 2 || kept[b] >= 2) return;
      kept[a] += 1;
      kept[b] += 1;
      edges.push({
        ...curve(
          [regions[a].x, regions[a].y],
          [regions[b].x, regions[b].y],
          hub,
          0.55
        ),
        kind: 'tract',
        ends: [],
        tones: [regions[a].tone, regions[b].tone],
      });
    });

  regions.forEach((region, index) => {
    edges.push({
      ...curve([hub.x, hub.y], [region.x, region.y], hub, 0),
      kind: 'trunk',
      ends: [],
      region: index,
      tones: [0, region.tone],
    });
  });
  // Each neuron hangs from the middle of its subject.
  neurons.forEach((neuron, index) => {
    const region = regions[neuron.region];
    edges.push({
      ...curve([region.x, region.y], [neuron.x, neuron.y], hub, 0.05),
      kind: 'twig',
      ends: [index],
      region: neuron.region,
      tones: [region.tone, region.tone],
    });
  });

  // The tissue: each faint point reaches its two neighbours.
  const seen = new Set();
  tissue.forEach((point, index) => {
    nearest(tissue, index, 2).forEach(other => {
      const key = index < other ? `${index}:${other}` : `${other}:${index}`;
      if (seen.has(key)) return;
      seen.add(key);
      edges.push({
        ...curve(point, tissue[other], hub, 0),
        kind: 'tissue',
        ends: [],
        tones: [0, 0],
      });
    });
  });
  return edges;
};

// What stays bright when one neuron is picked.
export const focusOf = (edges, selected) => {
  if (selected === null) return null;
  const lit = new Set([selected]);
  edges.forEach(edge => {
    if (edge.kind !== 'link' || !edge.ends.includes(selected)) return;
    edge.ends.forEach(end => lit.add(end));
  });
  return lit;
};

const path = (ctx, points, scale, dx, dy, close) => {
  ctx.beginPath();
  points.forEach(([x, y], index) => {
    ctx[index ? 'lineTo' : 'moveTo'](dx + x * scale, dy + y * scale);
  });
  if (close) ctx.closePath();
};

const stroke = (ctx, edge, style, width, dash = []) => {
  ctx.beginPath();
  ctx.moveTo(...edge.from);
  ctx.quadraticCurveTo(...edge.control, ...edge.to);
  ctx.strokeStyle = style;
  ctx.lineWidth = width;
  ctx.setLineDash(dash);
  ctx.stroke();
  ctx.setLineDash([]);
};

// A soft light of each colour, drawn once and stamped wherever it is needed:
// far cheaper than a gradient per neuron and per pulse.
const SPRITE = 128;
const sprites = new Map();
const sprite = tone => {
  if (!sprites.has(tone)) {
    const image = document.createElement('canvas');
    image.width = SPRITE;
    image.height = SPRITE;
    const ctx = image.getContext('2d');
    const half = SPRITE / 2;
    const gradient = ctx.createRadialGradient(half, half, 0, half, half, half);
    gradient.addColorStop(0, rgba(tone, 1));
    gradient.addColorStop(1, rgba(tone, 0));
    ctx.fillStyle = gradient;
    ctx.fillRect(0, 0, SPRITE, SPRITE);
    sprites.set(tone, image);
  }
  return sprites.get(tone);
};

const glow = (ctx, x, y, r, tone, alpha) => {
  ctx.globalAlpha = alpha;
  ctx.drawImage(sprite(tone), x - r, y - r, r * 2, r * 2);
  ctx.globalAlpha = 1;
};

const dot = (ctx, x, y, r, style) => {
  ctx.fillStyle = style;
  ctx.beginPath();
  ctx.arc(x, y, r, 0, Math.PI * 2);
  ctx.fill();
};

const paintBrain = (ctx, layout, palette) => {
  const { tones, dark } = palette;
  const { scale, x, y } = layout.brain;
  const gradient = alpha => {
    const fill = ctx.createLinearGradient(
      x + 80 * scale,
      y + 200 * scale,
      x + 940 * scale,
      y + 560 * scale
    );
    [0, 1, 2, 3].forEach(index =>
      fill.addColorStop(index / 3, rgba(tones[index], alpha))
    );
    return fill;
  };
  const line = Math.max(1, scale * 3.2);

  glow(
    ctx,
    x + 500 * scale,
    y + 370 * scale,
    600 * scale,
    tones[2],
    dark ? 0.2 : 0.1
  );
  ctx.lineJoin = 'round';
  ctx.lineCap = 'round';
  [BRAIN.stem, BRAIN.cerebellum, BRAIN.cerebrum].forEach(shape => {
    path(ctx, shape, scale, x, y, true);
    ctx.fillStyle = dark ? '#10111f' : '#ffffff';
    ctx.fill();
    ctx.fillStyle = gradient(dark ? 0.17 : 0.13);
    ctx.fill();
    // A soft halo, then the sharp edge.
    [
      [line * 7, 0.07],
      [line * 3.5, 0.16],
      [line, dark ? 0.95 : 0.85],
    ].forEach(([width, alpha]) => {
      ctx.lineWidth = width;
      ctx.strokeStyle = gradient(alpha);
      ctx.stroke();
    });
  });

  ctx.save();
  path(ctx, BRAIN.cerebrum, scale, x, y, true);
  ctx.clip();
  layout.regions.forEach(region => {
    glow(
      ctx,
      region.x,
      region.y,
      190 * scale,
      tones[region.tone],
      dark ? 0.24 : 0.17
    );
  });
  BRAIN.sulci.forEach(fold => {
    path(ctx, fold, scale, x, y, false);
    ctx.strokeStyle = gradient(dark ? 0.2 : 0.1);
    ctx.lineWidth = line * 5;
    ctx.stroke();
    ctx.strokeStyle = gradient(dark ? 0.85 : 0.5);
    ctx.lineWidth = line * 1.5;
    ctx.stroke();
  });
  ctx.restore();

  ctx.save();
  path(ctx, BRAIN.cerebellum, scale, x, y, true);
  ctx.clip();
  BRAIN.folia.forEach(leaf => {
    path(ctx, leaf, scale, x, y, false);
    ctx.strokeStyle = gradient(dark ? 0.55 : 0.45);
    ctx.lineWidth = line * 0.8;
    ctx.stroke();
  });
  ctx.restore();
};

// The still picture. `selected` is a neuron or null.
export const paintStill = (ctx, layout, edges, palette, selected) => {
  const { tones, dark } = palette;
  const { neurons, regions, tissue, hub } = layout;
  const lit = focusOf(edges, selected);
  const faded = index => (lit && !lit.has(index) ? 0.25 : 1);

  paintBrain(ctx, layout, palette);

  // A thread from each label to the middle of its region.
  regions.forEach(region => {
    const [x, y] = region.label.anchor;
    const fill = ctx.createLinearGradient(x, y, region.x, region.y);
    fill.addColorStop(0, rgba(tones[region.tone], 0.55));
    fill.addColorStop(1, rgba(tones[region.tone], 0.25));
    ctx.beginPath();
    ctx.moveTo(x, y);
    ctx.quadraticCurveTo(x, (y + region.y) / 2, region.x, region.y);
    ctx.strokeStyle = fill;
    ctx.lineWidth = 1;
    ctx.setLineDash(region.attention ? [3, 3] : []);
    ctx.stroke();
    ctx.setLineDash([]);
    dot(ctx, region.x, region.y, 1.8, rgba(tones[region.tone], 0.9));
  });

  const next = random(11);
  // The more pieces, the finer the threads, so it never turns into a knot.
  const thin = Math.max(0.55, Math.min(1, Math.sqrt(110 / neurons.length)));
  edges.forEach(edge => {
    const [one, other] = edge.tones;
    if (edge.kind === 'tissue') {
      stroke(ctx, edge, rgba(tones[2], dark ? 0.17 : 0.14), 0.6);
    } else if (edge.kind === 'trunk') {
      const attention = regions[edge.region].attention;
      const alpha = lit ? 0.12 : 0.32;
      stroke(
        ctx,
        edge,
        rgba(tones[other], alpha),
        1.6,
        attention ? [4, 4] : []
      );
    } else if (edge.kind === 'twig') {
      stroke(
        ctx,
        edge,
        rgba(tones[other], (lit ? 0.08 : 0.26 * thin) * faded(edge.ends[0])),
        0.8
      );
    } else if (edge.kind === 'tract') {
      const fill = ctx.createLinearGradient(...edge.from, ...edge.to);
      fill.addColorStop(0, rgba(tones[one], lit ? 0.14 : 0.55));
      fill.addColorStop(1, rgba(tones[other], lit ? 0.14 : 0.55));
      stroke(ctx, edge, fill, 2.2);
    }
  });
  edges
    .filter(edge => edge.kind === 'link')
    .forEach(edge => {
      const [one, other] = edge.tones;
      const picked = lit && edge.ends.includes(selected);
      // Across subjects the thread is fainter, so the regions stay clear.
      const across =
        neurons[edge.ends[0]].region !== neurons[edge.ends[1]].region;
      let alpha = (across ? 0.3 : 0.65) * thin;
      if (lit) alpha = picked ? 1 : 0.08;
      const fill = ctx.createLinearGradient(...edge.from, ...edge.to);
      fill.addColorStop(0, rgba(tones[one], alpha));
      fill.addColorStop(1, rgba(tones[other], alpha));
      stroke(ctx, edge, fill, picked ? 2.4 : 1.1);
    });

  tissue.forEach(([x, y]) => {
    dot(
      ctx,
      x,
      y,
      0.7 + next() * 0.9,
      rgba(tones[Math.floor(next() * 4)], dark ? 0.55 : 0.45)
    );
  });

  neurons.forEach((neuron, index) => {
    const { x, y, r } = neuron;
    const region = regions[neuron.region];
    const tone = tones[region.tone];
    const alpha = faded(index) * (neuron.dimmed ? 0.45 : 1);
    glow(ctx, x, y, r * 3.6, tone, (dark ? 0.6 : 0.4) * alpha);
    dot(ctx, x, y, r, rgba(tone, alpha));
    dot(ctx, x, y, r * 0.45, `rgba(255,255,255,${0.95 * alpha})`);
    if (index === selected) {
      ctx.strokeStyle = dark ? '#fff' : rgba(tone, 1);
      ctx.lineWidth = 1.8;
      ctx.beginPath();
      ctx.arc(x, y, r + 5, 0, Math.PI * 2);
      ctx.stroke();
    }
  });

  glow(ctx, hub.x, hub.y, hub.r * 2.1, tones[2], dark ? 0.55 : 0.32);
};

// The synapses: pulses of light that run the edges and light up what they
// reach, which may fire the next one.
export const createSynapses = (layout, edges, selected, count) => {
  const next = random(23);
  const lit = focusOf(edges, selected);
  // With a neuron picked, only what reaches it fires: its links, its thread
  // and the trunk of its subject, so one with no link still lives.
  const region = lit ? layout.neurons[selected].region : null;
  const usable = edges.filter(edge => {
    if (!lit) return true;
    if (edge.kind === 'trunk') return edge.region === region;
    return ['link', 'twig'].includes(edge.kind) && edge.ends.includes(selected);
  });
  // How often each kind fires.
  const WEIGHTS = { link: 7, tract: 9, trunk: 5, twig: 1, tissue: 0.25 };
  if (lit) WEIGHTS.twig = 7;
  let sum = 0;
  const ladder = usable.map(edge => {
    sum += WEIGHTS[edge.kind];
    return sum;
  });
  const pick = () => {
    const at = next() * sum;
    let low = 0;
    let high = ladder.length - 1;
    while (low < high) {
      const middle = Math.floor((low + high) / 2);
      if (ladder[middle] < at) low = middle + 1;
      else high = middle;
    }
    return usable[low];
  };

  const pulses = [];
  const flashes = [];
  const fire = (edge = pick(), backwards = next() < 0.5, age = 0) => {
    const length = Math.hypot(
      edge.to[0] - edge.from[0],
      edge.to[1] - edge.from[1]
    );
    pulses.push({
      edge,
      backwards,
      age,
      life: Math.max(0.7, Math.min(1.9, length / 75)),
    });
  };
  const wanted = usable.length
    ? Math.min(count, lit ? usable.length * 2 : count)
    : 0;
  for (let i = 0; i < wanted; i += 1) {
    fire(undefined, undefined, 0);
    pulses[i].age = next() * pulses[i].life;
  }

  const step = seconds => {
    for (let i = flashes.length - 1; i >= 0; i -= 1) {
      flashes[i].age += seconds;
      if (flashes[i].age > 0.6) flashes.splice(i, 1);
    }
    for (let i = pulses.length - 1; i >= 0; i -= 1) {
      const pulse = pulses[i];
      pulse.age += seconds;
      if (pulse.age >= pulse.life) {
        pulses.splice(i, 1);
        const { edge, backwards } = pulse;
        const end = backwards ? edge.from : edge.to;
        flashes.push({
          at: end,
          tone: edge.tones[backwards ? 0 : 1],
          size: edge.kind === 'tissue' ? 6 : 13,
          age: 0,
        });
        fire();
      }
    }
  };

  const paint = (ctx, palette) => {
    const { tones, dark } = palette;
    const bright = dark ? '255,255,255' : null;
    ctx.globalCompositeOperation = dark ? 'lighter' : 'source-over';
    ctx.lineCap = 'round';
    pulses.forEach(({ edge, backwards, age, life }) => {
      const head = age / life;
      const tone = tones[edge.tones[backwards ? 0 : 1]];
      const small = edge.kind === 'tissue' ? 0.6 : 1;
      const at = u => along(edge, backwards ? 1 - u : u);
      const TAIL = 7;
      for (let part = 0; part < TAIL; part += 1) {
        const from = Math.max(0, head - 0.34 * (1 - part / TAIL));
        const to = Math.max(0, head - 0.34 * (1 - (part + 1) / TAIL));
        ctx.beginPath();
        ctx.moveTo(...at(from));
        ctx.lineTo(...at(to));
        ctx.strokeStyle = rgba(tone, ((part + 1) / TAIL) * 0.95);
        ctx.lineWidth = (0.8 + (2.2 * (part + 1)) / TAIL) * small;
        ctx.stroke();
      }
      const [x, y] = at(head);
      glow(ctx, x, y, 9 * small, tone, 0.9);
      dot(ctx, x, y, 1.6 * small, rgba(bright || tone, 1));
    });
    flashes.forEach(({ at, tone, size, age }) => {
      if (!dark && size < 10) return;
      const fade = 1 - age / 0.6;
      // On a light page a full flash reads as a stain.
      const strength = dark ? fade : fade * 0.45;
      const reach = size * (1.3 - fade * 0.3);
      glow(ctx, at[0], at[1], reach, tones[tone], strength);
    });
    ctx.globalCompositeOperation = 'source-over';
  };

  return { step, paint, pulses };
};
