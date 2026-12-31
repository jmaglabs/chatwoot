import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import Video from '../Video.vue';
import AttachmentChips from '../../chips/AttachmentChips.vue';
import TranscribedText from 'dashboard/modules/search/components/TranscribedText.vue';

const attachments = ref([]);
vi.mock('../../provider.js', () => ({
  useMessageContext: () => ({
    orientation: ref('left'),
    attachments,
    filteredCurrentChatAttachments: ref([]),
  }),
}));

const render = attachment => {
  attachments.value = [{ fileType: 'video', dataUrl: 'v.mp4', ...attachment }];
  return mount(Video, {
    global: {
      stubs: {
        BaseBubble: { template: '<div><slot /></div>' },
        TranscribedText: true,
        GalleryView: true,
      },
    },
  });
};

describe('video message', () => {
  it('shows what is said in a video an AI agent watched', () => {
    const wrapper = render({ transcribedText: 'A porta não fecha' });

    expect(wrapper.findComponent(TranscribedText).props('text')).toBe(
      'A porta não fecha'
    );
  });

  it('shows only the video when there is no text', () => {
    const wrapper = render({});

    expect(wrapper.find('[data-testid="video-transcript"]').exists()).toBe(
      false
    );
    expect(wrapper.find('video').attributes('src')).toBe('v.mp4');
  });

  it('shows the same text when the video comes with a written message', () => {
    const wrapper = mount(AttachmentChips, {
      props: {
        attachments: [
          { id: 1, fileType: 'video', transcribedText: 'Chegou quebrado' },
          { id: 2, fileType: 'video' },
        ],
      },
      global: { stubs: { TranscribedText: true, VideoChip: true } },
    });

    const texts = wrapper.findAllComponents(TranscribedText);
    expect(texts.map(text => text.props('text'))).toEqual(['Chegou quebrado']);
  });
});
