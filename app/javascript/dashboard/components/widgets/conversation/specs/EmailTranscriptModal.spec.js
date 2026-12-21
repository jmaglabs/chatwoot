import { shallowMount } from '@vue/test-utils';
import { useAlert } from 'dashboard/composables';
import EmailTranscriptModal from '../EmailTranscriptModal.vue';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const submitWith = async response => {
  const dispatch = vi.fn().mockRejectedValue({ response });
  const wrapper = shallowMount(EmailTranscriptModal, {
    props: { show: true, currentChat: { id: 1, meta: { sender: {} } } },
    global: {
      mocks: { $t: key => key, $store: { dispatch } },
      stubs: ['woot-modal', 'woot-modal-header'],
    },
  });
  await wrapper.vm.onSubmit();
};

describe('EmailTranscriptModal', () => {
  beforeEach(() => useAlert.mockClear());

  it('shows the reason when the server refuses the address', async () => {
    await submitWith({ status: 422, data: { error: 'Está na blacklist' } });

    expect(useAlert).toHaveBeenCalledWith('Está na blacklist');
  });

  it('shows the general error otherwise', async () => {
    await submitWith({ status: 500, data: { error: 'boom' } });

    expect(useAlert).toHaveBeenCalledWith('EMAIL_TRANSCRIPT.SEND_EMAIL_ERROR');
  });
});
