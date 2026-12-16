import {
  adaptEmailHtmlForDark,
  adaptStyleDeclarations,
  DARK_BORDER_REPLACEMENT,
  luminance,
  parseColor,
} from '../darkEmail';

const adapt = html => {
  const doc = new DOMParser().parseFromString(
    adaptEmailHtmlForDark(html),
    'text/html'
  );
  return doc.body;
};

describe('parseColor', () => {
  it('reads hex, rgb and named colors', () => {
    expect(parseColor('#fff')).toEqual([255, 255, 255]);
    expect(parseColor('#1F1F1F')).toEqual([31, 31, 31]);
    expect(parseColor('rgb(0, 0, 0)')).toEqual([0, 0, 0]);
    expect(parseColor('rgba(255,255,255,0.9)')).toEqual([255, 255, 255]);
    expect(parseColor('White')).toEqual([255, 255, 255]);
  });

  it('ignores unknown and fully transparent values', () => {
    expect(parseColor('var(--x)')).toBeNull();
    expect(parseColor('hsl(0 0% 100%)')).toBeNull();
    expect(parseColor('rgba(0,0,0,0)')).toBeNull();
    expect(parseColor('')).toBeNull();
  });

  it('computes luminance from black to white', () => {
    expect(luminance([0, 0, 0])).toBe(0);
    expect(luminance([255, 255, 255])).toBeCloseTo(1);
  });
});

describe('adaptStyleDeclarations', () => {
  it('drops dark text and light backgrounds', () => {
    expect(
      adaptStyleDeclarations(
        'color:#333; background-color:#ffffff; font-size:14px'
      )
    ).toBe('font-size:14px');
  });

  it('keeps brand colors', () => {
    expect(
      adaptStyleDeclarations('color:#ffffff; background-color:#1f93ff')
    ).toBe('color:#ffffff; background-color:#1f93ff');
    expect(adaptStyleDeclarations('color:#e8590c')).toBe('color:#e8590c');
  });

  it('keeps images in the background shorthand', () => {
    expect(
      adaptStyleDeclarations(
        'background:#fff url(https://x.com/a.png) no-repeat'
      )
    ).toBe('background:transparent url(https://x.com/a.png) no-repeat');
  });

  it('turns dark borders into a visible gray', () => {
    expect(adaptStyleDeclarations('border:1px solid #000')).toBe(
      `border:1px solid ${DARK_BORDER_REPLACEMENT}`
    );
    expect(adaptStyleDeclarations('border-bottom-color:#dddddd')).toBe(
      'border-bottom-color:#dddddd'
    );
  });
});

describe('adaptEmailHtmlForDark', () => {
  it('neutralizes a newsletter written for a white page', () => {
    const body = adapt(
      '<html><head><style>.wrap{background-color:#ffffff;color:#222222}' +
        '.cta{background:#1f93ff;color:#fff}</style></head>' +
        '<body bgcolor="#ffffff" text="#000000">' +
        '<table bgcolor="white" style="border:1px solid black">' +
        '<tr><td><font color="#333333">Olá</font>' +
        '<a href="https://x.com" style="color:#0000ee">Link</a>' +
        '<img src="https://x.com/logo.png" alt="Logo"></td></tr></table>' +
        '</body></html>'
    );

    expect(body.hasAttribute('bgcolor')).toBe(false);
    expect(body.hasAttribute('text')).toBe(false);
    const table = body.querySelector('table');
    expect(table.hasAttribute('bgcolor')).toBe(false);
    expect(table.getAttribute('style')).toContain(DARK_BORDER_REPLACEMENT);
    expect(body.querySelector('font').hasAttribute('color')).toBe(false);
    expect(body.querySelector('a').hasAttribute('style')).toBe(false);
    expect(body.querySelector('img').getAttribute('src')).toBe(
      'https://x.com/logo.png'
    );
    const css = body.ownerDocument.querySelector('style').textContent;
    expect(css).not.toContain('#ffffff');
    expect(css).not.toContain('#222222');
    expect(css).toContain('background:#1f93ff');
  });

  it('keeps colored text that is readable on dark', () => {
    const body = adapt('<p style="color:#f5a623">Promoção</p>');
    expect(body.querySelector('p').getAttribute('style')).toBe('color:#f5a623');
  });

  it('returns empty html untouched', () => {
    expect(adaptEmailHtmlForDark('')).toBe('');
  });
});
