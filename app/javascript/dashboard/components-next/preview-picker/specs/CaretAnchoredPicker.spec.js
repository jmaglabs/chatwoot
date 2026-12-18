import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import Modal from 'dashboard/components/Modal.vue';
import CaretAnchoredPicker from '../CaretAnchoredPicker.vue';

const store = createStore({ getters: { 'accounts/isRTL': () => false } });

const pressEscape = init =>
  document.body.dispatchEvent(
    new KeyboardEvent('keydown', {
      key: 'Escape',
      code: 'Escape',
      bubbles: true,
      cancelable: true,
      ...init,
    })
  );

describe('CaretAnchoredPicker inside a modal', () => {
  let wrapper;

  beforeEach(() => {
    wrapper = mount(
      {
        components: { Modal, CaretAnchoredPicker },
        data: () => ({ isModalOpen: true, isPickerOpen: true }),
        template: `<Modal v-model:show="isModalOpen">
          <CaretAnchoredPicker v-if="isPickerOpen" :items="[]" @close="isPickerOpen = false" />
        </Modal>`,
      },
      { global: { plugins: [store] }, attachTo: document.body }
    );
  });

  afterEach(() => wrapper.unmount());

  it('closes only the picker on Escape, then the modal on the next one', async () => {
    pressEscape();
    expect(wrapper.vm.isPickerOpen).toBe(false);
    expect(wrapper.vm.isModalOpen).toBe(true);

    await wrapper.vm.$nextTick();
    pressEscape();
    expect(wrapper.vm.isModalOpen).toBe(false);
  });

  it('leaves the picker open when Escape cancels an IME composition', () => {
    pressEscape({ isComposing: true });

    expect(wrapper.vm.isPickerOpen).toBe(true);
  });
});
