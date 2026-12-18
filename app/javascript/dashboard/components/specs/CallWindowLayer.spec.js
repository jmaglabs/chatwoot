import { enableAutoUnmount, mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import { createI18n } from 'vue-i18n';
import { OnClickOutside } from '@vueuse/components';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import CallWindowLayer from '../CallWindowLayer.vue';

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: false }),
}));

enableAutoUnmount(afterEach);

const i18n = createI18n({ legacy: false, locale: 'en', messages: { en: {} } });

const mountLayer = () =>
  mount(
    {
      components: { CallWindowLayer },
      template:
        '<div id="dock"><CallWindowLayer><button id="answer" /></CallWindowLayer></div>',
    },
    { attachTo: document.body }
  );

const mountDialog = () =>
  mount(Dialog, {
    props: { title: 'Contato' },
    global: { plugins: [i18n], directives: { tooltip: () => {} } },
    attachTo: document.body,
  });

const answerHome = () =>
  document.querySelector('#answer').closest('dialog, #dock');

describe('CallWindowLayer', () => {
  beforeEach(() => {
    HTMLDialogElement.prototype.showModal = function showModal() {
      this.setAttribute('open', '');
    };
    HTMLDialogElement.prototype.close = function close() {
      this.removeAttribute('open');
    };
  });

  it('stays in the corner while no window is open', () => {
    mountLayer();
    expect(answerHome().id).toBe('dock');
  });

  it('moves into the top window and back when it closes', async () => {
    mountLayer();
    const first = mountDialog();
    const second = mountDialog();

    first.vm.open();
    await nextTick();
    const firstDialog = answerHome();
    expect(firstDialog.tagName).toBe('DIALOG');

    second.vm.open();
    await nextTick();
    expect(answerHome().tagName).toBe('DIALOG');
    expect(answerHome()).not.toBe(firstDialog);

    second.vm.close();
    await nextTick();
    expect(answerHome()).toBe(firstDialog);

    first.vm.close();
    await nextTick();
    expect(answerHome().id).toBe('dock');
  });

  it('reserves room in the window only while the call is there', async () => {
    const sizes = { left: 40, right: 360, height: 130 };
    vi.spyOn(Element.prototype, 'getBoundingClientRect').mockReturnValue(sizes);
    const observers = [];
    vi.stubGlobal(
      'ResizeObserver',
      vi.fn(callback => {
        observers.push(callback);
        return { observe: vi.fn(), disconnect: vi.fn() };
      })
    );
    const showPopover = vi.fn();
    HTMLElement.prototype.showPopover = showPopover;

    mountLayer();
    const dialog = mountDialog();
    dialog.vm.open();
    await nextTick();
    await nextTick();
    const element = answerHome();
    observers.at(-1)();

    expect(showPopover).toHaveBeenCalled();
    expect(element.style.getPropertyValue('--call-space')).toBe('162px');
    expect(element.style.overflowY).toBe('auto');

    dialog.vm.close();
    await nextTick();
    expect(element.style.getPropertyValue('--call-space')).toBe('0px');
    expect(element.style.overflowY).toBe('');

    delete HTMLElement.prototype.showPopover;
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('survives a window that is removed while open', async () => {
    mountLayer();
    const dialog = mountDialog();
    dialog.vm.open();
    await nextTick();

    dialog.unmount();
    await nextTick();
    expect(answerHome().id).toBe('dock');
  });

  it('keeps the window open when the agent clicks on the call', async () => {
    mountLayer();
    const dialog = mountDialog();
    dialog.vm.open();
    await nextTick();
    const clickOutside = target =>
      dialog.findComponent(OnClickOutside).vm.$emit('trigger', { target });

    clickOutside(document.querySelector('#answer'));
    expect(dialog.emitted('close')).toBeUndefined();

    clickOutside(document.body);
    expect(dialog.emitted('close')).toHaveLength(1);
  });
});
