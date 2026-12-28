import { computed, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import Message from '../Message.vue';
import { MESSAGE_TYPES } from '../constants';

withFullI18n('pt_BR');

vi.mock('dashboard/composables', () => ({ useTrack: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(() => ({})),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: ref(false) }),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => true }),
}));
vi.mock('vue-router', () => ({ useRoute: () => ({ params: {}, query: {} }) }));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: text => text }),
}));
vi.mock('dashboard/composables/useTranslations', () => ({
  useTranslations: () => ({ translationContent: computed(() => '') }),
}));

// Made-up calls only.
const CONTENT = 'Ligação recebida · 1:11 · atendida por Ana Lima';
const SUMMARY = 'Recebida · 1:11 · atendida por Ana Lima';
const render = contentAttributes =>
  mount(Message, {
    props: {
      id: 1,
      status: 'sent',
      conversationId: 1,
      createdAt: 1766000000,
      currentUserId: 1,
      messageType: MESSAGE_TYPES.ACTIVITY,
      content: CONTENT,
      contentAttributes,
    },
    global: { directives: { 'dompurify-html': () => {} } },
  });
const call = attributes => ({ id: 7, displayId: 12, ...attributes });
const buttons = wrapper => wrapper.findAll('button').map(one => one.text());

describe('Message about a call', () => {
  it('is one card, with the number, what happened and the actions', () => {
    const wrapper = render({
      whatsappVoiceCall: call({ recording: 'ready', transcript: 'ready' }),
    });
    expect(wrapper.findAll('[data-bubble-name]')).toHaveLength(1);
    expect(wrapper.get('[data-test-id="call-title"]').text()).toBe(
      'Ligação #12'
    );
    expect(wrapper.get('[data-test-id="call-summary"]').text()).toBe(
      `· ${SUMMARY}`
    );
    expect(wrapper.get('[data-test-id="call-line"]').text()).toBe(
      `Ligação #12 · ${SUMMARY}`
    );
    expect(buttons(wrapper)).toEqual(['Gravação', 'Transcrição']);
  });

  it.each([
    ['whatsappVoiceCall', { recording: null, transcript: null }],
    ['twilioVoiceCall', { hasRecording: false }],
    ['conversationVideoCall', { status: 'ended' }],
  ])('%s without a recording shows the number and no action', (key, rest) => {
    const wrapper = render({ [key]: call(rest) });
    expect(wrapper.get('[data-test-id="call-title"]').text()).toBe(
      'Ligação #12'
    );
    expect(buttons(wrapper)).toEqual([]);
  });

  it('plays a phone call only when it is over', () => {
    const phone = status =>
      buttons(
        render({ twilioVoiceCall: call({ hasRecording: true, status }) })
      );
    expect(phone('in_progress')).toEqual([]);
    expect(phone('completed')).toEqual(['Gravação']);
  });

  it('keeps a call line from before the numbers', () => {
    const wrapper = render({ whatsappVoiceCall: { id: 7 } });
    expect(wrapper.get('[data-test-id="call-title"]').text()).toBe('Ligação');
    expect(wrapper.text()).toContain(SUMMARY);
  });

  it('leaves the other activity messages as they are', () => {
    const wrapper = render({});
    expect(wrapper.find('[data-bubble-name="activity"]').text()).toBe(CONTENT);
    expect(wrapper.find('[data-test-id="call-title"]').exists()).toBe(false);
  });
});
