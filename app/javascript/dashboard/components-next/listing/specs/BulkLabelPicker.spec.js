import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { ref } from 'vue';
import BulkLabelPicker from '../BulkLabelPicker.vue';

withFullI18n();
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref([{ id: 1, title: 'vip', color: '#f00' }]),
}));

describe('BulkLabelPicker', () => {
  let wrapper;

  beforeEach(() => {
    wrapper = mount(BulkLabelPicker, {
      props: { label: 'Add label', icon: 'i-lucide-tag' },
      attachTo: document.body,
      global: {
        stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
      },
    });
  });
  afterEach(() => wrapper.unmount());

  const open = async () => {
    await wrapper.get('button').trigger('click');
    await flushPromises();
  };

  it('gives the focus back to its button when Escape closes it', async () => {
    await open();
    expect(document.activeElement).toBe(wrapper.get('input').element);

    document.activeElement.dispatchEvent(
      new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })
    );
    await flushPromises();
    expect(document.activeElement).toBe(wrapper.get('button').element);
  });

  it('leaves the focus where the person clicked outside', async () => {
    const other = document.createElement('input');
    document.body.append(other);
    await open();
    other.focus();
    other.click();
    await flushPromises();
    expect(document.activeElement).toBe(other);
    other.remove();
  });
});
