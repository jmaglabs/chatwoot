// The three names of a contact (app/models/concerns/contact_names.rb):
// - internal: how the team identifies the contact. Only agents see it.
// - name: the person's name, as the team keeps it. Messages use this one.
// - whatsapp: the name the person set on their own WhatsApp profile.
// The screens show the internal name first, then the name, then the WhatsApp
// name, then the phone, with the other names in smaller text under it.
const read = (contact, ...keys) => {
  const key = keys.find(item => contact?.[item]);
  return key ? String(contact[key]).trim() : '';
};

const same = (first, second) =>
  first.toLocaleLowerCase() === second.toLocaleLowerCase();

export const contactNames = contact => {
  const internal = read(contact, 'internal_name', 'internalName');
  const name = read(contact, 'name');
  const whatsapp = read(contact, 'whatsapp_name', 'whatsappName');
  const phone = read(contact, 'phone_number', 'phoneNumber');

  let source = '';
  if (internal) source = 'internal';
  else if (name) source = 'name';
  else if (whatsapp) source = 'whatsapp';
  const primary = { internal, name, whatsapp }[source] || phone;

  const others = [];
  if (source === 'internal' && name && !same(name, primary)) {
    others.push({ type: 'name', value: name });
  }
  if (source !== 'whatsapp' && whatsapp) {
    const shown = [primary, ...others.map(({ value }) => value)];
    if (!shown.some(value => same(value, whatsapp))) {
      others.push({ type: 'whatsapp', value: whatsapp });
    }
  }

  return { primary, source, internal, name, whatsapp, others };
};

export const contactDisplayName = contact => contactNames(contact).primary;
