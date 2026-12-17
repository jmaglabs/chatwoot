import {
  DONT_COPY,
  flowBuilderUrl,
  mappingFormFromFlow,
  mappingPayload,
} from '../helpers';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

describe('WhatsApp Flows settings helpers', () => {
  it('links to the Flows of the WhatsApp Business Account', () => {
    expect(flowBuilderUrl('123')).toBe(
      'https://business.facebook.com/wa/manage/flows/?waba_id=123'
    );
    expect(flowBuilderUrl('')).toBe(
      'https://business.facebook.com/wa/manage/flows/'
    );
  });

  it('starts every Flow field without a choice unless one was saved', () => {
    expect(
      mappingFormFromFlow({
        field_labels: { full_name: 'Nome', email: 'E-mail' },
        field_options: { plan: { '1_pro': 'Pro' } },
        contact_mapping: { email: 'email' },
      })
    ).toEqual({ full_name: '', email: 'email', plan: '' });
  });

  it('saves only the fields with a real target', () => {
    expect(
      mappingPayload({
        full_name: 'name',
        email: DONT_COPY,
        plan: '',
        city: 'custom_attribute:cidade',
      })
    ).toEqual({ full_name: 'name', city: 'custom_attribute:cidade' });
  });
});
