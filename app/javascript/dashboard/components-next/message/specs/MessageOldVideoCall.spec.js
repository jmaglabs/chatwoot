import { computed, ref } from 'vue';
import { shallowMount } from '@vue/test-utils';
import Message from '../Message.vue';
import TextBubble from '../bubbles/Text/Index.vue';
import { CONTENT_TYPES, MESSAGE_TYPES } from '../constants';

vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => true }),
}));

vi.mock('dashboard/composables', () => ({ useTrack: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(() => ({})),
}));
vi.mock('vue-router', () => ({ useRoute: () => ({ params: {}, query: {} }) }));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: text => text }),
}));
vi.mock('dashboard/composables/useTranslations', () => ({
  useTranslations: () => ({ translationContent: computed(() => '') }),
}));

// Meetings sent by the Cloudflare RealtimeKit (Dyte) integration, now removed.
describe('Message of an old Dyte video call', () => {
  it.each([MESSAGE_TYPES.OUTGOING, MESSAGE_TYPES.INCOMING])(
    'shows only the text of the call (message type %s)',
    messageType => {
      const wrapper = shallowMount(Message, {
        props: {
          id: 1,
          status: 'sent',
          conversationId: 1,
          createdAt: 1,
          currentUserId: 1,
          messageType,
          content: 'Ana iniciou uma reunião',
          contentType: CONTENT_TYPES.INTEGRATIONS,
          contentAttributes: { type: 'dyte', data: { meetingId: 'm1' } },
        },
      });

      expect(wrapper.findComponent(TextBubble).exists()).toBe(true);
      expect(wrapper.find('button').exists()).toBe(false);
    }
  );
});
