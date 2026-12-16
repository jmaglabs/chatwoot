// Adapts an HTML email, written for a white page, to the dark theme: light
// backgrounds go transparent, dark text falls back to the theme's light text,
// dark borders get a visible gray. Brand colors (mid tones), links and images
// are kept; images are never inverted.

const NAMED_COLORS = {
  white: [255, 255, 255],
  black: [0, 0, 0],
  snow: [255, 250, 250],
  ivory: [255, 255, 240],
  whitesmoke: [245, 245, 245],
  gainsboro: [220, 220, 220],
  lightgray: [211, 211, 211],
  lightgrey: [211, 211, 211],
  silver: [192, 192, 192],
  gray: [128, 128, 128],
  grey: [128, 128, 128],
  dimgray: [105, 105, 105],
  dimgrey: [105, 105, 105],
  darkgray: [169, 169, 169],
  darkgrey: [169, 169, 169],
  navy: [0, 0, 128],
  darkblue: [0, 0, 139],
  blue: [0, 0, 255],
  windowtext: [0, 0, 0],
  window: [255, 255, 255],
};

// Background lighter than this disappears; text darker than this is dropped.
const LIGHT_BACKGROUND = 0.6;
const DARK_TEXT = 0.2;
const DARK_BORDER = 0.12;
export const DARK_BORDER_REPLACEMENT = '#5b6270';

const COLOR_TOKEN = /#[0-9a-f]{3,8}\b|rgba?\([^)]*\)|\b[a-z]+\b(?![-(])/gi;

const hexToRgb = hex => {
  let value = hex.slice(1);
  if (value.length === 3 || value.length === 4) {
    value = value
      .slice(0, 3)
      .split('')
      .map(c => c + c)
      .join('');
  }
  if (value.length !== 6 && value.length !== 8) return null;
  return [0, 2, 4].map(i => parseInt(value.slice(i, i + 2), 16));
};

export const parseColor = raw => {
  const value = String(raw || '')
    .trim()
    .toLowerCase();
  if (!value) return null;
  if (value.startsWith('#')) return hexToRgb(value);
  const rgb = value.match(/^rgba?\(([^)]*)\)$/);
  if (rgb) {
    const parts = rgb[1].split(/[\s,/]+/).filter(Boolean);
    if (parts.length < 3) return null;
    const alpha = parts[3] === undefined ? 1 : parseFloat(parts[3]);
    if (alpha === 0) return null;
    const channels = parts
      .slice(0, 3)
      .map(part =>
        part.endsWith('%') ? (parseFloat(part) * 255) / 100 : parseFloat(part)
      );
    return channels.some(Number.isNaN) ? null : channels;
  }
  return NAMED_COLORS[value] || null;
};

// Relative luminance (WCAG), 0 = black, 1 = white.
export const luminance = rgb => {
  const [r, g, b] = rgb.map(channel => {
    const c = channel / 255;
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};

const isLight = (raw, threshold) => {
  const rgb = parseColor(raw);
  return rgb ? luminance(rgb) >= threshold : false;
};

const isDark = (raw, threshold) => {
  const rgb = parseColor(raw);
  return rgb ? luminance(rgb) <= threshold : false;
};

const replaceColorTokens = (value, test, replacement) =>
  value.replace(COLOR_TOKEN, token => (test(token) ? replacement : token));

// Rewrites one CSS declaration; returns null to drop it.
const adaptDeclaration = (property, value) => {
  const prop = property.trim().toLowerCase();
  if (prop === 'color') {
    return isDark(value.replace(/!important/i, ''), DARK_TEXT) ? null : value;
  }
  if (prop === 'background-color') {
    return isLight(value.replace(/!important/i, ''), LIGHT_BACKGROUND)
      ? null
      : value;
  }
  if (prop === 'background') {
    return replaceColorTokens(
      value,
      token => isLight(token, LIGHT_BACKGROUND),
      'transparent'
    );
  }
  if (/^border(-(top|right|bottom|left))?(-color)?$/.test(prop)) {
    return replaceColorTokens(
      value,
      token => isDark(token, DARK_BORDER),
      DARK_BORDER_REPLACEMENT
    );
  }
  return value;
};

export const adaptStyleDeclarations = (style = '') =>
  String(style)
    .split(';')
    .map(declaration => {
      const index = declaration.indexOf(':');
      if (index === -1) return declaration.trim();
      const property = declaration.slice(0, index);
      const value = declaration.slice(index + 1);
      const adapted = adaptDeclaration(property, value);
      return adapted === null ? '' : `${property.trim()}:${adapted.trim()}`;
    })
    .filter(Boolean)
    .join('; ');

// <style> blocks: adapt the declarations inside each rule body.
const adaptStyleSheet = css =>
  String(css).replace(/\{([^{}]*)\}/g, (_, body) => {
    const adapted = adaptStyleDeclarations(body);
    return `{${adapted}}`;
  });

const adaptElement = element => {
  const style = element.getAttribute('style');
  if (style !== null) {
    const adapted = adaptStyleDeclarations(style);
    if (adapted) element.setAttribute('style', adapted);
    else element.removeAttribute('style');
  }
  const bgcolor = element.getAttribute('bgcolor');
  if (bgcolor !== null && isLight(bgcolor, LIGHT_BACKGROUND)) {
    element.removeAttribute('bgcolor');
  }
  if (element.tagName === 'FONT') {
    const color = element.getAttribute('color');
    if (color !== null && isDark(color, DARK_TEXT)) {
      element.removeAttribute('color');
    }
  }
  if (element.tagName === 'BODY') {
    ['text', 'link', 'vlink', 'alink'].forEach(attribute => {
      const color = element.getAttribute(attribute);
      if (color !== null && isDark(color, DARK_TEXT)) {
        element.removeAttribute(attribute);
      }
    });
  }
};

export const adaptEmailHtmlForDark = html => {
  if (!html || typeof DOMParser === 'undefined') return html || '';
  const doc = new DOMParser().parseFromString(html, 'text/html');
  doc.querySelectorAll('style').forEach(style => {
    style.textContent = adaptStyleSheet(style.textContent);
  });
  doc.querySelectorAll('*').forEach(adaptElement);
  return doc.documentElement.outerHTML;
};
