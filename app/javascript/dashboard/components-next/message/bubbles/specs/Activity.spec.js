import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import en from 'dashboard/i18n/locale/en/conversation.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/conversation.json';
import Activity from '../Activity.vue';
import { provideMessageContext } from '../../provider.js';

const maliciousContent =
  'Conversation was resolved by <img src="https://example.com/tracker.png" onerror="alert(1)">Agent';

const mountActivity = ({
  content = maliciousContent,
  contentAttributes = {},
  locale = 'en',
} = {}) => {
  const TestHost = defineComponent({
    components: { Activity },
    setup() {
      provideMessageContext({
        content: ref(content),
        contentAttributes: ref(contentAttributes),
        createdAt: ref(1_723_456_789),
      });
    },
    template: '<Activity />',
  });

  return mount(TestHost, {
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale,
          messages: { en, pt_BR: ptBR, es: {} },
        }),
      ],
      stubs: {
        BaseBubble: { template: '<div><slot /></div>' },
      },
    },
  });
};

describe('Activity', () => {
  it('renders activity content as plain text', () => {
    const wrapper = mountActivity();
    const content = wrapper.find('span');

    expect(content.text()).toBe(maliciousContent);
    expect(content.find('img').exists()).toBe(false);
    expect(content.html()).toContain('&lt;img');
  });

  describe('label notes', () => {
    const labelNote = {
      activityTranslation: {
        key: 'labels.added',
        params: { userName: 'Ana', labels: 'vip, suporte' },
      },
    };

    it('shows a note saved in Portuguese in the agent language', () => {
      const wrapper = mountActivity({
        content: 'Ana adicionou vip, suporte',
        contentAttributes: labelNote,
        locale: 'en',
      });
      expect(wrapper.find('span').text()).toBe('Ana added vip, suporte');
    });

    it('shows removed labels in Portuguese', () => {
      const wrapper = mountActivity({
        content: 'Ana removed vip',
        contentAttributes: {
          activityTranslation: {
            key: 'labels.removed',
            params: { userName: 'Ana', labels: 'vip' },
          },
        },
        locale: 'pt_BR',
      });
      expect(wrapper.find('span').text()).toBe('Ana removeu vip');
    });

    it('keeps the saved text without a translation for the language', () => {
      const wrapper = mountActivity({
        content: 'Ana adicionou vip, suporte',
        contentAttributes: labelNote,
        locale: 'es',
      });
      expect(wrapper.find('span').text()).toBe('Ana adicionou vip, suporte');
    });

    it('keeps the saved text for notes without a key', () => {
      const wrapper = mountActivity({
        content: 'Ana adicionou vip',
        locale: 'en',
      });
      expect(wrapper.find('span').text()).toBe('Ana adicionou vip');
    });
  });
});
