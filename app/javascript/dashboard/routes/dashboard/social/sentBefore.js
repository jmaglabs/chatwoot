const sorted = ids => [...ids].sort((a, b) => a - b).join();
const idsOf = ({ targets }, field) =>
  sorted(targets.map(target => target[field]).filter(Boolean));
const same = (sent, kept) =>
  sent === undefined || String(sent ?? '') === String(kept ?? '');

const isTheSame = (sent, kept) =>
  same(sent.caption, kept.caption) &&
  same(sent.link, kept.link) &&
  same(sent.image_format, kept.image_format) &&
  same(sent.mentions, kept.mentions) &&
  Object.entries(sent.google_post || {}).every(([field, value]) =>
    same(value.trim(), kept.google_post?.[field])
  ) &&
  sent.file_ids.join() === kept.files.map(({ id }) => id).join() &&
  sorted(sent.inbox_ids) === idsOf(kept, 'inbox_id') &&
  sorted(sent.google_profile_ids || []) === idsOf(kept, 'google_profile_id');

// An earlier "publish now" whose answer was lost: that is the one going out,
// and what was changed since is not in it. The API keeps a new one with 201,
// and answers 200 when it already had it.
export const isTooLate = (sent, { status, data }) => {
  const kept = data.payload;
  if (kept.editable) return false;
  if (sent.send !== 'now') return true;
  return Boolean(sent.request_id) && status === 200 && !isTheSame(sent, kept);
};
