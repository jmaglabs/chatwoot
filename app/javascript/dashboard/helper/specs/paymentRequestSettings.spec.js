import { readFileSync } from 'fs';
import {
  DEFAULT_MESSAGE,
  DESCRIPTION_TOKEN,
  enabledPaymentMethods,
  messageError,
  paymentButtonLabel,
  splitPaymentMessage,
} from '../paymentRequestSettings';

describe('paymentRequestSettings', () => {
  it('shows as default the text the server sends', () => {
    const locale = readFileSync('config/locales/pt_BR.yml', 'utf8');
    expect(locale).toContain(
      `sentence: '${DEFAULT_MESSAGE.replace(DESCRIPTION_TOKEN, '%{description}')}'`
    );
  });

  it('keeps every method on until one is turned off', () => {
    expect(enabledPaymentMethods(undefined)).toEqual(['pix', 'boleto', 'link']);
    expect(
      enabledPaymentMethods({ payment_request: { boleto_enabled: false } })
    ).toEqual(['pix', 'link']);
  });

  it('reads the name of the button', () => {
    expect(paymentButtonLabel({ payment_request: null })).toBe('');
    expect(
      paymentButtonLabel({ payment_request: { button_label: ' Cobrar ' } })
    ).toBe('Cobrar');
  });

  it('checks and splits the message', () => {
    expect(messageError('')).toBeNull();
    expect(messageError('sem descrição')).toBe('MESSAGE_TOKEN');
    expect(messageError('{descricao}'.padEnd(601, 'a'))).toBe(
      'MESSAGE_TOO_LONG'
    );
    expect(splitPaymentMessage('A {descricao} B')).toEqual(['A ', ' B']);
  });
});
