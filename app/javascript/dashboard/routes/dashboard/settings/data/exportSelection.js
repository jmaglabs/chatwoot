// What an export contains, in one line, for the list and the detail page.
export const exportSelection = (item, t) => {
  const options = item?.export_options || {};
  if (item?.data_type === 'person') {
    const person = t('DATA_EXPORTS.PERSON.SELECTION', {
      id: options.contact_id,
    });
    const notes = options.include_internal
      ? t('DATA_EXPORTS.PERSON.WITH_NOTES')
      : t('DATA_EXPORTS.PERSON.WITHOUT_NOTES');
    return `${person} · ${notes}`;
  }
  if (item?.data_type === 'conversations') {
    return Object.keys(options.filters || {}).length
      ? t('CONVERSATION_EXPORT.FILTERED')
      : t('CONVERSATION_EXPORT.ALL');
  }
  if (options.contacts_count) {
    const count = Number(options.contacts_count);
    return t('DATA_EXPORTS.SELECTED_CONTACTS', { count }, count);
  }
  return options.scope_name || options.label || t('DATA_EXPORTS.ALL_CONTACTS');
};
