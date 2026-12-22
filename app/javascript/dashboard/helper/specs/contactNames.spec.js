import { contactNames, contactDisplayName } from '../contactNames';

describe('contactNames', () => {
  it('shows the internal name first, with the other names under it', () => {
    expect(
      contactNames({
        internal_name: 'José – cliente VIP centro',
        name: 'José Nasser',
        whatsapp_name: '.volney',
      })
    ).toMatchObject({
      primary: 'José – cliente VIP centro',
      source: 'internal',
      others: [
        { type: 'name', value: 'José Nasser' },
        { type: 'whatsapp', value: '.volney' },
      ],
    });
  });

  it('falls back to the name, the WhatsApp name and the phone', () => {
    expect(
      contactNames({ name: 'José', whatsappName: '.volney' })
    ).toMatchObject({
      primary: 'José',
      source: 'name',
      others: [{ type: 'whatsapp', value: '.volney' }],
    });
    expect(contactNames({ whatsapp_name: '.volney' })).toMatchObject({
      primary: '.volney',
      source: 'whatsapp',
      others: [],
    });
    expect(contactDisplayName({ phoneNumber: '+5521999990000' })).toBe(
      '+5521999990000'
    );
  });

  it('does not repeat a name that is already shown', () => {
    expect(
      contactNames({ name: 'Volney', whatsapp_name: 'volney' }).others
    ).toEqual([]);
    expect(
      contactNames({ internal_name: 'Volney', name: 'volney' }).others
    ).toEqual([]);
  });

  it('works without a contact', () => {
    expect(contactNames(undefined)).toMatchObject({ primary: '', others: [] });
  });
});
