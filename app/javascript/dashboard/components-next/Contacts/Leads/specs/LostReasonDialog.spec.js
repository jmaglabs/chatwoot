import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import LostReasonDialog from '../LostReasonDialog.vue';

withFullI18n();

describe('LostReasonDialog', () => {
  let wrapper;

  beforeEach(() => {
    HTMLDialogElement.prototype.showModal = vi.fn();
    HTMLDialogElement.prototype.close = vi.fn();
    wrapper = mount(LostReasonDialog, {
      global: {
        stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
      },
    });
  });
  afterEach(() => wrapper.unmount());

  const confirmButton = () => wrapper.get('button[type="submit"]');
  const choose = value =>
    wrapper.get(`input[type="radio"][value="${value}"]`).setValue();

  it('answers with the chosen reason', async () => {
    const answer = wrapper.vm.ask('Bia');
    await wrapper.vm.$nextTick();
    expect(wrapper.text()).toContain('Why was Bia lost?');
    expect(confirmButton().attributes('disabled')).toBeDefined();

    await choose('price');
    await wrapper.get('form').trigger('submit');

    expect(await answer).toEqual({
      lost_reason: 'price',
      lost_reason_text: '',
    });
  });

  it('asks to write the reason when it is another one', async () => {
    const answer = wrapper.vm.ask();
    await wrapper.vm.$nextTick();
    await choose('other');
    expect(confirmButton().attributes('disabled')).toBeDefined();

    await wrapper.get('input[type="text"]').setValue('  Moved away ');
    await wrapper.get('form').trigger('submit');

    expect(await answer).toEqual({
      lost_reason: 'other',
      lost_reason_text: 'Moved away',
    });
  });

  it('answers with nothing when the person gives up', async () => {
    const answer = wrapper.vm.ask('Bia');
    await wrapper.vm.$nextTick();
    await choose('price');
    await wrapper.get('button[type="button"]').trigger('click');

    expect(await answer).toBeNull();
  });
});
