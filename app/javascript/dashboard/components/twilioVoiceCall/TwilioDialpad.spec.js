import { mount } from '@vue/test-utils';
import TwilioDialpad from './TwilioDialpad.vue';

const keys = wrapper =>
  wrapper.findAll('button').map(button => button.attributes('aria-label'));

describe('TwilioDialpad', () => {
  it('shows the 12 phone keys in phone order and emits the key pressed', async () => {
    const wrapper = mount(TwilioDialpad);
    expect(keys(wrapper)).toEqual([
      '1',
      '2',
      '3',
      '4',
      '5',
      '6',
      '7',
      '8',
      '9',
      '*',
      '0',
      '#',
    ]);
    expect(wrapper.text()).toContain('ABC');
    await wrapper.find('[data-test-id="twilio-dialpad-7"]').trigger('click');
    await wrapper.find('[data-test-id="twilio-dialpad-#"]').trigger('click');
    expect(wrapper.emitted('press')).toEqual([['7'], ['#']]);
  });

  it('hides single keys and turns off the whole keypad', async () => {
    const wrapper = mount(TwilioDialpad, {
      props: { hiddenKeys: ['*', '#'] },
    });
    const star = wrapper.find('[data-test-id="twilio-dialpad-*"]');
    expect(star.classes()).toContain('invisible');
    expect(star.attributes('disabled')).toBeDefined();
    const five = wrapper.find('[data-test-id="twilio-dialpad-5"]');
    expect(five.classes()).not.toContain('invisible');
    expect(five.attributes('disabled')).toBeUndefined();

    await wrapper.setProps({ disabled: true });
    wrapper
      .findAll('button')
      .forEach(button => expect(button.attributes('disabled')).toBeDefined());
  });

  it('drops the letters in the small in-call keypad', () => {
    const wrapper = mount(TwilioDialpad, { props: { size: 'sm' } });
    expect(wrapper.text()).not.toContain('ABC');
    expect(wrapper.find('button').classes()).toContain('h-11');
  });
});
