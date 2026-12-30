import { mount, flushPromises } from '@vue/test-utils';
import ContactMemorySettings from '../ContactMemorySettings.vue';
import CrmAiAPI from 'dashboard/api/crmAi';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => [key, ...Object.values(params || {})].join(' | '),
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmAi', () => ({
  default: { updateSettings: vi.fn() },
}));

const SETTINGS = {
  contact_memory_enabled: true,
  contact_memory_ai: { provider: 'openai', model: 'gpt-6-luna' },
};
const mountSettings = (settings = {}) =>
  mount(ContactMemorySettings, {
    props: { settings: { ...SETTINGS, ...settings } },
  });
const toggle = wrapper =>
  wrapper.get('[data-testid="ai-contact-memory-enabled"]');
const status = wrapper =>
  wrapper.get('[data-testid="ai-contact-memory-status"]').text();

describe('ContactMemorySettings', () => {
  beforeEach(() => vi.clearAllMocks());

  it('is on and tells which AI keeps the memory', () => {
    const wrapper = mountSettings();

    expect(toggle(wrapper).attributes('aria-checked')).toBe('true');
    expect(status(wrapper)).toBe(
      'CRM_AI.CONTACT_MEMORY.AI_IN_USE | OpenAI | gpt-6-luna'
    );
  });

  it('asks for an AI when the list is empty', () => {
    expect(status(mountSettings({ contact_memory_ai: null }))).toBe(
      'CRM_AI.CONTACT_MEMORY.NO_AI'
    );
  });

  it('saves at once', async () => {
    const answer = { settings: { ...SETTINGS, contact_memory_enabled: false } };
    CrmAiAPI.updateSettings.mockResolvedValue({ data: answer });
    const wrapper = mountSettings();

    await toggle(wrapper).trigger('click');
    await flushPromises();

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      contact_memory_enabled: false,
    });
    expect(wrapper.emitted('updated')).toEqual([[answer]]);
    expect(alert).toHaveBeenCalledWith('CRM_AI.CONTACT_MEMORY.SAVED');
    expect(status(wrapper)).toBe('CRM_AI.CONTACT_MEMORY.OFF_HELP');
  });

  it('goes back and tells why when it cannot save', async () => {
    CrmAiAPI.updateSettings.mockRejectedValue({
      response: { data: { message: 'Sem permissão.' } },
    });
    const wrapper = mountSettings();

    await toggle(wrapper).trigger('click');
    await flushPromises();

    expect(toggle(wrapper).attributes('aria-checked')).toBe('true');
    expect(wrapper.get('[role="alert"]').text()).toBe('Sem permissão.');
  });
});
