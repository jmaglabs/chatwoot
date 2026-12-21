import { spokenText } from '../spokenText';

describe('spokenText', () => {
  it.each([
    ['Abrimos às **9h**. 😊', 'Abrimos às 9h. 😊'],
    ['Abrimos às *9h*, _todos_ os ~dias~.', 'Abrimos às 9h, todos os dias.'],
    ['# Horários\n> Das `9h` às 18h', 'Horários\nDas 9h às 18h'],
    ['1. **Básico**\n2. **Completo**', '1. Básico\n2. Completo'],
  ])('removes the formatting marks of %j', (content, text) => {
    expect(spokenText(content)).toBe(text);
  });

  it.each(['ana_maria_teste@example.com', '2*3*4 = 24', 'Pedido #1234 > 10'])(
    'keeps %j',
    content => {
      expect(spokenText(content)).toBe(content);
    }
  );

  it('reads a message without text', () => {
    expect(spokenText(null)).toBe('');
  });
});
