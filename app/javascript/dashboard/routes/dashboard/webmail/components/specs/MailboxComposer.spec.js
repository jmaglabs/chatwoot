import { ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import WebmailAPI from 'dashboard/api/webmail';
import { useAlert } from 'dashboard/composables';
import MailboxComposer from '../MailboxComposer.vue';

const { router, getters, signatureFlag } = vi.hoisted(() => ({
  router: { push: vi.fn(), replace: vi.fn(), back: vi.fn() },
  getters: {},
  signatureFlag: { value: false },
}));

vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRouter: () => router,
}));

vi.mock('dashboard/api/webmail', () => ({
  default: {
    compose: vi.fn(),
    getDraft: vi.fn(),
    createDraft: vi.fn(),
    updateDraft: vi.fn(),
    deleteDraft: vi.fn(),
  },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: key => getters[key],
}));

vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    fetchSignatureFlagFromUISettings: () => signatureFlag.value,
  }),
}));

const MailboxRecipientFields = {
  props: ['to', 'cc', 'bcc', 'toError'],
  emits: ['update:to', 'update:cc', 'update:bcc'],
  template: `
    <div
      data-test="recipients"
      :data-to="to.join(',')"
      :data-to-error="toError"
    />
  `,
};

const MessageEditor = {
  props: ['modelValue', 'hasErrors'],
  emits: ['update:modelValue'],
  template: `
    <textarea
      data-test="editor"
      :value="modelValue"
      :data-has-errors="String(hasErrors)"
      @input="$emit('update:modelValue', $event.target.value)"
    />
  `,
};

const MailboxComposerActions = {
  props: ['acceptedTypes', 'isSending', 'isSavingDraft'],
  emits: ['attach', 'discard', 'saveDraft', 'send'],
  template: `
    <div>
      <button type="button" data-test="send" @click="$emit('send')" />
      <button type="button" data-test="save-draft" @click="$emit('saveDraft')" />
      <button type="button" data-test="discard" @click="$emit('discard')" />
    </div>
  `,
};

const Dialog = {
  props: ['title', 'description', 'confirmButtonLabel', 'isLoading', 'type'],
  emits: ['confirm'],
  data: () => ({ isOpen: false }),
  methods: {
    open() {
      this.isOpen = true;
    },
    close() {
      this.isOpen = false;
    },
  },
  template: `
    <div v-if="isOpen" data-test="discard-dialog" :data-type="type">
      <button type="button" data-test="discard-confirm" @click="$emit('confirm')" />
    </div>
  `,
};

const accounts = [
  { id: 4, name: 'Suporte', email: 'suporte@acme.com' },
  { id: 7, name: 'Vendas', email: 'vendas@acme.com' },
];

const mountComposer = async (props = {}) => {
  const wrapper = mount(MailboxComposer, {
    props: { accountId: 1, inboxId: 4, accounts, ...props },
    global: {
      stubs: {
        MailboxRecipientFields,
        MessageEditor,
        MailboxComposerActions,
        AttachmentPreviews: true,
        Dialog,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, dataTest) => wrapper.find(`[data-test="${dataTest}"]`);

const fromSelect = wrapper => find(wrapper, 'composer-from').find('select');

const fillForm = async (
  wrapper,
  { from = '4', subject = '  Proposta  ' } = {}
) => {
  await fromSelect(wrapper).setValue(from);
  wrapper
    .findComponent(MailboxRecipientFields)
    .vm.$emit('update:to', ['ana@cliente.com']);
  await find(wrapper, 'composer-subject').setValue(subject);
  await find(wrapper, 'editor').setValue('Olá **Ana**');
};

describe('MailboxComposer', () => {
  beforeEach(() => {
    getters.getMessageSignature = ref('');
    getters['globalConfig/get'] = ref({});
    signatureFlag.value = false;
    window.history.replaceState({}, '');
  });

  describe('sender', () => {
    it('starts without a sender even when an account is selected', async () => {
      const wrapper = await mountComposer({ inboxId: 4 });
      const options = fromSelect(wrapper).findAll('option');

      expect(fromSelect(wrapper).element.value).toBe('');
      expect(options[0].text()).toBe('WEBMAIL.COMPOSER.FROM_PLACEHOLDER');
      expect(options[0].attributes('disabled')).toBeDefined();
      expect(options.slice(1).map(option => option.text())).toEqual([
        'Suporte <suporte@acme.com>',
        'Vendas <vendas@acme.com>',
      ]);
    });
  });

  describe('validation', () => {
    it('explains every missing field and does not send', async () => {
      const wrapper = await mountComposer();
      await find(wrapper, 'send').trigger('click');

      expect(find(wrapper, 'from-error').text()).toBe(
        'WEBMAIL.COMPOSER.ERRORS.FROM'
      );
      expect(find(wrapper, 'recipients').attributes('data-to-error')).toBe(
        'WEBMAIL.COMPOSER.ERRORS.TO'
      );
      expect(find(wrapper, 'subject-error').text()).toBe(
        'WEBMAIL.COMPOSER.ERRORS.SUBJECT'
      );
      expect(find(wrapper, 'content-error').text()).toBe(
        'WEBMAIL.COMPOSER.ERRORS.CONTENT'
      );
      expect(find(wrapper, 'editor').attributes('data-has-errors')).toBe(
        'true'
      );
      expect(WebmailAPI.compose).not.toHaveBeenCalled();
    });

    it('clears each message as soon as the field is filled', async () => {
      const wrapper = await mountComposer();
      await find(wrapper, 'send').trigger('click');
      await fillForm(wrapper);

      expect(find(wrapper, 'from-error').exists()).toBe(false);
      expect(
        find(wrapper, 'recipients').attributes('data-to-error')
      ).toBeFalsy();
      expect(find(wrapper, 'subject-error').exists()).toBe(false);
      expect(find(wrapper, 'content-error').exists()).toBe(false);
    });

    it('does not accept a subject with only spaces', async () => {
      const wrapper = await mountComposer();
      await fillForm(wrapper, { subject: '   ' });
      await find(wrapper, 'send').trigger('click');

      expect(find(wrapper, 'subject-error').exists()).toBe(true);
      expect(WebmailAPI.compose).not.toHaveBeenCalled();
    });

    it('does not count the signature as a message', async () => {
      getters.getMessageSignature = ref('Att, Bia');
      signatureFlag.value = true;
      const wrapper = await mountComposer();
      expect(find(wrapper, 'editor').element.value).toContain('Att, Bia');

      await find(wrapper, 'send').trigger('click');

      expect(find(wrapper, 'content-error').exists()).toBe(true);
    });

    it('accepts an attachment without text', async () => {
      WebmailAPI.compose.mockResolvedValue({ data: { id: 77 } });
      const wrapper = await mountComposer();
      await fillForm(wrapper);
      await find(wrapper, 'editor').setValue('');
      const file = new File(['pdf'], 'proposta.pdf', {
        type: 'application/pdf',
      });
      wrapper.findComponent(MailboxComposerActions).vm.$emit('attach', [file]);
      await find(wrapper, 'send').trigger('click');
      await flushPromises();

      expect(find(wrapper, 'content-error').exists()).toBe(false);
      expect(WebmailAPI.compose).toHaveBeenCalledWith(
        expect.objectContaining({ content: '', files: [file] })
      );
    });
  });

  describe('sending', () => {
    it('sends the email and opens it in Sent', async () => {
      WebmailAPI.compose.mockResolvedValue({ data: { id: 77 } });
      const wrapper = await mountComposer();
      await fillForm(wrapper, { from: '7' });
      await find(wrapper, 'send').trigger('click');
      await flushPromises();

      expect(WebmailAPI.compose).toHaveBeenCalledWith({
        inboxId: 7,
        toEmails: ['ana@cliente.com'],
        ccEmails: [],
        bccEmails: [],
        subject: 'Proposta',
        content: 'Olá **Ana**',
        files: [],
        draftId: undefined,
      });
      expect(useAlert).toHaveBeenCalledWith('WEBMAIL.COMPOSER.SENT');
      expect(wrapper.emitted('changed')).toEqual([
        [{ action: 'compose', ids: [77] }],
      ]);
      expect(router.replace).toHaveBeenCalledWith({
        name: 'webmail_thread',
        params: { accountId: 1, folder: 'sent', conversationId: 77 },
        query: { inbox_id: '4' },
      });
    });

    it('shows the reason the server refused the email', async () => {
      WebmailAPI.compose.mockRejectedValue({
        response: { status: 422, data: { error: 'Endereço inválido: x@' } },
      });
      const wrapper = await mountComposer();
      await fillForm(wrapper);
      await find(wrapper, 'send').trigger('click');
      await flushPromises();

      expect(useAlert).toHaveBeenCalledWith('Endereço inválido: x@');
      expect(router.replace).not.toHaveBeenCalled();
      expect(find(wrapper, 'composer-form').exists()).toBe(true);
    });
  });

  describe('drafts', () => {
    it('saves a new draft and keeps its id in the address', async () => {
      WebmailAPI.createDraft.mockResolvedValue({ data: { id: 31 } });
      WebmailAPI.updateDraft.mockResolvedValue({ data: { id: 31 } });
      const wrapper = await mountComposer();
      await find(wrapper, 'composer-subject').setValue('Rascunho');
      await find(wrapper, 'save-draft').trigger('click');
      await flushPromises();

      expect(WebmailAPI.createDraft).toHaveBeenCalledWith({
        mode: 'new',
        inboxId: null,
        toEmails: [],
        ccEmails: [],
        bccEmails: [],
        subject: 'Rascunho',
        content: '',
      });
      expect(useAlert).toHaveBeenCalledWith('WEBMAIL.COMPOSER.DRAFT_SAVED');
      expect(router.replace).toHaveBeenCalledWith({
        name: 'webmail_compose',
        params: { accountId: 1 },
        query: { inbox_id: '4', draft: '31' },
      });

      await wrapper.setProps({ draftId: 31 });
      await find(wrapper, 'save-draft').trigger('click');
      await flushPromises();

      expect(WebmailAPI.getDraft).not.toHaveBeenCalled();
      expect(WebmailAPI.updateDraft).toHaveBeenCalledWith(
        31,
        expect.objectContaining({ subject: 'Rascunho' })
      );
      expect(router.replace).toHaveBeenCalledTimes(1);
    });

    it('warns that attachments are not kept in drafts', async () => {
      WebmailAPI.createDraft.mockResolvedValue({ data: { id: 31 } });
      const wrapper = await mountComposer();
      const file = new File(['pdf'], 'proposta.pdf', {
        type: 'application/pdf',
      });
      wrapper.findComponent(MailboxComposerActions).vm.$emit('attach', [file]);
      await find(wrapper, 'save-draft').trigger('click');
      await flushPromises();

      expect(useAlert).toHaveBeenCalledWith(
        'WEBMAIL.COMPOSER.DRAFT_SAVED. WEBMAIL.COMPOSER.DRAFT_NO_ATTACHMENTS'
      );
    });

    it('continues a saved draft', async () => {
      WebmailAPI.getDraft.mockResolvedValue({
        data: {
          id: 31,
          mode: 'new',
          inbox_id: 7,
          to_emails: ['ana@cliente.com'],
          subject: 'Proposta',
          content: 'Texto salvo',
        },
      });
      const wrapper = await mountComposer({ draftId: 31 });

      expect(WebmailAPI.getDraft).toHaveBeenCalledWith(31);
      expect(fromSelect(wrapper).element.value).toBe('7');
      expect(find(wrapper, 'recipients').attributes('data-to')).toBe(
        'ana@cliente.com'
      );
      expect(find(wrapper, 'composer-subject').element.value).toBe('Proposta');
      expect(find(wrapper, 'editor').element.value).toBe('Texto salvo');
    });

    it('opens reply drafts inside their thread', async () => {
      WebmailAPI.getDraft.mockResolvedValue({
        data: { id: 32, mode: 'reply', conversation_id: 42 },
      });
      await mountComposer({ draftId: 32 });

      expect(router.replace).toHaveBeenCalledWith({
        name: 'webmail_thread',
        params: { accountId: 1, folder: 'drafts', conversationId: 42 },
        query: { inbox_id: '4', draft: '32' },
      });
    });

    it('starts a blank email when the draft cannot be opened', async () => {
      WebmailAPI.getDraft.mockRejectedValue(new Error('offline'));
      const wrapper = await mountComposer({ draftId: 33 });

      expect(useAlert).toHaveBeenCalledWith(
        'WEBMAIL.COMPOSER.DRAFT_LOAD_ERROR'
      );
      expect(find(wrapper, 'composer-form').exists()).toBe(true);
      expect(router.replace).toHaveBeenCalledWith({
        name: 'webmail_compose',
        params: { accountId: 1 },
        query: { inbox_id: '4' },
      });
    });
  });

  describe('discard', () => {
    it('just closes an unsaved email', async () => {
      const wrapper = await mountComposer();
      await find(wrapper, 'discard').trigger('click');

      expect(find(wrapper, 'discard-dialog').exists()).toBe(false);
      expect(WebmailAPI.deleteDraft).not.toHaveBeenCalled();
      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_dashboard',
        params: { accountId: 1 },
        query: { inbox_id: '4' },
      });
    });

    it('asks before deleting a saved draft', async () => {
      WebmailAPI.getDraft.mockResolvedValue({
        data: { id: 31, mode: 'new', subject: 'Proposta' },
      });
      WebmailAPI.deleteDraft.mockResolvedValue({});
      const wrapper = await mountComposer({ draftId: 31 });

      await find(wrapper, 'discard').trigger('click');
      expect(WebmailAPI.deleteDraft).not.toHaveBeenCalled();
      expect(find(wrapper, 'discard-dialog').attributes('data-type')).toBe(
        'edit'
      );

      await find(wrapper, 'discard-confirm').trigger('click');
      await flushPromises();

      expect(WebmailAPI.deleteDraft).toHaveBeenCalledWith(31);
      expect(useAlert).toHaveBeenCalledWith('WEBMAIL.DRAFTS.DELETED');
      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_folder',
        params: { accountId: 1, folder: 'drafts' },
        query: { inbox_id: '4' },
      });
    });
  });
});
