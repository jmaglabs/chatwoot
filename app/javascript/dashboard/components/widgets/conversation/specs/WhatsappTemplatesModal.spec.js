import { shallowMount } from '@vue/test-utils';
import { nextTick } from 'vue';
import WhatsappTemplates from '../WhatsappTemplates/Modal.vue';

const TEMPLATE = { name: 'follow_up', components: [] };

const mountModal = (props = {}) =>
  shallowMount(WhatsappTemplates, {
    props: { show: true, inboxId: 1, ...props },
    global: { mocks: { $t: key => key } },
  });

describe('WhatsappTemplates modal', () => {
  it.each([
    ['sent', wrapper => wrapper.vm.onSendMessage({ message: 'Hi' })],
    ['closed without sending', wrapper => wrapper.vm.onClose()],
  ])('opens on the list again after it was %s', async (_, leave) => {
    const wrapper = mountModal();
    const reply = () =>
      wrapper.findComponent({ name: 'WhatsAppTemplateReply' });
    wrapper.vm.pickTemplate(TEMPLATE);
    await nextTick();
    expect(reply().exists()).toBe(true);

    leave(wrapper);
    await wrapper.setProps({ show: false });
    await wrapper.setProps({ show: true });

    expect(wrapper.vm.selectedWaTemplate).toBeNull();
    expect(reply().exists()).toBe(false);
  });

  it('clears the selected template when the inbox changes', async () => {
    const wrapper = mountModal();
    wrapper.vm.pickTemplate(TEMPLATE);

    await wrapper.setProps({ inboxId: 2 });

    expect(wrapper.vm.selectedWaTemplate).toBeNull();
  });

  it('clears the selected template when switching to contact info requests', async () => {
    const wrapper = mountModal();
    wrapper.vm.pickTemplate(TEMPLATE);

    await wrapper.setProps({ requestContactInfoOnly: true });

    expect(wrapper.vm.selectedWaTemplate).toBeNull();
  });
});
