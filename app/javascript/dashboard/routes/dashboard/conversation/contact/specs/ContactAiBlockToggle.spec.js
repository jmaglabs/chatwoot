import { mount, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ContactAiBlockToggle from '../ContactAiBlockToggle.vue';
import ContactAiBlockAPI from 'dashboard/api/contactAiBlock';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/contactAiBlock', () => ({
  default: { get: vi.fn(), block: vi.fn(), unblock: vi.fn() },
}));

withFullI18n('pt_BR');

const allowed = id => ({
  contact_id: id,
  ai_blocked: false,
  created_at: null,
  created_by: null,
});
const blocked = (id, overrides = {}) => ({
  contact_id: id,
  ai_blocked: true,
  created_at: '2026-12-21T15:00:00Z',
  created_by: { id: 3, name: 'Ana' },
  ...overrides,
});

// The status is shared by the whole screen, so each test uses its own contact.
const mountToggle = async contactId => {
  const wrapper = mount(ContactAiBlockToggle, { props: { contactId } });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, id) =>
  wrapper.find(`[data-testid="contact-ai-block-${id}"]`);

describe('ContactAiBlockToggle', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('blocks the AI with one tap and says what keeps working', async () => {
    ContactAiBlockAPI.get.mockResolvedValue({ data: allowed(11) });
    ContactAiBlockAPI.block.mockResolvedValue({ data: blocked(11) });
    const wrapper = await mountToggle(11);
    expect(find(wrapper, 'keeps').exists()).toBe(false);

    await find(wrapper, 'switch').trigger('click');
    await flushPromises();

    expect(ContactAiBlockAPI.block).toHaveBeenCalledWith(11);
    expect(alert).toHaveBeenCalledWith(
      'IA bloqueada para este contato. A equipe responde daqui em diante.'
    );
    expect(find(wrapper, 'details').text()).toMatch(/^Bloqueada por Ana em /);
    expect(find(wrapper, 'keeps').text()).toBe(
      'Sugestão de resposta, resumo e transcrição de áudio continuam ajudando a equipe.'
    );
  });

  it('gives the contact back to the AI', async () => {
    ContactAiBlockAPI.get.mockResolvedValue({
      data: blocked(12, { created_by: null }),
    });
    ContactAiBlockAPI.unblock.mockResolvedValue({ data: allowed(12) });
    const wrapper = await mountToggle(12);
    expect(find(wrapper, 'details').text()).toMatch(/^Bloqueada em /);

    await find(wrapper, 'switch').trigger('click');
    await flushPromises();

    expect(ContactAiBlockAPI.unblock).toHaveBeenCalledWith(12);
    expect(alert).toHaveBeenCalledWith(
      'IA liberada de novo para este contato.'
    );
    expect(find(wrapper, 'details').exists()).toBe(false);
  });

  it('explains on tap that the AI answers nowhere', async () => {
    ContactAiBlockAPI.get.mockResolvedValue({ data: allowed(13) });
    const wrapper = await mountToggle(13);

    await find(wrapper, 'help-toggle').trigger('click');

    expect(find(wrapper, 'help').text()).toContain(
      'em nenhuma caixa de entrada nem ligação'
    );
  });

  it('stays locked and warns when the status cannot be read', async () => {
    ContactAiBlockAPI.get.mockRejectedValue(new Error('offline'));
    const wrapper = await mountToggle(14);

    expect(find(wrapper, 'error').text()).toBe(
      'Não foi possível conferir se a IA está bloqueada.'
    );
    await find(wrapper, 'switch').trigger('click');
    expect(ContactAiBlockAPI.block).not.toHaveBeenCalled();
  });

  it('keeps the switch as it was when saving fails', async () => {
    ContactAiBlockAPI.get.mockResolvedValue({ data: allowed(15) });
    ContactAiBlockAPI.block.mockRejectedValue(new Error('500'));
    const wrapper = await mountToggle(15);

    await find(wrapper, 'switch').trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith(
      'Não foi possível mudar. Tente de novo.'
    );
    expect(find(wrapper, 'keeps').exists()).toBe(false);
  });
});
