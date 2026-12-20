import { mount } from '@vue/test-utils';
import ConfirmationModal from '../ConfirmationModal.vue';

const mountModal = () =>
  mount(ConfirmationModal, {
    props: {
      title: 'Outra pessoa está respondendo',
      description: 'Ana está digitando uma resposta. Enviar mesmo assim?',
      confirmLabel: 'Enviar mesmo assim',
      cancelLabel: 'Revisar',
    },
    global: { stubs: { 'woot-modal-header': true } },
  });

describe('ConfirmationModal', () => {
  it('keeps a margin from the screen edges on a narrow phone', async () => {
    const wrapper = mountModal();
    wrapper.vm.showConfirmation();
    await wrapper.vm.$nextTick();

    const box = wrapper.find('.modal-container');
    expect(box.classes()).toContain('w-[37.5rem]');
    expect(box.classes()).toContain('max-w-[calc(100vw-2rem)]');
  });

  it('lets the two buttons go to a second line instead of overflowing', async () => {
    const wrapper = mountModal();
    wrapper.vm.showConfirmation();
    await wrapper.vm.$nextTick();

    const row = wrapper.findAll('button').at(-1).element.parentElement;
    expect(row.className).toContain('flex-wrap');
  });

  it('resolves with the choice of the person', async () => {
    const wrapper = mountModal();
    const answer = wrapper.vm.showConfirmation();
    await wrapper.vm.$nextTick();
    const buttons = wrapper.findAll('button');
    await buttons.at(-1).trigger('click');
    await expect(answer).resolves.toBe(true);
  });
});
