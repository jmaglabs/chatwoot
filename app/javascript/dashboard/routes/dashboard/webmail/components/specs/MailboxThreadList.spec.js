import { config, flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import FloatingVue from 'floating-vue';
import WebmailAPI from 'dashboard/api/webmail';
import { useAlert } from 'dashboard/composables';
import ptBR from 'dashboard/i18n/locale/pt_BR/webmail.json';
import MailboxThreadList from '../MailboxThreadList.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

vi.mock('dashboard/api/webmail', () => ({
  default: { bulkUpdate: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

// Only the Webmail messages, in Portuguese, so the copy can be checked.
config.global.plugins = [
  createI18n({
    legacy: false,
    locale: 'pt_BR',
    messages: { pt_BR: ptBR },
  }),
  FloatingVue,
];

const DropdownMenu = {
  props: ['menuItems'],
  emits: ['action'],
  template: `
    <div>
      <button
        v-for="item in menuItems"
        :key="item.value"
        type="button"
        :data-test="'menu-' + item.value"
        @click="$emit('action', item)"
      >{{ item.label }}</button>
    </div>
  `,
};

const MailboxLabelMenu = {
  props: ['labels'],
  emits: ['select'],
  template: `
    <div>
      <button
        v-for="label in labels"
        :key="label.title"
        type="button"
        :data-test="'pick-' + label.title"
        @click="$emit('select', label.title)"
      >{{ label.title }}</button>
    </div>
  `,
};

const threads = [
  {
    id: 11,
    subject: 'Pedido 123',
    snippet: 'Olá, segue o pedido',
    unread: true,
    starred: false,
    labels: ['vip'],
    has_attachments: true,
    messages_count: 2,
    inbox_id: 4,
    inbox_name: 'Suporte',
    last_activity_at: 1765800000,
    contact: { name: 'Ana', email: 'ana@cliente.com' },
  },
  {
    id: 12,
    subject: '',
    snippet: '',
    unread: false,
    starred: true,
    labels: ['cobranca'],
    inbox_id: 7,
    inbox_name: 'Vendas',
    last_activity_at: 1765700000,
    contact: { email: 'beto@cliente.com' },
  },
];

const labels = [
  { id: 1, title: 'vip', color: '#ff0000' },
  { id: 2, title: 'cobranca', color: '#00ff00' },
  { id: 3, title: 'parceiros', color: '#0000ff' },
];

const mountList = (props = {}) =>
  mount(MailboxThreadList, {
    props: {
      accountId: 1,
      folder: 'inbox',
      threads,
      meta: { total: 2, page: 1, perPage: 25 },
      labels,
      ...props,
    },
    global: {
      stubs: { RouterLink: RouterLinkStub, DropdownMenu, MailboxLabelMenu },
    },
  });

const find = (wrapper, dataTest) => wrapper.find(`[data-test="${dataTest}"]`);

const selectRow = (wrapper, id) =>
  find(wrapper, `thread-row-${id}`)
    .find('input[type="checkbox"]')
    .setValue(true);

describe('MailboxThreadList', () => {
  beforeEach(() => {
    WebmailAPI.bulkUpdate.mockResolvedValue({ data: {} });
  });

  describe('sync footer', () => {
    it('shows the last sync under the list and refreshes from it', async () => {
      const wrapper = mountList({
        syncAccounts: [
          {
            id: 4,
            email: 'suporte@empresa.test',
            sync: { last_success_at: null, last_error_at: 1, error: 'ssl' },
          },
        ],
      });

      const footer = find(wrapper, 'sync-footer');
      expect(footer.text()).toContain('Ainda não sincronizou');
      expect(footer.text()).toContain('conexão segura (SSL/TLS)');
      await find(wrapper, 'sync-refresh').trigger('click');
      expect(wrapper.emitted('refresh')).toHaveLength(1);
    });

    it('has no footer for accounts without IMAP', () => {
      const wrapper = mountList({ syncAccounts: [{ id: 4 }] });
      expect(find(wrapper, 'sync-footer').exists()).toBe(false);
    });
  });

  describe('rows', () => {
    it('shows sender, subject, snippet, attachments and unread state', () => {
      const wrapper = mountList();
      const first = find(wrapper, 'thread-row-11');

      expect(first.text()).toContain('Ana');
      expect(first.text()).toContain('Olá, segue o pedido');
      expect(first.find('[data-test="thread-subject"]').classes()).toContain(
        'font-semibold'
      );
      expect(first.find('[aria-label="Tem anexos"]').exists()).toBe(true);
      expect(
        find(wrapper, 'thread-row-12')
          .find('[data-test="thread-subject"]')
          .text()
      ).toBe('(sem assunto)');
    });

    it('links each row to its read view keeping the list context', () => {
      const wrapper = mountList({
        inboxId: 4,
        query: 'pedido',
        meta: { total: 60, page: 2, perPage: 25 },
      });

      expect(
        wrapper.findAllComponents(RouterLinkStub).at(0).props('to')
      ).toEqual({
        name: 'webmail_thread',
        params: { accountId: 1, folder: 'inbox', conversationId: 11 },
        query: { inbox_id: '4', page: '2', q: 'pedido' },
      });
    });

    it('shows the recipient in the sent folder', () => {
      const wrapper = mountList({ folder: 'sent' });

      expect(find(wrapper, 'thread-row-11').text()).toContain('Para: Ana');
    });

    it('shows the account of each row only with all accounts', () => {
      expect(find(mountList(), 'thread-inbox').exists()).toBe(false);

      const wrapper = mountList({ showInbox: true });
      expect(
        wrapper.findAll('[data-test="thread-inbox"]').map(chip => chip.text())
      ).toEqual(['Suporte', 'Vendas']);
    });
  });

  describe('selection', () => {
    it('shows the bulk actions only when something is selected', async () => {
      const wrapper = mountList();
      expect(find(wrapper, 'list-action-archive').exists()).toBe(false);

      await selectRow(wrapper, 11);

      expect(find(wrapper, 'selected-count').text()).toBe('1 selecionado');
      expect(find(wrapper, 'list-action-archive').exists()).toBe(true);
      expect(find(wrapper, 'list-action-trash').exists()).toBe(true);
      expect(
        find(wrapper, 'select-all').find('input').element.indeterminate
      ).toBe(true);
    });

    it('selects and clears every row with select all', async () => {
      const wrapper = mountList();
      const selectAll = find(wrapper, 'select-all').find('input');

      await selectAll.setValue(true);
      expect(find(wrapper, 'selected-count').text()).toBe('2 selecionados');
      expect(find(wrapper, 'thread-row-12').classes()).toContain(
        'bg-n-alpha-2'
      );

      await selectAll.setValue(false);
      expect(find(wrapper, 'selected-count').exists()).toBe(false);
    });

    it('disables select all on an empty list', () => {
      const wrapper = mountList({ threads: [] });

      expect(
        find(wrapper, 'select-all').find('input').attributes('disabled')
      ).toBeDefined();
    });

    it('drops selected rows that leave the list', async () => {
      const wrapper = mountList();
      await selectRow(wrapper, 11);
      await wrapper.setProps({ threads: [threads[1]] });

      expect(find(wrapper, 'selected-count').exists()).toBe(false);
    });
  });

  describe('bulk actions', () => {
    it('archives the selected threads and clears the selection', async () => {
      const wrapper = mountList();
      await selectRow(wrapper, 11);
      await selectRow(wrapper, 12);
      await find(wrapper, 'list-action-archive').trigger('click');
      await flushPromises();

      expect(WebmailAPI.bulkUpdate).toHaveBeenCalledWith({
        ids: [11, 12],
        action: 'archive',
        labels: undefined,
      });
      expect(useAlert).toHaveBeenCalledWith('2 e-mails arquivados');
      expect(wrapper.emitted('changed')).toEqual([
        [{ action: 'archive', ids: [11, 12] }],
      ]);
      expect(find(wrapper, 'selected-count').exists()).toBe(false);
    });

    it('keeps the selection when the action fails', async () => {
      WebmailAPI.bulkUpdate.mockRejectedValue(new Error('offline'));
      const wrapper = mountList();
      await selectRow(wrapper, 11);
      await find(wrapper, 'list-action-trash').trigger('click');
      await flushPromises();

      expect(useAlert).toHaveBeenCalledWith(ptBR.WEBMAIL.ACTIONS.ERROR);
      expect(wrapper.emitted('changed')).toBeUndefined();
      expect(find(wrapper, 'selected-count').text()).toBe('1 selecionado');
    });

    it('runs actions of the more menu', async () => {
      const wrapper = mountList();
      await selectRow(wrapper, 11);
      await find(wrapper, 'list-more').trigger('click');
      await find(wrapper, 'menu-unread').trigger('click');
      await flushPromises();

      expect(WebmailAPI.bulkUpdate).toHaveBeenCalledWith({
        ids: [11],
        action: 'unread',
        labels: undefined,
      });
      expect(find(wrapper, 'list-more-menu').exists()).toBe(false);
    });

    it('asks for the label to add', async () => {
      const wrapper = mountList();
      await selectRow(wrapper, 11);
      await find(wrapper, 'list-more').trigger('click');
      await find(wrapper, 'menu-add_labels').trigger('click');

      const picker = find(wrapper, 'list-label-menu');
      expect(picker.findAll('button').map(button => button.text())).toEqual([
        'vip',
        'cobranca',
        'parceiros',
      ]);

      await find(wrapper, 'pick-parceiros').trigger('click');
      await flushPromises();

      expect(WebmailAPI.bulkUpdate).toHaveBeenCalledWith({
        ids: [11],
        action: 'add_labels',
        labels: ['parceiros'],
      });
    });

    it('only offers labels of the selected threads for removal', async () => {
      const wrapper = mountList();
      await selectRow(wrapper, 12);
      await find(wrapper, 'list-more').trigger('click');
      await find(wrapper, 'menu-remove_labels').trigger('click');

      expect(
        find(wrapper, 'list-label-menu')
          .findAll('button')
          .map(button => button.text())
      ).toEqual(['cobranca']);
    });

    it('offers the actions of each folder', async () => {
      const trash = mountList({ folder: 'trash' });
      await selectRow(trash, 11);
      expect(find(trash, 'list-action-restore').exists()).toBe(true);
      expect(find(trash, 'list-action-trash').exists()).toBe(false);
      expect(find(trash, 'list-action-delete_forever').exists()).toBe(false);

      const spam = mountList({ folder: 'spam' });
      await selectRow(spam, 11);
      expect(find(spam, 'list-action-not_spam').exists()).toBe(true);
    });
  });

  describe('star', () => {
    it('stars a thread right away without a confirmation', async () => {
      const wrapper = mountList();
      await find(wrapper, 'thread-row-11')
        .find('[data-test="thread-star"]')
        .trigger('click');
      await flushPromises();

      expect(wrapper.emitted('patch')).toEqual([
        [{ ids: [11], changes: { starred: true } }],
      ]);
      expect(WebmailAPI.bulkUpdate).toHaveBeenCalledWith({
        ids: [11],
        action: 'star',
        labels: undefined,
      });
      expect(useAlert).not.toHaveBeenCalled();
      expect(wrapper.emitted('changed')).toEqual([
        [{ action: 'star', ids: [11] }],
      ]);
    });

    it('puts the star back when the request fails', async () => {
      WebmailAPI.bulkUpdate.mockRejectedValue(new Error('offline'));
      const wrapper = mountList();
      await find(wrapper, 'thread-row-12')
        .find('[data-test="thread-star"]')
        .trigger('click');
      await flushPromises();

      expect(wrapper.emitted('patch')).toEqual([
        [{ ids: [12], changes: { starred: false } }],
        [{ ids: [12], changes: { starred: true } }],
      ]);
      expect(wrapper.emitted('changed')).toBeUndefined();
    });
  });

  describe('pagination', () => {
    it('shows the range and moves between pages', async () => {
      const wrapper = mountList({ meta: { total: 128, page: 2, perPage: 25 } });

      expect(find(wrapper, 'pagination').text()).toBe('26–50 de 128');
      await find(wrapper, 'previous-page').trigger('click');
      await find(wrapper, 'next-page').trigger('click');
      expect(wrapper.emitted('page')).toEqual([[1], [3]]);
    });

    it('disables the arrows at the ends', () => {
      const wrapper = mountList({ meta: { total: 2, page: 1, perPage: 25 } });

      expect(find(wrapper, 'pagination').text()).toBe('1–2 de 2');
      expect(find(wrapper, 'previous-page').attributes('disabled')).toBe('');
      expect(find(wrapper, 'next-page').attributes('disabled')).toBe('');
    });
  });

  describe('states', () => {
    it('shows a skeleton while the first page loads', () => {
      const wrapper = mountList({ threads: [], isLoading: true });

      expect(find(wrapper, 'list-skeleton').exists()).toBe(true);
      expect(find(wrapper, 'list-empty').exists()).toBe(false);
    });

    it('shows the error with a retry button', async () => {
      const wrapper = mountList({ threads: [], hasError: true });

      expect(find(wrapper, 'list-error').text()).toContain(
        'Não foi possível carregar os e-mails.'
      );
      await find(wrapper, 'list-error').find('button').trigger('click');
      expect(wrapper.emitted('refresh')).toHaveLength(1);
    });

    it.each([
      ['inbox', ptBR.WEBMAIL.EMPTY.INBOX],
      ['starred', ptBR.WEBMAIL.EMPTY.STARRED],
      ['sent', ptBR.WEBMAIL.EMPTY.SENT],
      ['archived', ptBR.WEBMAIL.EMPTY.ARCHIVED],
      ['spam', ptBR.WEBMAIL.EMPTY.SPAM],
      ['trash', ptBR.WEBMAIL.EMPTY.TRASH],
    ])('explains the empty %s folder', (folder, message) => {
      const wrapper = mountList({ folder, threads: [] });

      expect(find(wrapper, 'list-empty').text()).toBe(message);
    });

    it('explains empty labels and searches', () => {
      expect(
        find(
          mountList({ folder: null, label: 'vip', threads: [] }),
          'list-empty'
        ).text()
      ).toBe(ptBR.WEBMAIL.EMPTY.LABEL);
      expect(
        find(mountList({ query: 'boleto', threads: [] }), 'list-empty').text()
      ).toBe('Nenhum e-mail encontrado para “boleto”.');
    });

    it('refreshes from the toolbar', async () => {
      const wrapper = mountList();
      await find(wrapper, 'list-refresh').trigger('click');

      expect(wrapper.emitted('refresh')).toHaveLength(1);
    });
  });

  it('offers only personal actions to a role that cannot change conversations', async () => {
    denied.add('conversation_update');
    const wrapper = mountList();
    await selectRow(wrapper, 11);

    expect(find(wrapper, 'list-action-archive').exists()).toBe(false);
    await find(wrapper, 'list-more').trigger('click');
    expect(find(wrapper, 'menu-unread').exists()).toBe(true);
    expect(find(wrapper, 'menu-add_labels').exists()).toBe(false);
  });
});
