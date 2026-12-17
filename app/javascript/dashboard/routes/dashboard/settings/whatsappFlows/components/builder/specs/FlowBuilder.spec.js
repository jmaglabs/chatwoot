import { mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import { withFullI18n } from 'test-i18n';
import FlowBuilder from '../FlowBuilder.vue';
import { newBlock, newFlowModel } from '../blocks';
import { generateFlowJson } from '../generator';

withFullI18n();

const startModel = () =>
  newFlowModel({
    title: 'Dados',
    footerLabel: 'Submit',
    blocks: [{ ...newBlock('shortText'), label: 'Nome' }],
  });

const mountBuilder = (props = {}) =>
  mount(FlowBuilder, {
    props: { initialModel: startModel(), ...props },
    attachTo: document.body,
  });

const pages = wrapper =>
  wrapper
    .findAll('[data-test-id="flow-builder-page"]')
    .map(row => row.find('[data-test-id="flow-builder-page-select"]').text());
const lastModel = wrapper => wrapper.emitted('change').at(-1)[0];
const previewTitle = wrapper =>
  wrapper.find('[data-test-id="flow-phone-preview-title"]').text();

describe('FlowBuilder', () => {
  it('adds, renames, reorders and deletes pages', async () => {
    const wrapper = mountBuilder();
    expect(pages(wrapper)).toEqual(['1. Dados']);
    expect(
      wrapper.find('[data-test-id="flow-builder-page-remove"]').attributes()
    ).toHaveProperty('disabled');

    await wrapper
      .find('[data-test-id="flow-builder-add-page"]')
      .trigger('click');
    expect(pages(wrapper)).toEqual(['1. Dados', '2. Page 2']);
    // The old last page now goes on; the new one ends the flow.
    expect(lastModel(wrapper).screens.map(s => s.footerLabel)).toEqual([
      'Continue',
      'Submit',
    ]);
    expect(
      wrapper.find('[data-test-id="flow-builder-footer-hint"]').text()
    ).toBe('Last page: the button ends the flow and sends the answers.');

    await wrapper
      .find('[data-test-id="flow-builder-page-title"]')
      .setValue('Contato');
    expect(pages(wrapper)).toEqual(['1. Dados', '2. Contato']);
    expect(previewTitle(wrapper)).toBe('Contato');

    const secondRow = wrapper.findAll('[data-test-id="flow-builder-page"]')[1];
    await secondRow.find('[aria-label="Move up"]').trigger('click');
    expect(pages(wrapper)).toEqual(['1. Contato', '2. Dados']);
    expect(
      wrapper.find('[data-test-id="flow-builder-footer-hint"]').text()
    ).toBe('The button goes to the next page: Dados.');

    await wrapper
      .findAll('[data-test-id="flow-builder-page-remove"]')[0]
      .trigger('click');
    expect(pages(wrapper)).toEqual(['1. Dados']);
    wrapper.unmount();
  });

  it('adds every kind of block and shows it on the phone preview', async () => {
    const wrapper = mountBuilder();
    await wrapper
      .find('[data-test-id="flow-builder-add-singleChoice"]')
      .trigger('click');
    const blocks = wrapper.findAll('[data-test-id="flow-builder-block"]');
    const choice = blocks[1];
    expect(choice.find('[data-test-id="flow-builder-block-type"]').text()).toBe(
      'Option list (pick one)'
    );
    await choice.find('[data-test-id="flow-builder-label"]').setValue('Plano');
    const options = choice.findAll('[data-test-id="flow-builder-option"]');
    await options[0].setValue('Mensal');
    await options[1].setValue('Anual');
    await choice
      .find('[data-test-id="flow-builder-add-option"]')
      .trigger('click');
    expect(choice.findAll('[data-test-id="flow-builder-option"]')).toHaveLength(
      3
    );
    await choice.findAll('[aria-label="Remove option 3"]')[0].trigger('click');

    const preview = wrapper.find('[data-test-id="flow-phone-preview"]');
    expect(preview.text()).toContain('Plano');
    expect(preview.text()).toContain('Mensal');
    expect(preview.text()).toContain('Anual');

    // Optional answers are marked on the phone, like WhatsApp does.
    await choice
      .find('[data-test-id="flow-builder-required"]')
      .trigger('click');
    expect(preview.text()).toContain('Plano (optional)');

    const json = generateFlowJson(lastModel(wrapper));
    expect(json.screens[0].layout.children[1]).toEqual({
      type: 'RadioButtonsGroup',
      name: 'plano',
      label: 'Plano',
      'data-source': [
        { id: 'mensal', title: 'Mensal' },
        { id: 'anual', title: 'Anual' },
      ],
    });

    await blocks[0]
      .find('[data-test-id="flow-builder-block-remove"]')
      .trigger('click');
    expect(wrapper.findAll('[data-test-id="flow-builder-block"]')).toHaveLength(
      1
    );
    wrapper.unmount();
  });

  it('walks through the pages on the preview with the footer button', async () => {
    const wrapper = mountBuilder();
    await wrapper
      .find('[data-test-id="flow-builder-add-page"]')
      .trigger('click');
    await wrapper
      .findAll('[data-test-id="flow-builder-page-select"]')[0]
      .trigger('click');
    expect(previewTitle(wrapper)).toBe('Dados');

    const footer = () =>
      wrapper.find('[data-test-id="flow-phone-preview-footer"]');
    expect(footer().text()).toBe('Continue');
    await footer().trigger('click');
    expect(previewTitle(wrapper)).toBe('Page 2');
    // The editor follows the page shown on the phone.
    expect(
      wrapper.find('[data-test-id="flow-builder-page-title"]').element.value
    ).toBe('Page 2');
    await footer().trigger('click');
    expect(
      wrapper.find('[data-test-id="flow-phone-preview"]').text()
    ).toContain('End of the flow');
    wrapper.unmount();
  });

  it('lists the problems only after a save attempt and jumps to the field', async () => {
    const wrapper = mountBuilder();
    await wrapper.find('[data-test-id="flow-builder-label"]').setValue('');
    expect(wrapper.find('[data-test-id="flow-builder-issues"]').exists()).toBe(
      false
    );
    expect(wrapper.vm.issues).toHaveLength(1);

    await wrapper.setProps({ showErrors: true });
    const issue = wrapper.find('[data-test-id="flow-builder-issue"]');
    expect(issue.text()).toBe('Dados · Short text: Write the question.');
    await issue.trigger('click');
    await nextTick();
    expect(document.activeElement).toBe(
      wrapper.find('[data-test-id="flow-builder-label"]').element
    );
    wrapper.unmount();
  });

  it('turns the preview into a tab on small screens', async () => {
    const wrapper = mountBuilder();
    const previewColumn = () =>
      wrapper.find('[data-test-id="flow-phone-preview"]').element.parentElement
        .parentElement;
    expect(previewColumn().className).toContain('hidden lg:block');

    await wrapper
      .find('[data-test-id="flow-builder-tab-preview"]')
      .trigger('click');
    expect(previewColumn().className).not.toContain('hidden');
    expect(
      wrapper.find('[data-test-id="flow-builder-page-editor"]').element
        .parentElement.className
    ).toContain('hidden lg:flex');
    wrapper.unmount();
  });

  it('refuses images that are not JPG or PNG or are over 300 KB', async () => {
    const wrapper = mountBuilder();
    await wrapper
      .find('[data-test-id="flow-builder-add-image"]')
      .trigger('click');
    const input = wrapper.find('[data-test-id="flow-builder-image-file"]');
    const choose = async file => {
      Object.defineProperty(input.element, 'files', {
        value: [file],
        configurable: true,
      });
      await input.trigger('change');
    };

    await choose(new File(['x'], 'a.gif', { type: 'image/gif' }));
    expect(
      wrapper.find('[data-test-id="flow-builder-image-error"]').text()
    ).toBe('Use a JPG or PNG image.');

    await choose(
      new File([new Uint8Array(301 * 1024)], 'b.png', { type: 'image/png' })
    );
    expect(
      wrapper.find('[data-test-id="flow-builder-image-error"]').text()
    ).toBe('The image is over 300 KB. Choose a smaller one.');

    // Three images per page at most (Meta's limit).
    await wrapper
      .find('[data-test-id="flow-builder-add-image"]')
      .trigger('click');
    await wrapper
      .find('[data-test-id="flow-builder-add-image"]')
      .trigger('click');
    expect(
      wrapper.find('[data-test-id="flow-builder-add-image"]').attributes()
    ).toHaveProperty('disabled');
    wrapper.unmount();
  });
});
