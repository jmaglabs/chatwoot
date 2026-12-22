import { ref } from 'vue';
import { flushPromises } from '@vue/test-utils';
import ContactAPI from 'dashboard/api/contacts';
import { useLeadsBoard } from '../useLeadsBoard';

vi.mock('dashboard/api/contacts', () => ({ default: { list: vi.fn() } }));

const lead = (id, status, attributes = {}) => ({
  id,
  name: `Lead ${id}`,
  lead_mark: { status, temperature: null, ...attributes },
});
const ids = column => column.items.map(({ id }) => id);

describe('useLeadsBoard', () => {
  let leads;
  let changeLead;
  let filters;

  beforeEach(() => {
    vi.clearAllMocks();
    leads = { new: [lead(1, 'new'), lead(2, 'new')], lost: [lead(3, 'lost')] };
    filters = ref({});
    changeLead = vi.fn();
    ContactAPI.list.mockImplementation(async ({ lead_status: status }) => ({
      data: {
        payload: leads[status] || [],
        meta: { count: leads[status]?.length || 0 },
      },
    }));
  });

  const board = async () => {
    const result = useLeadsBoard({ filters, isReady: ref(true), changeLead });
    await flushPromises();
    return result;
  };

  it('loads one column for each situation with the filters of the page', async () => {
    filters.value = {
      q: 'ana',
      lead_temperature: 'hot',
      payload: [{ attribute_key: 'email' }],
    };
    const { columns, total } = await board();

    expect(ContactAPI.list).toHaveBeenCalledTimes(5);
    expect(ContactAPI.list.mock.calls[0][0]).toEqual({
      q: 'ana',
      lead_temperature: 'hot',
      queryPayload: { payload: [{ attribute_key: 'email' }] },
      leads: true,
      lead_status: 'new',
      sort: '-lead_status_changed_at',
      page: 1,
      per_page: 20,
    });
    expect(ids(columns.new)).toEqual([1, 2]);
    expect(total.value).toBe(3);
  });

  it('moves a lead at once and keeps what the server saved', async () => {
    const { columns, moveLead } = await board();
    changeLead.mockResolvedValue({
      status: 'customer',
      status_changed_at: 'x',
    });
    const move = moveLead(columns.new.items[1], 'customer');

    expect(ids(columns.new)).toEqual([1]);
    expect(ids(columns.customer)).toEqual([2]);
    await move;

    expect(columns.new.total).toBe(1);
    expect(columns.customer.total).toBe(1);
    expect(columns.customer.items[0].leadMark).toMatchObject({
      status: 'customer',
      statusChangedAt: 'x',
    });
  });

  it('puts the lead back when the move was given up or refused', async () => {
    const { columns, moveLead } = await board();
    changeLead.mockResolvedValue(null);
    await moveLead(columns.new.items[0], 'lost');
    await flushPromises();

    expect(ids(columns.new)).toEqual([1, 2]);
    expect(ids(columns.lost)).toEqual([3]);
    expect(columns.lost.total).toBe(1);
  });

  it('does not save a card dropped where it was', async () => {
    const { columns, moveLead } = await board();
    await moveLead(columns.new.items[0], 'new');
    expect(changeLead).not.toHaveBeenCalled();
  });

  it('adds only the leads that are not on the screen yet', async () => {
    const { columns, loadMore } = await board();
    leads.new = [lead(2, 'new'), lead(4, 'new')];
    await loadMore('new');
    expect(ids(columns.new)).toEqual([1, 2, 4]);
  });
});
