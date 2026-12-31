import { flushPromises, mount } from '@vue/test-utils';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeBase from '../components/CrmKnowledgeBase.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/api/crmKnowledgeItems', () => ({
  default: { get: vi.fn() },
}));
vi.mock('dashboard/api/crmKnowledgeFiles', () => ({
  default: {
    get: vi.fn(),
    show: vi.fn(),
    upload: vi.fn(),
    update: vi.fn(),
    delete: vi.fn(),
    download: vi.fn(),
  },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'description'],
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
    template: `<div>
      <div v-if="isOpen">
        <p data-testid="dialog-description">{{ description }}</p>
        <button type="button" data-testid="dialog-confirm" @click="$emit('confirm')" />
      </div>
      <slot name="description" /><slot />
    </div>`,
  },
}));

const drag = (name, types, files = []) => {
  const event = new Event(name, { bubbles: true, cancelable: true });
  event.dataTransfer = { types, files };
  document.body.dispatchEvent(event);
  return event;
};
const drop = files => drag('drop', ['Files'], files);

const file = (overrides = {}) => ({
  id: 1,
  name: 'Tabela de preços.pdf',
  kind: 'pdf',
  byte_size: 1536,
  status: 'ready',
  failure: null,
  active: true,
  pages: 3,
  image_pages: 0,
  ...overrides,
});
const article = { id: 1, title: 'Entrega', content: '5 dias.', active: true };
const answer = payload => ({ data: { payload } });

let mounted;
const mountBase = async () => {
  const wrapper = mount(CrmKnowledgeBase, {
    global: { stubs: { Spinner: true } },
  });
  mounted = wrapper;
  await flushPromises();
  return wrapper;
};

const get = (wrapper, id) => wrapper.get(`[data-testid="${id}"]`);
const all = (wrapper, id) => wrapper.findAll(`[data-testid="${id}"]`);
const rows = wrapper => all(wrapper, 'knowledge-file-row');
const chosen = (name, size = 10) => {
  const picked = new File(['oi'], name);
  Object.defineProperty(picked, 'size', { value: size });
  return picked;
};

describe('files of the knowledge base', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.useFakeTimers();
    CrmKnowledgeItemsAPI.get.mockResolvedValue(answer([article]));
    CrmKnowledgeFilesAPI.get.mockResolvedValue(
      answer([
        file(),
        file({ id: 2, name: 'scan.pdf', status: 'failed', failure: 'scanned' }),
      ])
    );
  });

  afterEach(() => {
    mounted.unmount();
    vi.useRealTimers();
  });

  it('shows type, size, situation and the reason of a failure', async () => {
    const wrapper = await mountBase();

    expect(rows(wrapper)[0].text()).toContain('PDF · 1.5 KB');
    expect(rows(wrapper)[0].text()).toContain('CRM_KNOWLEDGE.FILES.READY');
    expect(rows(wrapper)[1].text()).toContain('CRM_KNOWLEDGE.FILES.FAILED');
    expect(get(rows(wrapper)[1], 'knowledge-file-note').text()).toBe(
      'CRM_KNOWLEDGE.FILES.FAILURES.SCANNED'
    );
    expect(all(rows(wrapper)[1], 'knowledge-file-active')).toHaveLength(0);
    expect(all(rows(wrapper)[1], 'knowledge-file-view')).toHaveLength(0);
  });

  it('tells when some pages were only an image', async () => {
    CrmKnowledgeFilesAPI.get.mockResolvedValue(
      answer([file({ image_pages: 2 })])
    );
    const wrapper = await mountBase();

    expect(get(wrapper, 'knowledge-file-note').text()).toBe(
      'CRM_KNOWLEDGE.FILES.IMAGE_PAGES'
    );
  });

  it('finds a file by its name', async () => {
    const wrapper = await mountBase();

    await wrapper.setProps({ search: 'precos' });

    expect(rows(wrapper)).toHaveLength(1);
    expect(all(wrapper, 'knowledge-row')).toHaveLength(0);
  });

  it('offers the two ways when the base is empty', async () => {
    CrmKnowledgeItemsAPI.get.mockResolvedValue(answer([]));
    CrmKnowledgeFilesAPI.get.mockResolvedValue(answer([]));
    const wrapper = await mountBase();

    const empty = get(wrapper, 'knowledge-empty');
    expect(all(empty, 'knowledge-upload')).toHaveLength(1);
    expect(all(empty, 'knowledge-new')).toHaveLength(1);
    await get(empty, 'knowledge-new').trigger('click');
    expect(all(wrapper, 'knowledge-form')).toHaveLength(1);
  });

  it('leaves dragged text to the browser', async () => {
    await mountBase();

    expect(drag('dragover', ['text/plain']).defaultPrevented).toBe(false);
    expect(drag('drop', ['text/plain']).defaultPrevented).toBe(false);
    expect(drag('dragover', ['Files']).defaultPrevented).toBe(true);
    expect(CrmKnowledgeFilesAPI.upload).not.toHaveBeenCalled();
  });

  it('sends the dropped files one by one and follows the reading', async () => {
    let finishFirst;
    CrmKnowledgeFilesAPI.upload
      .mockImplementationOnce(
        () =>
          new Promise(resolve => {
            finishFirst = resolve;
          })
      )
      .mockResolvedValueOnce(answer(file({ id: 11, name: 'b.csv' })));
    const wrapper = await mountBase();

    drop([chosen('a.txt'), chosen('b.csv')]);
    await flushPromises();
    expect(CrmKnowledgeFilesAPI.upload).toHaveBeenCalledTimes(1);
    expect(
      all(wrapper, 'knowledge-file-sending').map(row => row.text())
    ).toEqual([
      'a.txtCRM_KNOWLEDGE.FILES.SENDING',
      'b.csvCRM_KNOWLEDGE.FILES.WAITING',
    ]);

    const reading = file({ id: 10, name: 'a.txt', status: 'reading' });
    finishFirst(answer(reading));
    await flushPromises();
    expect(all(wrapper, 'knowledge-file-sending')).toHaveLength(0);
    expect(rows(wrapper)).toHaveLength(4);
    expect(get(rows(wrapper)[1], 'knowledge-file-status').text()).toBe(
      'CRM_KNOWLEDGE.FILES.READING'
    );

    // A late answer changes only what was being read.
    CrmKnowledgeFilesAPI.get.mockResolvedValue(
      answer([{ ...reading, status: 'ready' }, file({ active: false })])
    );
    await vi.advanceTimersByTimeAsync(3000);
    expect(
      all(wrapper, 'knowledge-file-status').map(row => row.text())
    ).toEqual([
      'CRM_KNOWLEDGE.FILES.READY',
      'CRM_KNOWLEDGE.FILES.READY',
      'CRM_KNOWLEDGE.FILES.READY',
      'CRM_KNOWLEDGE.FILES.FAILED',
    ]);
    expect(rows(wrapper)[2].text()).not.toContain('CRM_KNOWLEDGE.OFF');

    const calls = CrmKnowledgeFilesAPI.get.mock.calls.length;
    await vi.advanceTimersByTimeAsync(9000);
    expect(CrmKnowledgeFilesAPI.get).toHaveBeenCalledTimes(calls);
  });

  it('stops asking when the screen closes', async () => {
    CrmKnowledgeFilesAPI.get.mockResolvedValue(
      answer([file({ status: 'reading' })])
    );
    const wrapper = await mountBase();
    wrapper.unmount();
    await vi.advanceTimersByTimeAsync(9000);

    expect(CrmKnowledgeFilesAPI.get).toHaveBeenCalledTimes(1);
  });

  it('lists every refused file with the reason, and sends the others', async () => {
    CrmKnowledgeFilesAPI.upload
      .mockRejectedValueOnce({
        response: { data: { message: 'O arquivo está vazio.' } },
      })
      .mockRejectedValueOnce(new Error('network'));
    const wrapper = await mountBase();

    const input = get(wrapper, 'knowledge-file-input');
    Object.defineProperty(input.element, 'files', {
      value: [
        chosen('foto.png'),
        chosen('pdf'),
        chosen('grande.PDF', 10 * 1024 * 1024 + 1),
        chosen('vazio.txt', 0),
        chosen('c.docx'),
      ],
    });
    await input.trigger('change');
    await flushPromises();

    const box = get(wrapper, 'knowledge-refused');
    expect(box.findAll('p').map(row => row.text())).toEqual([
      'foto.png CRM_KNOWLEDGE.FILES.WRONG_TYPE',
      'pdf CRM_KNOWLEDGE.FILES.WRONG_TYPE',
      'grande.PDF CRM_KNOWLEDGE.FILES.TOO_BIG',
      'vazio.txt O arquivo está vazio.',
      'c.docx CRM_KNOWLEDGE.FILES.SEND_ERROR',
    ]);
    expect(CrmKnowledgeFilesAPI.upload).toHaveBeenCalledTimes(2);

    await get(wrapper, 'knowledge-refused-close').trigger('click');
    expect(all(wrapper, 'knowledge-refused')).toHaveLength(0);
  });

  it('does not send past the limit of items', async () => {
    CrmKnowledgeItemsAPI.get.mockResolvedValue({
      data: { payload: [article], meta: { max_items: 3 } },
    });
    const wrapper = await mountBase();

    expect(
      get(wrapper, 'knowledge-upload').attributes('disabled')
    ).toBeDefined();
    drop([chosen('a.txt')]);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_KNOWLEDGE.FULL');
    expect(CrmKnowledgeFilesAPI.upload).not.toHaveBeenCalled();
  });

  it('turns off, and deletes only after confirmation', async () => {
    CrmKnowledgeFilesAPI.update.mockResolvedValue(
      answer(file({ active: false }))
    );
    CrmKnowledgeFilesAPI.delete.mockResolvedValue({});
    const wrapper = await mountBase();

    await get(rows(wrapper)[0], 'knowledge-file-active').trigger('click');
    await flushPromises();
    expect(CrmKnowledgeFilesAPI.update).toHaveBeenCalledWith(1, {
      active: false,
    });
    expect(rows(wrapper)[0].text()).toContain('CRM_KNOWLEDGE.OFF');

    await get(rows(wrapper)[0], 'knowledge-file-delete').trigger('click');
    expect(CrmKnowledgeFilesAPI.delete).not.toHaveBeenCalled();
    await get(wrapper, 'dialog-confirm').trigger('click');
    await flushPromises();
    expect(CrmKnowledgeFilesAPI.delete).toHaveBeenCalledWith(1);
    expect(rows(wrapper)).toHaveLength(1);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_KNOWLEDGE.FILES.DELETED');
  });

  it('shows the text as plain text', async () => {
    CrmKnowledgeFilesAPI.show.mockResolvedValue(
      answer(file({ text: 'Trocas <b>em 30 dias</b>' }))
    );
    const wrapper = await mountBase();

    await get(rows(wrapper)[0], 'knowledge-file-view').trigger('click');
    await flushPromises();

    expect(get(wrapper, 'knowledge-file-text').text()).toBe(
      'Trocas <b>em 30 dias</b>'
    );
  });

  it('downloads the original with its name', async () => {
    CrmKnowledgeFilesAPI.download.mockResolvedValue({ data: new Blob(['x']) });
    URL.createObjectURL = vi.fn(() => 'blob:file');
    URL.revokeObjectURL = vi.fn();
    let name;
    const click = vi
      .spyOn(HTMLAnchorElement.prototype, 'click')
      .mockImplementation(function onClick() {
        name = this.download;
      });
    const wrapper = await mountBase();

    await get(rows(wrapper)[0], 'knowledge-file-download').trigger('click');
    await flushPromises();

    expect(CrmKnowledgeFilesAPI.download).toHaveBeenCalledWith(1);
    expect(name).toBe('Tabela de preços.pdf');
    click.mockRestore();
  });
});
