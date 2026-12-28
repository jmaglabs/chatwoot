import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import WhatsAppTemplateParser from '../WhatsAppTemplateParser.vue';

withFullI18n();

const { isNarrowTouchScreen } = vi.hoisted(() => ({
  isNarrowTouchScreen: { __v_isRef: true, value: false },
}));
vi.mock('dashboard/composables/useNarrowTouchScreen', () => ({
  useNarrowTouchScreen: () => isNarrowTouchScreen,
}));

const template = (text, components = []) => ({
  name: 'reminder',
  category: 'UTILITY',
  language: 'en',
  components: [{ type: 'BODY', text }, ...components],
});
const TWO_FIELDS = template('Hi {{1}}, see you on {{2}}');
const NO_FIELDS = template('Hi there');

const Form = {
  components: { WhatsAppTemplateParser, Button },
  inheritAttrs: false,
  template: `
    <WhatsAppTemplateParser v-bind="$attrs">
      <template #actions="{ sendMessage, goBack, disabled, sendLabel }">
        <Button label="Back" data-template-back @click="goBack" />
        <Button
          :label="sendLabel"
          :disabled="disabled"
          data-template-send
          @click="sendMessage"
        />
      </template>
    </WhatsAppTemplateParser>
  `,
};

describe('WhatsAppTemplateParser with Enter to send', () => {
  let wrapper;
  let finePointer;
  const onSendMessage = vi.fn();
  const onBack = vi.fn();

  const fields = () => wrapper.findAll('input, textarea');
  const send = () => wrapper.find('[data-template-send]');
  const back = () => wrapper.find('[data-template-back]');
  const fill = async (...values) => {
    await values.reduce(
      (done, value, index) => done.then(() => fields()[index].setValue(value)),
      Promise.resolve()
    );
  };

  // As a browser does: an Enter that nobody prevents clicks the button.
  const press = async (field, init = {}) => {
    const event = new KeyboardEvent('keydown', {
      key: 'Enter',
      bubbles: true,
      cancelable: true,
      ...init,
    });
    field.element.dispatchEvent(event);
    if (!event.defaultPrevented && field.element.tagName === 'BUTTON') {
      field.element.click();
    }
    await flushPromises();
    return event;
  };

  const mountForm = async (props = {}) => {
    wrapper = mount(Form, {
      attrs: {
        template: TWO_FIELDS,
        sendOnEnter: true,
        onSendMessage,
        onBack,
        ...props,
      },
      attachTo: document.body,
    });
    await flushPromises();
  };

  beforeEach(() => {
    finePointer = true;
    isNarrowTouchScreen.value = false;
    vi.stubGlobal('matchMedia', () => ({ matches: finePointer }));
    onSendMessage.mockClear();
    onBack.mockClear();
  });

  afterEach(() => {
    wrapper.unmount();
    vi.unstubAllGlobals();
  });

  it('starts on the first field and sends when all are filled', async () => {
    await mountForm();
    expect(document.activeElement).toBe(fields()[0].element);

    await fill('Ana', 'Monday');
    const event = await press(fields()[1]);

    expect(event.defaultPrevented).toBe(true);
    expect(onSendMessage).toHaveBeenCalledTimes(1);
    expect(
      onSendMessage.mock.calls[0][0].templateParams.processed_params.body
    ).toEqual({ 1: 'Ana', 2: 'Monday' });
  });

  it.each(['ctrlKey', 'metaKey'])('also sends with %s + Enter', async key => {
    await mountForm();
    await fill('Ana', 'Monday');
    await press(fields()[0], { [key]: true });

    expect(onSendMessage).toHaveBeenCalledTimes(1);
  });

  it.each(['shiftKey', 'altKey'])(
    'neither sends nor breaks the line with %s + Enter',
    async key => {
      await mountForm();
      await fill('Ana', 'Monday');
      const event = await press(fields()[0], { [key]: true });

      expect(event.defaultPrevented).toBe(true);
      expect(onSendMessage).not.toHaveBeenCalled();
    }
  );

  it('goes to the next empty field while something is missing', async () => {
    await mountForm();
    await fill('Ana');
    await press(fields()[0]);
    expect(document.activeElement).toBe(fields()[1].element);

    // Only spaces is still empty, and after the last field it starts again.
    await fill('  ', 'Monday');
    await press(fields()[1]);
    expect(document.activeElement).toBe(fields()[0].element);
    expect(onSendMessage).not.toHaveBeenCalled();
  });

  it('does not require the name of the document', async () => {
    await mountForm({
      template: template('Your receipt', [
        { type: 'HEADER', format: 'DOCUMENT' },
      ]),
    });
    expect(fields()).toHaveLength(2);

    await press(fields()[1]);
    expect(document.activeElement).toBe(fields()[0].element);
    expect(onSendMessage).not.toHaveBeenCalled();

    await fill('https://files.test/receipt.pdf');
    await press(fields()[0]);
    expect(onSendMessage).toHaveBeenCalledTimes(1);
  });

  it('asks for the value of a button before it sends', async () => {
    await mountForm({
      template: template('Your order {{1}}', [
        {
          type: 'BUTTONS',
          buttons: [
            { type: 'URL', text: 'Track', url: 'https://shop.test/{{1}}' },
          ],
        },
      ]),
    });
    await fill('42');
    await press(fields()[0]);
    expect(document.activeElement).toBe(fields()[1].element);

    await fill('42', 'abc');
    await press(fields()[1]);
    expect(onSendMessage).toHaveBeenCalledTimes(1);
  });

  it.each([{ isComposing: true }, { keyCode: 229 }])(
    'does not send while the keyboard composes a letter (%o)',
    async init => {
      await mountForm();
      await fill('Ana', 'Monday');
      const event = await press(fields()[0], init);

      expect(event.defaultPrevented).toBe(false);
      expect(onSendMessage).not.toHaveBeenCalled();
    }
  );

  it('does not send with a held key', async () => {
    await mountForm();
    await fill('Ana', 'Monday');
    const event = await press(fields()[1], { repeat: true });

    expect(event.defaultPrevented).toBe(true);
    expect(onSendMessage).not.toHaveBeenCalled();
  });

  it('sends once with repeated Enter and clicks', async () => {
    await mountForm();
    await fill('Ana', 'Monday');
    await press(fields()[1]);
    await press(fields()[1]);
    await send().trigger('click');
    await press(send());

    expect(onSendMessage).toHaveBeenCalledTimes(1);
  });

  it('sends once with a click and then Enter', async () => {
    await mountForm();
    await fill('Ana', 'Monday');
    await send().trigger('click');
    await press(send());

    expect(onSendMessage).toHaveBeenCalledTimes(1);
  });

  it('only goes back with Enter on the back button', async () => {
    await mountForm();
    await fill('Ana', 'Monday');
    await press(back());

    expect(onBack).toHaveBeenCalledTimes(1);
    expect(onSendMessage).not.toHaveBeenCalled();
  });

  it('starts on the send button when there is nothing to fill', async () => {
    await mountForm({ template: NO_FIELDS });
    expect(document.activeElement).toBe(send().element);

    // The end of the Enter that chose the template: still held, then released.
    await press(send(), { repeat: true });
    await send().trigger('keyup', { key: 'Enter' });
    expect(onSendMessage).not.toHaveBeenCalled();

    await press(send());
    expect(onSendMessage).toHaveBeenCalledTimes(1);
  });

  it('does not open the keyboard of a phone', async () => {
    finePointer = false;
    isNarrowTouchScreen.value = true;
    await mountForm();

    expect(document.activeElement).toBe(back().element);
    expect(send().text()).toBe('Send');
    expect(fields()[0].attributes('enterkeyhint')).toBe('next');

    await fill('Ana', 'Monday');
    expect(fields()[0].attributes('enterkeyhint')).toBe('send');
  });

  it('shows the key on the button', async () => {
    await mountForm();
    expect(send().text()).toBe('Send (↵)');
  });

  it('does nothing where the message does not leave right away', async () => {
    await mountForm({ sendOnEnter: false });
    expect(document.activeElement).toBe(document.body);
    expect(send().text()).toBe('Send');

    await fill('Ana', 'Monday');
    await press(fields()[1]);
    expect(onSendMessage).not.toHaveBeenCalled();
  });
});
