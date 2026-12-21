import {
  formatCoordinates,
  mapUrl,
  parseMapInput,
  shareKindsFor,
} from '../helpers';

const SE = { latitude: -23.5505, longitude: -46.6333 };

describe('parseMapInput', () => {
  it.each([
    ['-23.5505, -46.6333'],
    ['-23.5505,-46.6333'],
    [' (-23.5505, -46.6333) '],
    ['-23.5505 -46.6333'],
    ['-23,5505, -46,6333'],
    ['-23,5505; -46,6333'],
    ['−23.5505, −46.6333'],
    ['23.5505° S, 46.6333° W'],
    ['23.5505°S 46.6333°O'],
    ['23°33\'01.8"S 46°37\'59.88"W'],
  ])('reads the coordinates %s', text => {
    expect(parseMapInput(text)).toEqual(SE);
  });

  it.each([
    ['https://www.google.com/maps?q=-23.5505,-46.6333'],
    ['https://maps.google.com/?q=loc:-23.5505,-46.6333'],
    ['https://www.google.com/maps/search/?api=1&query=-23.5505%2C-46.6333'],
    ['https://www.google.com/maps/dir/?api=1&destination=-23.5505,-46.6333'],
    ['https://www.google.com/maps/search/-23.5505,+-46.6333?entry=tts'],
    ['https://www.google.com.br/maps/@-23.5505,-46.6333,17z'],
    ['www.google.com/maps/@-23.5505,-46.6333,17z'],
    [
      "https://www.google.com/maps/place/23%C2%B033'01.8%22S+46%C2%B037'59.88%22W/@1.5,2.5,17z",
    ],
  ])('reads the link %s', text => {
    expect(parseMapInput(text)).toEqual({ ...SE, name: '' });
  });

  it('prefers the pin to the middle of the screen and reads the name', () => {
    expect(
      parseMapInput(
        'https://www.google.com/maps/place/Pra%C3%A7a+da+S%C3%A9/@-23.1,-46.1,17z/data=!3m1!4b1!4m6!3m5!1s0x94!8m2!3d-23.5505!4d-46.6333!16zL'
      )
    ).toEqual({ ...SE, name: 'Praça da Sé' });
  });

  it('leaves the short links to the server', () => {
    expect(parseMapInput('https://maps.app.goo.gl/AbC?g_st=iw')).toEqual({
      shortLink: 'https://maps.app.goo.gl/AbC?g_st=iw',
    });
    expect(parseMapInput('http://goo.gl/maps/xyz')).toEqual({
      shortLink: 'https://goo.gl/maps/xyz',
    });
    expect(parseMapInput('maps.app.goo.gl/AbC').shortLink).toBe(
      'https://maps.app.goo.gl/AbC'
    );
  });

  it('tells what is wrong', () => {
    expect(parseMapInput('  ')).toBeNull();
    expect(parseMapInput('Rua das Flores, 100').error).toBe('NOT_FOUND');
    expect(parseMapInput('91, 10').error).toBe('OUT_OF_RANGE');
    expect(parseMapInput('10, -180.5').error).toBe('OUT_OF_RANGE');
    expect(
      parseMapInput('https://www.google.com/maps/place/Loja/data=!4m2').error
    ).toBe('LINK_WITHOUT_COORDINATES');
    expect(parseMapInput('https://www.google.com/maps?q=91,10').error).toBe(
      'OUT_OF_RANGE'
    );
    expect(
      parseMapInput('https://www.google.com/maps/place/%E0%A4%A').error
    ).toBe('LINK_WITHOUT_COORDINATES');
  });
});

it('shows short coordinates and links to the exact point', () => {
  const position = { latitude: -23.55051234567, longitude: -46.6 };
  expect(formatCoordinates(position)).toBe('-23.550512, -46.6');
  expect(mapUrl(position)).toBe(
    'https://maps.google.com/?q=-23.55051234567,-46.6'
  );
});

// Same table as spec/services/shared_attachments_spec.rb.
it.each([
  ['Whatsapp', { provider: 'whatsapp_cloud' }, ['location', 'contact']],
  ['Whatsapp', { provider: 'waha' }, ['location', 'contact']],
  ['Whatsapp', { provider: 'evolution' }, ['location', 'contact']],
  ['Whatsapp', { provider: 'uazapi' }, ['location', 'contact']],
  ['Whatsapp', { provider: 'zapi' }, ['location', 'contact']],
  ['Telegram', {}, ['location', 'contact']],
  ['Line', {}, ['location']],
  ['TwilioSms', { medium: 'whatsapp' }, ['location']],
  ['Whatsapp', { provider: 'default' }, []],
  ['TwilioSms', { medium: 'sms' }, []],
  ['WebWidget', {}, []],
  ['Email', {}, []],
  ['Api', {}, []],
])('offers what %s %o sends natively', (channel, attributes, kinds) => {
  expect(
    shareKindsFor({ channel_type: `Channel::${channel}`, ...attributes })
  ).toEqual(kinds);
});

it('offers nothing before the inbox is loaded', () => {
  expect(shareKindsFor(undefined)).toEqual([]);
});
