import { CHANNEL_LIST } from './constants';

it('offers WhatsApp without a separate voice channel', () => {
  const types = CHANNEL_LIST.map(channel => channel.type);
  expect(types).toContain('whatsapp');
  expect(types).not.toContain('voice');
});
