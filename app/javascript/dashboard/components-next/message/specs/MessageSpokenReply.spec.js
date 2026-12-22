import { computed, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import Message from '../Message.vue';
import { MESSAGE_TYPES } from '../constants';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

withFullI18n('pt_BR');

const translation = ref(null);

vi.mock('dashboard/composables', () => ({ useTrack: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(() => ({})),
}));
vi.mock('dashboard/composables/useInbox', async importOriginal => ({
  ...(await importOriginal()),
  useInbox: () => ({ isAWhatsAppChannel: ref(true) }),
}));
vi.mock('vue-router', () => ({ useRoute: () => ({ params: {}, query: {} }) }));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: text => text }),
}));
vi.mock('dashboard/composables/useTranslations', () => ({
  useTranslations: () => ({
    translationContent: computed(() => translation.value),
    hasTranslations: computed(() => !!translation.value),
  }),
}));

// Made-up messages only.
const audio = attributes => ({
  id: 5,
  fileType: 'audio',
  dataUrl: 'https://example.com/audio.ogg',
  transcribedText: '',
  spokenContent: false,
  ...attributes,
});
const render = props =>
  mount(Message, {
    props: {
      id: 1,
      status: 'read',
      sourceId: 'wamid.teste',
      conversationId: 1,
      createdAt: 1766000000,
      currentUserId: 1,
      messageType: MESSAGE_TYPES.OUTGOING,
      sender: { id: 9, name: 'Luna Teste', type: 'agent_bot' },
      ...props,
    },
    global: {
      directives: {
        'dompurify-html': (el, { value }) => {
          el.innerHTML = value;
        },
        tooltip: () => {},
      },
    },
  });
const spoken = props =>
  render({
    content: 'Abrimos às **9h**.',
    attachments: [audio({ spokenContent: true })],
    ...props,
  });
const received = text =>
  render({
    messageType: MESSAGE_TYPES.INCOMING,
    sender: { id: 5, name: 'Cliente Teste', type: 'contact' },
    attachments: [audio({ transcribedText: text })],
  });
const bubble = wrapper => wrapper.get('[data-bubble-name]');
const transcript = wrapper => wrapper.get('[data-test-id="audio-transcript"]');
const card = wrapper => transcript(wrapper).element.parentElement;

describe('Message with a spoken reply of the AI', () => {
  beforeEach(() => {
    translation.value = null;
  });

  it('shows the player and then the text, once, like a received audio', () => {
    const sent = spoken();
    const incoming = received('Abrimos às 9h.');

    [sent, incoming].forEach(wrapper => {
      expect(bubble(wrapper).attributes('data-bubble-name')).toBe('audio');
      expect(transcript(wrapper).text()).toBe('Abrimos às 9h.');
      expect(
        card(wrapper).firstElementChild.querySelector('input')
      ).toBeTruthy();
      expect(card(wrapper).lastElementChild).toBe(transcript(wrapper).element);
    });
    expect(sent.text().match(/Abrimos/g)).toHaveLength(1);
    expect(transcript(sent).classes()).toEqual(transcript(incoming).classes());
    expect([...card(sent).classList].sort()).toEqual(
      [...card(incoming).classList, '!bg-n-solid-iris'].sort()
    );
  });

  it('keeps the time and the ticks under the card, on the right', () => {
    const meta = card(spoken()).nextElementSibling;
    expect(meta.classList).toContain('justify-end');
    expect(meta.querySelector('.i-lucide-check-check, svg, i')).toBeTruthy();
  });

  it('cuts a long text and opens it', async () => {
    const text = `${'palavra '.repeat(40)}fim`;
    const wrapper = spoken({ content: text });
    expect(transcript(wrapper).text()).toContain('…');
    expect(transcript(wrapper).text()).not.toContain('fim');

    const button = transcript(wrapper).get('button');
    expect(button.text()).toBe('Ver mais');
    await button.trigger('click');
    expect(transcript(wrapper).text()).toContain(text);
    expect(button.text()).toBe('Mostrar menos');
  });

  it('shows the translation and the original', async () => {
    translation.value = 'We open at **9**.';
    const wrapper = spoken();
    expect(transcript(wrapper).text()).toContain('We open at 9.');

    await transcript(wrapper).get('.cursor-pointer').trigger('click');
    expect(transcript(wrapper).text()).toContain('Abrimos às 9h.');
    expect(transcript(wrapper).text()).not.toContain('We open');
  });

  it('keeps the quoted message and the send error', () => {
    const wrapper = spoken({
      status: 'failed',
      inReplyTo: { id: 3, content: 'Que horas abrem?', attachments: [] },
      contentAttributes: { externalError: 'Falha de teste' },
    });
    expect(wrapper.get('[data-reply-quote]').text()).toBe('Que horas abrem?');
    expect(card(wrapper).classList).toContain('!bg-n-ruby-4');
    expect(wrapper.text()).toContain('Falha ao enviar');
  });

  it('never presents the text a person wrote with an audio as a transcript', () => {
    const wrapper = render({
      content: 'Segue o áudio com o endereço.',
      sender: { id: 1, name: 'Ana Teste', type: 'user' },
      attachments: [audio()],
    });
    expect(bubble(wrapper).attributes('data-bubble-name')).toBe('text');
    expect(bubble(wrapper).text()).toContain('Segue o áudio com o endereço.');
    expect(wrapper.find('[data-test-id="audio-transcript"]').exists()).toBe(
      false
    );
  });

  it('leaves an audio without text as it was', () => {
    const wrapper = render({ attachments: [audio()] });
    expect(bubble(wrapper).attributes('data-bubble-name')).toBe('audio');
    expect(wrapper.html()).not.toContain('!bg-n-');
    expect(wrapper.find('[data-test-id="audio-transcript"]').exists()).toBe(
      false
    );
  });
});
