import {
  NOTHING,
  changeOf,
  dateIn,
  dayOf,
  excerpt,
  hoursGrid,
  needsYouOf,
  periodOf,
  ratePair,
  tileOf,
  timeChart,
  weekdayName,
} from '../overview';

// Fictitious numbers only.
const daysFrom = (first, count, build) =>
  Array.from({ length: count }, (_, index) => {
    const day = new Date(`${first}T12:00:00Z`);
    day.setUTCDate(day.getUTCDate() + index);
    return { date: day.toISOString().slice(0, 10), ...build(index) };
  });

describe('periodOf', () => {
  it('keeps a period the overview knows', () => {
    expect(periodOf('7')).toBe(7);
    expect(periodOf(90)).toBe(90);
  });

  it.each([undefined, '', '365', 'abc', ['7', '90']])(
    'falls back to 30 days for %j',
    value => {
      expect(periodOf(value)).toBe(30);
    }
  );
});

describe('dayOf', () => {
  it('is the same day in the time of any computer', () => {
    const day = dayOf('2027-03-01');
    expect([day.getFullYear(), day.getMonth(), day.getDate()]).toEqual([
      2027, 2, 1,
    ]);
  });
});

describe('dateIn', () => {
  // 01:30 UTC of April 1st.
  const moment = Date.UTC(2027, 3, 1, 1, 30) / 1000;

  it('is the day the account lived, not the one of this computer', () => {
    expect(dateIn(moment, 'America/Sao_Paulo', 'en')).toBe('03/31/2027');
    expect(dateIn(moment, 'Asia/Tokyo', 'en')).toBe('04/01/2027');
    expect(dateIn(moment, 'America/Sao_Paulo', 'pt_BR')).toBe('31/03/2027');
  });

  it('has nothing to show without a moment', () => {
    expect(dateIn(null, 'America/Sao_Paulo', 'en')).toBe('');
    expect(dateIn(undefined, 'America/Sao_Paulo', 'en')).toBe('');
  });
});

describe('changeOf', () => {
  it('has nothing to say without both sides or with nothing on both', () => {
    expect(changeOf(null)).toBeNull();
    expect(changeOf({ value: 4 })).toBeNull();
    expect(changeOf({ value: null, previous: 3 })).toBeNull();
    expect(changeOf({ value: 0, previous: 0 })).toBeNull();
  });

  it('tells which way a number moved, how far and whether it helps', () => {
    expect(changeOf({ value: 15, previous: 10 })).toEqual({
      direction: 'up',
      percent: 50,
      good: true,
    });
    expect(changeOf({ value: 5, previous: 10 })).toEqual({
      direction: 'down',
      percent: 50,
      good: false,
    });
    expect(changeOf({ value: 0, previous: 4 })).toEqual({
      direction: 'down',
      percent: 100,
      good: false,
    });
  });

  it('calls less than 1% apart the same, which takes no side', () => {
    expect(changeOf({ value: 1001, previous: 1000 })).toEqual({
      direction: 'same',
      percent: 0,
      good: null,
    });
  });

  it('gives no percent to what came from nothing', () => {
    expect(changeOf({ value: 4, previous: 0 })).toEqual({
      direction: 'up',
      percent: null,
      good: true,
    });
  });

  it('turns the side around for a number that is better when lower', () => {
    const options = { lowerIsBetter: true };
    expect(changeOf({ value: 5, previous: 10 }, options).good).toBe(true);
    expect(changeOf({ value: 15, previous: 10 }, options).good).toBe(false);
    expect(changeOf({ value: 4, previous: 0 }, options).good).toBe(false);
  });

  it('takes no side when told the move is neither good nor bad', () => {
    expect(changeOf({ value: 15, previous: 10 }, { neutral: true })).toEqual({
      direction: 'up',
      percent: 50,
      good: null,
    });
  });
});

describe('ratePair', () => {
  it('turns parts of totals into rates, each null without a total', () => {
    expect(
      ratePair({ value: 28, previous: 5 }, { value: 55, previous: 0 })
    ).toEqual({ value: 50.9, previous: null });
    expect(ratePair(undefined, { value: 10, previous: 4 })).toEqual({
      value: 0,
      previous: 0,
    });
    expect(ratePair({ value: 1, previous: 1 }, undefined)).toEqual({
      value: null,
      previous: null,
    });
  });
});

describe('tileOf', () => {
  const times = value => `${value}x`;

  it('reads a number of the period with how it moved and what it was', () => {
    expect(tileOf('KEY', 'Label', { value: 15, previous: 10 }, times)).toEqual({
      key: 'KEY',
      label: 'Label',
      value: '15x',
      change: { direction: 'up', percent: 50, good: true },
      percent: true,
      before: '10x',
    });
  });

  it('shows a dash for a number that does not exist yet', () => {
    const tile = tileOf('KEY', 'Label', { value: null, previous: 3 }, times);
    expect(tile.value).toBe(NOTHING);
    expect(tile.change).toBeNull();
    expect(tile.before).toBe('');
    expect(tileOf('KEY', 'Label', undefined, times).value).toBe(NOTHING);
  });

  it('keeps a zero as a number, without a move to tell', () => {
    const tile = tileOf('KEY', 'Label', { value: 0, previous: 0 }, times);
    expect(tile.value).toBe('0x');
    expect(tile.change).toBeNull();
    expect(tile.before).toBe('');
  });

  it('carries the options of the move and whether to show how far', () => {
    const tile = tileOf('KEY', 'Label', { value: 2, previous: 4 }, times, {
      percent: false,
      lowerIsBetter: true,
    });
    expect(tile.percent).toBe(false);
    expect(tile.change).toEqual({
      direction: 'down',
      percent: 50,
      good: true,
    });
    expect(tile.before).toBe('4x');
  });
});

describe('needsYouOf', () => {
  it('is empty without numbers or with nothing waiting', () => {
    expect(needsYouOf(null)).toEqual([]);
    expect(needsYouOf({})).toEqual([]);
    expect(
      needsYouOf({
        publications: {
          waiting: {
            posts: { scheduled: 3, drafts: 2, failed: 0 },
            stories: { scheduled: 0, drafts: 0, failed: 0 },
          },
        },
        comments: { awaiting: 0, for_team: 0, to_approve: 0, inboxes: [] },
        reviews: { awaiting: 0, negative_awaiting: 0, suggested: 0 },
        connections: [{ state: 'ok' }],
      })
    ).toEqual([]);
  });

  it('lists only what waits, what stops the work first', () => {
    const items = needsYouOf({
      publications: {
        waiting: {
          posts: { scheduled: 2, drafts: 1, failed: 1 },
          stories: { scheduled: 0, drafts: 0, failed: 0 },
        },
      },
      comments: {
        awaiting: 7,
        for_team: 0,
        to_approve: 3,
        inboxes: [
          { id: 4, awaiting: 2, for_team: 0, to_approve: 3 },
          { id: 9, awaiting: 5, for_team: 0, to_approve: 0 },
        ],
      },
      reviews: { awaiting: 4, negative_awaiting: 1, suggested: 0 },
      connections: [
        { state: 'ok' },
        { state: 'reconnect' },
        { state: 'reconnect' },
      ],
    });

    expect(items).toEqual([
      { key: 'FAILED_POSTS', tone: 'danger', page: 'posts', count: 1 },
      { key: 'RECONNECT', tone: 'danger', page: 'connections', count: 2 },
      {
        key: 'COMMENTS_AWAITING',
        tone: 'warning',
        page: 'comments',
        filter: 'awaiting',
        count: 7,
        // The profile with the most comes first: it is the one that opens.
        parts: [
          { id: 9, count: 5 },
          { id: 4, count: 2 },
        ],
      },
      {
        key: 'COMMENTS_TO_APPROVE',
        tone: 'warning',
        page: 'comments',
        filter: 'suggested',
        count: 3,
        parts: [{ id: 4, count: 3 }],
      },
      {
        key: 'REVIEWS_AWAITING',
        tone: 'warning',
        page: 'reviews',
        status: 'awaiting',
        count: 4,
        negative: 1,
      },
    ]);
  });

  it('sends each kind of comment and of review to the list that holds it', () => {
    const items = needsYouOf({
      publications: {
        waiting: {
          posts: { scheduled: 0, drafts: 0, failed: 0 },
          stories: { scheduled: 0, drafts: 0, failed: 2 },
        },
      },
      comments: {
        awaiting: 1,
        for_team: 1,
        to_approve: 1,
        inboxes: [{ id: 4, awaiting: 1, for_team: 1, to_approve: 1 }],
      },
      reviews: { awaiting: 1, negative_awaiting: 0, suggested: 2 },
    });

    expect(
      items.map(({ key, page, filter, status }) => [
        key,
        page,
        filter || status,
      ])
    ).toEqual([
      ['FAILED_STORIES', 'stories', undefined],
      ['COMMENTS_AWAITING', 'comments', 'awaiting'],
      ['COMMENTS_FOR_TEAM', 'comments', 'needs_you'],
      ['COMMENTS_TO_APPROVE', 'comments', 'suggested'],
      ['REVIEWS_AWAITING', 'reviews', 'awaiting'],
      ['REVIEWS_SUGGESTED', 'reviews', 'suggested'],
    ]);
  });
});

describe('timeChart', () => {
  const series = [
    { id: 'a', label: 'A', color: 'red', value: row => row.a },
    { id: 'b', label: 'B', color: 'blue', value: row => row.b },
  ];

  it('has no chart without days or with nothing in them', () => {
    expect(timeChart(null, series, 'en')).toBeNull();
    expect(timeChart([], series, 'en')).toBeNull();
    expect(
      timeChart(
        daysFrom('2027-03-01', 7, () => ({ a: 0, b: 0 })),
        series,
        'en'
      )
    ).toBeNull();
  });

  it('draws one bar per day up to a month', () => {
    const rows = [
      { date: '2027-03-01', a: 1, b: 2 },
      { date: '2027-03-02', a: 0, b: 0 },
      { date: '2027-03-03', a: 4, b: 1 },
    ];
    expect(timeChart(rows, series, 'pt_BR')).toEqual({
      weekly: false,
      data: {
        categories: ['01/03', '02/03', '03/03'],
        series: [
          { id: 'a', label: 'A', color: 'red', data: [1, 0, 4] },
          { id: 'b', label: 'B', color: 'blue', data: [2, 0, 1] },
        ],
      },
      rows: [
        { key: '2027-03-01', label: '01/03', values: [1, 2], total: 3 },
        { key: '2027-03-02', label: '02/03', values: [0, 0], total: 0 },
        { key: '2027-03-03', label: '03/03', values: [4, 1], total: 5 },
      ],
      peak: { label: '03/03', value: 5 },
    });

    const month = timeChart(
      daysFrom('2027-03-01', 31, () => ({ a: 1, b: 0 })),
      series,
      'en'
    );
    expect(month.weekly).toBe(false);
    expect(month.data.categories).toHaveLength(31);
    // The order of day and month follows the language.
    expect(month.data.categories[0]).toBe('03/01');
  });

  it('draws weeks above a month, counted back from the last day', () => {
    const chart = timeChart(
      daysFrom('2027-01-01', 90, () => ({ a: 1, b: 2 })),
      series,
      'pt_BR'
    );

    expect(chart.weekly).toBe(true);
    expect(chart.rows).toHaveLength(13);
    // Only the first bar is shorter: six days, then weeks of seven.
    expect(chart.rows[0]).toEqual({
      key: '2027-01-01',
      label: '01/01 – 06/01',
      values: [6, 12],
      total: 18,
    });
    expect(chart.rows[1].label).toBe('07/01 – 13/01');
    expect(chart.rows.at(-1)).toEqual({
      key: '2027-03-25',
      label: '25/03 – 31/03',
      values: [7, 14],
      total: 21,
    });
    // The axis names a week by its first day; the box over it tells the days.
    expect(chart.data.categories.slice(0, 2)).toEqual(['01/01', '07/01']);
    expect(chart.data.series[0].data[0]).toEqual({
      value: 6,
      description: '01/01 – 06/01',
    });
    expect(chart.data.series[1].data.slice(0, 2)).toEqual([12, 14]);
    // Among equal bars, the first one is the peak.
    expect(chart.peak).toEqual({ label: '07/01 – 13/01', value: 21 });
  });

  it('adds money without the dust of the sums', () => {
    const chart = timeChart(
      daysFrom('2027-03-01', 32, () => ({ spend: 0.1 })),
      [{ id: 'spend', label: 'Spend', color: 'gold', value: row => row.spend }],
      'en'
    );
    expect(chart.rows.map(row => row.total)).toEqual([0.4, 0.7, 0.7, 0.7, 0.7]);
    expect(chart.peak.value).toBe(0.7);
  });

  it('counts a day without the number as nothing', () => {
    const chart = timeChart(
      [{ date: '2027-03-01', a: 2 }, { date: '2027-03-02' }],
      series,
      'en'
    );
    expect(chart.rows.map(row => row.values)).toEqual([
      [2, 0],
      [0, 0],
    ]);
  });
});

describe('hoursGrid', () => {
  it('adds the hours up in blocks of three for each day of the week', () => {
    const { grid, total, peak } = hoursGrid([
      [0, 0, 2],
      [0, 2, 1],
      [0, 3, 4],
      [6, 23, 5],
    ]);

    expect(grid).toHaveLength(7);
    expect(grid[0]).toEqual([3, 4, 0, 0, 0, 0, 0, 0]);
    expect(grid[6]).toEqual([0, 0, 0, 0, 0, 0, 0, 5]);
    expect(total).toBe(12);
    expect(peak).toEqual({ weekday: 6, block: 7, count: 5 });
  });

  it('ignores a day or an hour that does not exist', () => {
    const { total, peak } = hoursGrid([
      [7, 1, 9],
      [1, 24, 9],
      [2, 10, 1],
    ]);
    expect(total).toBe(1);
    expect(peak).toEqual({ weekday: 2, block: 3, count: 1 });
  });

  it('has no busiest time without comments', () => {
    const { grid, total, peak } = hoursGrid(null);
    expect(grid.flat()).toEqual(Array(56).fill(0));
    expect(total).toBe(0);
    expect(peak).toBeNull();
  });
});

describe('weekdayName', () => {
  it('names the day in the language of the interface, Sunday first', () => {
    expect(weekdayName(0, 'en')).toBe('Sun');
    expect(weekdayName(6, 'en', 'long')).toBe('Saturday');
    expect(weekdayName(1, 'pt_BR', 'long')).toBe('segunda-feira');
  });
});

describe('excerpt', () => {
  it('puts a short text on one line', () => {
    expect(excerpt('  Hello\n\nworld  ')).toBe('Hello world');
    expect(excerpt(null)).toBe('');
  });

  it('cuts a long text at a word, without the punctuation left behind', () => {
    expect(excerpt('The quick brown fox jumps over the lazy dog', 20)).toBe(
      'The quick brown fox…'
    );
    expect(excerpt('Sale today, tomorrow and later on', 12)).toBe(
      'Sale today…'
    );
  });

  it('cuts a word that is too long on its own', () => {
    expect(excerpt('Supercalifragilisticexpialidocious', 10)).toBe(
      'Supercalif…'
    );
  });
});
