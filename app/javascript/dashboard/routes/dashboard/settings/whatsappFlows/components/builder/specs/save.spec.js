import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import { newBlock, newFlowModel } from '../blocks';
import { saveFlowModel } from '../save';

vi.mock('dashboard/api/whatsappFlows', () => ({
  default: { uploadJson: vi.fn(), updateContactMapping: vi.fn() },
}));

const model = () =>
  newFlowModel({
    title: 'Dados',
    footerLabel: 'Enviar',
    blocks: [{ ...newBlock('email'), label: 'E-mail', saveTo: 'email' }],
  });

describe('saveFlowModel', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    WhatsappFlowsAPI.uploadJson.mockResolvedValue({
      data: { id: 5, validation_errors: [{ error: 'X' }] },
    });
  });

  it('sends the Flow JSON, then the contact mapping with the new names', async () => {
    WhatsappFlowsAPI.updateContactMapping.mockResolvedValue({
      data: { id: 5, contact_mapping: { e_mail: 'email' } },
    });

    const saved = await saveFlowModel(8, 5, model());

    expect(WhatsappFlowsAPI.updateContactMapping).toHaveBeenCalledWith(8, 5, {
      e_mail: 'email',
    });
    // Meta's errors of the upload are kept.
    expect(saved).toEqual({
      id: 5,
      contact_mapping: { e_mail: 'email' },
      validation_errors: [{ error: 'X' }],
      mappingSaved: true,
    });
  });

  it('keeps the saved Flow when only the mapping fails', async () => {
    WhatsappFlowsAPI.updateContactMapping.mockRejectedValue(new Error('422'));

    const saved = await saveFlowModel(8, 5, model());

    expect(saved).toMatchObject({ id: 5, mappingSaved: false });
  });
});
