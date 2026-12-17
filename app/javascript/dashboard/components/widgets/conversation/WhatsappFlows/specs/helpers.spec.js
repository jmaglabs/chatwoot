import {
  FLOW_LIMITS,
  buildSendPayload,
  flowFormErrors,
  hasFlowButton,
} from '../helpers';

const validForm = (overrides = {}) => ({
  whatsappFlowId: 7,
  header: '',
  body: 'Preencha seus dados',
  footer: '',
  cta: 'Preencher',
  screen: 'WELCOME',
  data: [],
  ...overrides,
});

describe('WhatsApp Flow send helpers', () => {
  describe('flowFormErrors', () => {
    it('accepts a complete form', () => {
      expect(flowFormErrors(validForm())).toEqual({});
    });

    it('requires the Flow, screen, message and button text', () => {
      expect(
        flowFormErrors(
          validForm({ whatsappFlowId: '', screen: ' ', body: '', cta: '' })
        )
      ).toEqual({
        whatsappFlowId: 'required',
        screen: 'required',
        body: 'required',
        cta: 'required',
      });
    });

    it('applies the Meta text limits', () => {
      const errors = flowFormErrors(
        validForm({
          header: 'a'.repeat(FLOW_LIMITS.header + 1),
          cta: 'b'.repeat(FLOW_LIMITS.cta + 1),
        })
      );
      expect(errors).toEqual({ header: 'too_long', cta: 'too_long' });
    });

    it('rejects initial data without a name or with repeated names', () => {
      expect(
        flowFormErrors(validForm({ data: [{ key: '', value: 'Ana' }] }))
      ).toEqual({ data: 'invalid' });
      expect(
        flowFormErrors(
          validForm({
            data: [
              { key: 'nome', value: 'Ana' },
              { key: 'nome', value: 'Bia' },
            ],
          })
        )
      ).toEqual({ data: 'invalid' });
      expect(
        flowFormErrors(validForm({ data: [{ key: '', value: '' }] }))
      ).toEqual({});
    });
  });

  describe('buildSendPayload', () => {
    it('sends trimmed texts and leaves out empty optional fields', () => {
      expect(
        buildSendPayload(
          validForm({
            body: '  Olá  ',
            footer: ' Rodapé ',
            data: [
              { key: ' nome ', value: ' Ana ' },
              { key: '', value: '' },
            ],
          })
        )
      ).toEqual({
        whatsapp_flow_id: 7,
        screen: 'WELCOME',
        body: 'Olá',
        cta: 'Preencher',
        footer: 'Rodapé',
        data: { nome: 'Ana' },
      });
    });
  });

  describe('hasFlowButton', () => {
    it('finds a Flow button in the template buttons', () => {
      expect(
        hasFlowButton({ buttons: [{ type: 'QUICK_REPLY' }, { type: 'FLOW' }] })
      ).toBe(true);
      expect(hasFlowButton({ buttons: [{ type: 'URL' }] })).toBe(false);
      expect(hasFlowButton(undefined)).toBe(false);
    });
  });
});
