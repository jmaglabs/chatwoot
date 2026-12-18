import { mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import TemplateRequiredNotice from '../TemplateRequiredNotice.vue';

const { state } = vi.hoisted(() => ({ state: {} }));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key.split('.').pop() }),
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: key =>
    ref(
      {
        'inboxes/getInbox': () => ({
          content_templates: { templates: state.twilioTemplates },
        }),
        'inboxes/getFilteredWhatsAppTemplates': () => state.templates,
        'inboxes/getUIFlags': { isFetching: state.isFetching },
      }[key]
    ),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ checkPermissions: () => state.isAdmin }),
}));

const mountNotice = (props = {}) =>
  mount(TemplateRequiredNotice, {
    props: { inboxId: 2, ...props },
    global: { stubs: { RouterLink: RouterLinkStub } },
  });

describe('TemplateRequiredNotice', () => {
  beforeEach(() => {
    Object.assign(state, {
      templates: [],
      twilioTemplates: [],
      isFetching: false,
      isAdmin: true,
    });
  });

  it('asks to choose a template when there is one', () => {
    state.templates = [{ name: 'welcome' }];

    expect(mountNotice().text()).toBe('REQUIRED');
  });

  it('only counts approved Twilio templates', async () => {
    state.twilioTemplates = [{ status: 'pending' }];
    expect(mountNotice({ isTwilio: true }).text()).toContain('EMPTY');

    state.twilioTemplates = [{ status: 'approved' }];
    expect(mountNotice({ isTwilio: true }).text()).toBe('REQUIRED');
  });

  it('takes an administrator to create the first template', () => {
    const wrapper = mountNotice();

    expect(wrapper.text()).toContain('EMPTY');
    expect(wrapper.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'settings_templates',
    });
  });

  it('sends an agent to an administrator', () => {
    state.isAdmin = false;
    const wrapper = mountNotice();

    expect(wrapper.text()).toContain('ASK_ADMIN');
    expect(wrapper.findComponent(RouterLinkStub).exists()).toBe(false);
  });

  it('does not say there is none while the list loads', () => {
    state.isFetching = true;

    expect(mountNotice().text()).toBe('REQUIRED');
  });
});
