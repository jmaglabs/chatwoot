import { exportSelection } from '../exportSelection';

const t = (key, values) => (values ? `${key}:${values.id}` : key);

describe('exportSelection', () => {
  it('names a person by the contact number only', () => {
    const item = {
      data_type: 'person',
      export_options: { contact_id: 12, include_internal: true },
    };
    expect(exportSelection(item, t)).toBe(
      'DATA_EXPORTS.PERSON.SELECTION:12 · DATA_EXPORTS.PERSON.WITH_NOTES'
    );
    item.export_options.include_internal = false;
    expect(exportSelection(item, t)).toBe(
      'DATA_EXPORTS.PERSON.SELECTION:12 · DATA_EXPORTS.PERSON.WITHOUT_NOTES'
    );
  });

  it('says how many marked contacts an export has', () => {
    const item = {
      data_type: 'contacts',
      export_options: { contacts_count: 3 },
    };
    expect(
      exportSelection(item, (key, { count }, n) => `${key}:${count}:${n}`)
    ).toBe('DATA_EXPORTS.SELECTED_CONTACTS:3:3');
  });

  it('keeps the conversation and contact summaries', () => {
    const conversations = filters => ({
      data_type: 'conversations',
      export_options: { filters },
    });
    expect(exportSelection(conversations({}), t)).toBe(
      'CONVERSATION_EXPORT.ALL'
    );
    expect(exportSelection(conversations({ team_ids: [1] }), t)).toBe(
      'CONVERSATION_EXPORT.FILTERED'
    );
    expect(
      exportSelection(
        { data_type: 'contacts', export_options: { label: 'vip' } },
        t
      )
    ).toBe('vip');
    expect(exportSelection(null, t)).toBe('DATA_EXPORTS.ALL_CONTACTS');
  });
});
