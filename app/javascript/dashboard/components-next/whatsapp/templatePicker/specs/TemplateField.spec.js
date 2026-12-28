import { mount } from '@vue/test-utils';
import TemplateField from '../TemplateField.vue';

describe('TemplateField', () => {
  let wrapper;
  const field = () => wrapper.find('textarea');
  const lastValue = () => wrapper.emitted('update:modelValue').at(-1)[0];
  const paste = text => {
    const event = new Event('paste', { bubbles: true, cancelable: true });
    event.clipboardData = { getData: () => text };
    field().element.dispatchEvent(event);
    return event;
  };

  beforeEach(() => {
    wrapper = mount(TemplateField, {
      props: { label: 'Name', modelValue: 'Hi ', placeholder: 'E.g. Ana' },
      attrs: { enterkeyhint: 'send' },
      attachTo: document.body,
    });
  });
  afterEach(() => wrapper.unmount());

  it('links the label and passes the attributes to the field', () => {
    expect(wrapper.find('label').attributes('for')).toBe(
      field().attributes('id')
    );
    expect(field().attributes('enterkeyhint')).toBe('send');
  });

  it('turns the breaks of a pasted text into spaces', () => {
    field().element.setSelectionRange(3, 3);
    const event = paste('first line\r\n\r\n  second\tline\n');

    expect(event.defaultPrevented).toBe(true);
    expect(field().element.value).toBe('Hi first line second line');
    expect(lastValue()).toBe('Hi first line second line');
  });

  it('leaves the paste of a single line to the browser', () => {
    expect(paste('one line').defaultPrevented).toBe(false);
  });

  it('removes breaks that come in any other way', async () => {
    await field().setValue('dropped\ntext');

    expect(field().element.value).toBe('dropped text');
    expect(lastValue()).toBe('dropped text');
  });

  it.each(['insertLineBreak', 'insertParagraph'])(
    'refuses the %s of a phone keyboard',
    inputType => {
      const event = new InputEvent('beforeinput', {
        inputType,
        cancelable: true,
      });
      field().element.dispatchEvent(event);

      expect(event.defaultPrevented).toBe(true);
    }
  );
});
